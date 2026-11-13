import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if canImport(Photos)
import Photos
#endif

/// 歷史作品單張全螢幕檢視器（嚴格遵循 ChekiLens 與 Apple iOS 18 原生相簿設計）
/// - 頂部：左側圓形毛玻璃返回鈕、中央半透明「日期時間藥丸」、右側圓形編輯按鈕（進入編輯器）
/// - 中央：支援左右滑動切換作品、雙指縮放 (Pinch-to-zoom)、雙擊放大/還原
/// - 底部：縮圖膠卷滾動條 (Filmstrip Scrubber) ＋ 左側導出按鈕、中央膠囊（愛心＋資訊）、右側垃圾桶按鈕
public struct ArtworkDetailPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ArtworkRecord.createdAt, order: .reverse) private var allArtworks: [ArtworkRecord]

    /// 初始點進來的作品
    private let initialArtworkID: UUID
    public var onDismiss: (() -> Void)?
    public var onReEdit: ((ArtworkRecord, PlatformImage?) -> Void)?
    public var onOpenEditor: ((EditSession, ArtworkRecord) -> Void)?
    public var onDelete: ((ArtworkRecord) -> Void)?

    /// 當前正在檢視的作品 ID
    @State private var currentArtworkID: UUID

    /// 雙指縮放：基準倍率 + 當前捏合瞬時倍率 (對齊 ChekiLens 即時手勢架構)
    @State private var zoomScale: CGFloat = 1.0
    @State private var activePinchScale: CGFloat = 1.0

    /// 放大後的平移：基準平移量 + 當前拖曳瞬時位移
    @State private var zoomPanOffset: CGSize = .zero
    @State private var activeZoomPanDelta: CGSize = .zero

    /// 左右滑動切換相片偏移量 (1:1 跟隨手指水平滑動)
    @State private var horizontalDragOffset: CGFloat = 0
    /// 拖曳方向鎖定（區分水平切換相片 vs 垂直/放大平移）
    @State private var dragAxisLock: Axis? = nil

    /// 下滑返回首頁互動狀態（對齊 iOS 系統相簿與 ChekiLens）
    @State private var isDraggingDownToDismiss: Bool = false
    @State private var dismissDragOffset: CGSize = .zero

    /// 下滑或返回關閉中的過渡狀態（黑色背景固定滿版平滑淡出，消除頂部下移斷層）
    @State private var isDismissing: Bool = false

    /// 點擊畫面隱藏/顯示上下工具列（沉浸式全螢幕檢視）
    @State private var isChromeHidden: Bool = false
    @State private var showingInfoSheet: Bool = false
    @State private var showingDeleteAlert: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var shareItems: [Any] = []

    /// 編輯狀態：直接在預覽頁面內彈出 EditorView，消除與外層 fullScreenCover 的競爭衝突
    @State private var editingSession: EditSession? = nil
    @State private var isPreparingEdit: Bool = false

    /// 首頁網格卡片在螢幕上的位置（用於下滑返回時等比縮小飛回原位）
    public var cardFrames: [UUID: CGRect] = [:]

    /// 視圖實際尺寸（由 GeometryReader 動態更新）
    @State private var currentViewportSize: CGSize = .zero

    /// 全畫面顯示狀態（macOS）
    @Binding var isFullScreenBinding: Bool
    @State private var localIsFullScreen: Bool = false
    private var isFullScreen: Bool {
        get { isFullScreenBinding }
        nonmutating set {
            isFullScreenBinding = newValue
            localIsFullScreen = newValue
        }
    }

    /// 關閉動畫時的目標變換狀態（等比縮回首頁卡片）
    @State private var dismissAnimScale: CGFloat = 1.0
    @State private var dismissAnimOffset: CGSize = .zero
    @State private var dismissAnimCornerRadius: CGFloat = 0.0
    #if os(macOS)
    @State private var isHoveringMacPreview: Bool = false
    #endif

    public init(
        record: ArtworkRecord,
        cardFrames: [UUID: CGRect] = [:],
        isFullScreen: Binding<Bool> = .constant(false),
        onDismiss: (() -> Void)? = nil,
        onReEdit: ((ArtworkRecord, PlatformImage?) -> Void)? = nil,
        onOpenEditor: ((EditSession, ArtworkRecord) -> Void)? = nil,
        onDelete: ((ArtworkRecord) -> Void)? = nil
    ) {
        self.initialArtworkID = record.id
        self._currentArtworkID = State(initialValue: record.id)
        self.cardFrames = cardFrames
        self._isFullScreenBinding = isFullScreen
        self.onDismiss = onDismiss
        self.onReEdit = onReEdit
        self.onOpenEditor = onOpenEditor
        self.onDelete = onDelete
    }

    /// 當前檢視的 ArtworkRecord
    private var currentRecord: ArtworkRecord? {
        allArtworks.first(where: { $0.id == currentArtworkID }) ?? allArtworks.first
    }

    /// 當前選中的索引位置
    private var currentIndex: Int {
        guard !allArtworks.isEmpty else { return 0 }
        return allArtworks.firstIndex(where: { $0.id == currentArtworkID }) ?? 0
    }

    /// 當前圖片是否處於放大狀態
    private var isImageZoomed: Bool {
        (zoomScale * activePinchScale) > 1.02
    }

    // MARK: - 下滑手勢計算（對齊 iOS 系統相簿與 ChekiLens）
    public static func usesFlybackDismissAnimation(
        isMacOS: Bool = {
            #if os(macOS)
            return true
            #else
            return false
            #endif
        }()
    ) -> Bool {
        !isMacOS
    }

    public static func shouldAllowPullDownDismiss(
        isMacOS: Bool = {
            #if os(macOS)
            return true
            #else
            return false
            #endif
        }()
    ) -> Bool {
        !isMacOS
    }

    public static func calculateBackdropOpacity(dragY: CGFloat, isDraggingDown: Bool) -> Double {
        guard isDraggingDown else { return 1.0 }
        let positiveY = max(0, dragY)
        let progress = min(1.0, Double(positiveY / 280.0))
        return max(0.12, 1.0 - progress * 0.85)
    }

    public static func calculateDismissScale(dragY: CGFloat, isDraggingDown: Bool) -> CGFloat {
        guard isDraggingDown else { return 1.0 }
        let positiveY = max(0, dragY)
        let progress = min(1.0, positiveY / 320.0)
        return 1.0 - progress * 0.46
    }

    public static func shouldDismissOnEnded(dragY: CGFloat, predictedDy: CGFloat) -> Bool {
        return dragY > 45 || predictedDy > 90
    }

    // MARK: - 縮回首頁卡片目標變換計算
    public struct TargetTransform: Equatable, Sendable {
        public let scale: CGFloat
        public let offset: CGSize

        public init(scale: CGFloat, offset: CGSize) {
            self.scale = scale
            self.offset = offset
        }
    }

    public static func calculateTargetTransform(
        targetRect: CGRect?,
        imageSize: CGSize,
        viewportSize: CGSize
    ) -> TargetTransform {
        guard let targetRect = targetRect,
              targetRect.width > 0, targetRect.height > 0,
              imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0
        else {
            return TargetTransform(
                scale: 0.54,
                offset: CGSize(width: 0, height: viewportSize.height * 0.35)
            )
        }

        let fitScale = min(viewportSize.width / imageSize.width, viewportSize.height / imageSize.height)
        let thumbFitScale = min(targetRect.width / imageSize.width, targetRect.height / imageSize.height)
        let scale = thumbFitScale / max(1e-6, fitScale)
        let offset = CGSize(
            width: targetRect.midX - viewportSize.width / 2,
            height: targetRect.midY - viewportSize.height / 2
        )
        return TargetTransform(scale: scale, offset: offset)
    }

    // MARK: - 畫面排版尺寸計算（防止頂部與底部懸浮工具列遮蓋畫布內容）
    public static func contentLayoutMetrics(viewportSize: CGSize, isChromeHidden: Bool) -> (maxSize: CGSize, yOffset: CGFloat) {
        if isChromeHidden {
            return (viewportSize, 0)
        }
        let topReserved: CGFloat = 54
        let bottomReserved: CGFloat = 130
        let availableHeight = max(100, viewportSize.height - (topReserved + bottomReserved))
        let availableWidth = max(100, viewportSize.width)
        let yOffset = (topReserved - bottomReserved) / 2.0
        return (CGSize(width: availableWidth, height: availableHeight), yOffset)
    }

    /// 黑色背景不透明度（隨手指下滑距離平滑淡出，關閉時平滑淡出至 0）
    private var backdropOpacity: Double {
        if isDismissing {
            return 0.0
        }
        return Self.calculateBackdropOpacity(dragY: dismissDragOffset.height, isDraggingDown: isDraggingDownToDismiss)
    }

    /// 下滑跟手期間的即時縮放比例（隨手指下滑距離平滑縮小）
    private var interactiveDismissDragScale: CGFloat {
        if isDismissing {
            return 0.54
        }
        return Self.calculateDismissScale(dragY: dismissDragOffset.height, isDraggingDown: isDraggingDownToDismiss)
    }

    public var body: some View {
        ZStack {
            // 背景底色：深色沉浸式全螢幕（隨手指下滑平滑淡出透出底層首頁）
            Color.black
                .opacity(backdropOpacity)
                .ignoresSafeArea()

            if let activeRecord = currentRecord {
                // 1. 中央核心圖片檢視區（支援雙指縮放、雙擊放大、拖曳平移、下滑跟手返回）
                GeometryReader { proxy in
                    mainPhotoViewer(record: activeRecord, size: proxy.size)
                        .onAppear {
                            currentViewportSize = proxy.size
                        }
                        .onChange(of: proxy.size) { _, newSize in
                            currentViewportSize = newSize
                        }
                }

                // 2. 頂部與底部懸浮控制列（常駐視圖樹，透過 opacity/offset 切換，下滑時淡出）
                let hideChrome = isChromeHidden || isDraggingDownToDismiss || isDismissing
                VStack {
                    topOverlayNavigationBar(record: activeRecord)
                        .opacity(hideChrome ? 0.0 : 1.0)
                        .offset(y: hideChrome ? -18 : 0)

                    Spacer()

                    bottomControlsStack(record: activeRecord)
                        .opacity(hideChrome ? 0.0 : 1.0)
                        .offset(y: hideChrome ? 22 : 0)
                }
                .allowsHitTesting(!hideChrome)
                .animation(.spring(response: 0.28, dampingFraction: 0.86), value: hideChrome)

                #if os(macOS)
                if !hideChrome && allArtworks.count > 1 {
                    HStack {
                        if currentIndex > 0 {
                            Button {
                                selectFilmstripItem(allArtworks[currentIndex - 1])
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .detailLiquidGlassCircle(size: ChromeMetrics.circle)
                            }
                            .buttonStyle(.chromePressable)
                            .help("上一張作品 (←)")
                            .accessibilityLabel("上一張")
                        }

                        Spacer()

                        if currentIndex + 1 < allArtworks.count {
                            Button {
                                selectFilmstripItem(allArtworks[currentIndex + 1])
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .detailLiquidGlassCircle(size: ChromeMetrics.circle)
                            }
                            .buttonStyle(.chromePressable)
                            .help("下一張作品 (→)")
                            .accessibilityLabel("下一張")
                        }
                    }
                    .padding(.horizontal, 20)
                    .opacity(isHoveringMacPreview ? 1.0 : 0.72)
                    .animation(.easeOut(duration: 0.16), value: isHoveringMacPreview)
                }
                #endif
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("無作品")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        #if os(macOS)
        .onHover { isHoveringMacPreview = $0 }
        #endif
        .macDismissOnOutsideClick {
            performBackDismiss()
        }
        .modifier(ArtworkDetailMacInteractionsModifier(
            canPrevious: currentIndex > 0,
            canNext: currentIndex + 1 < allArtworks.count,
            hasModalPresented: showingInfoSheet || editingSession != nil || showingDeleteAlert || showingShareSheet,
            isFullScreen: isFullScreen,
            onPrevious: {
                guard currentIndex > 0 else { return }
                selectFilmstripItem(allArtworks[currentIndex - 1])
            },
            onNext: {
                guard currentIndex + 1 < allArtworks.count else { return }
                selectFilmstripItem(allArtworks[currentIndex + 1])
            },
            onExport: {
                if let activeRecord = currentRecord {
                    exportArtwork(activeRecord)
                }
            },
            onDismiss: {
                performBackDismiss()
            },
            onExitFullScreen: {
                #if os(macOS)
                exitFullScreen()
                #endif
            }
        ))
        .sheet(isPresented: $showingInfoSheet) {
            if let activeRecord = currentRecord {
                ArtworkInfoSheet(record: activeRecord)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareActivityView(activityItems: shareItems)
        }
        .confirmationDialog(
            "確定要刪除此作品嗎？",
            isPresented: $showingDeleteAlert,
            titleVisibility: .visible
        ) {
            Button("刪除作品", role: .destructive) {
                if let activeRecord = currentRecord {
                    deleteArtwork(activeRecord)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("刪除後將無法復原。")
        }
        #if os(iOS)
        .fullScreenCover(item: $editingSession, onDismiss: {
            ArtworkPreviewImageCache.clear()
            prefetchNeighboringImages()
        }) { session in
            EditorView(session: session)
        }
        #else
        .sheet(item: $editingSession, onDismiss: {
            ArtworkPreviewImageCache.clear()
            prefetchNeighboringImages()
        }) { session in
            EditorView(session: session)
                .frame(minWidth: 980, idealWidth: 1120, minHeight: 700, idealHeight: 780)
                .macDismissOnOutsideClick {
                    editingSession = nil
                }
        }
        #endif
        .onAppear {
            prefetchNeighboringImages()
        }
    }

    // MARK: - 1. 頂部懸浮導覽列 (ChekiLens 原生風格：返回 + 日期時間藥丸 + 編輯按鈕)
    private func topOverlayNavigationBar(record: ArtworkRecord) -> some View {
        HStack(alignment: .center, spacing: ChromeMetrics.groupSpacing) {
            // 左側：圓形液態玻璃返回按鈕
            Button {
                performBackDismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .detailLiquidGlassCircle(size: ChromeMetrics.circle)
            }
            .buttonStyle(.chromePressable)
            .accessibilityLabel("返回")
            .accessibilityIdentifier("artwork_detail_back_button")

            Spacer()

            // 中央：液態玻璃日期時間藥丸 (如：10月28日 / 20:52，當年不顯年份)
            Button {
                showingInfoSheet = true
            } label: {
                VStack(spacing: 1) {
                    Text(datePillPrimaryString(from: record.createdAt))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)

                    Text(datePillTimeString(from: record.createdAt))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 5)
                .detailLiquidGlassCapsule()
            }
            .buttonStyle(.chromePressable)
            .accessibilityLabel("作品資訊")
            .accessibilityIdentifier("artwork_detail_date_pill")

            Spacer()

            // 右側：圓形液態玻璃「編輯按鈕」（直接在預覽內彈出編輯器）
            Button {
                prepareAndLaunchEditor(for: record)
            } label: {
                if isPreparingEdit {
                    ProgressView()
                        .tint(.white)
                        .detailLiquidGlassCircle(size: ChromeMetrics.circle)
                } else {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                        .foregroundStyle(.white)
                        .detailLiquidGlassCircle(size: ChromeMetrics.circle)
                }
            }
            .buttonStyle(.chromePressable)
            .disabled(isPreparingEdit)
            .accessibilityLabel("編輯")
            .accessibilityIdentifier("artwork_detail_edit_button")

            #if os(macOS)
            Button {
                toggleFullScreen()
            } label: {
                Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .detailLiquidGlassCircle(size: ChromeMetrics.circle)
            }
            .buttonStyle(.chromePressable)
            .help(isFullScreen ? "退出全畫面顯示" : "全畫面顯示")
            .accessibilityLabel(isFullScreen ? "退出全畫面顯示" : "全畫面顯示")
            .accessibilityIdentifier("artwork_detail_fullscreen_button")
            #endif
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: - 2. 中央圖片檢視區 (對齊 ChekiLens: 零手勢衝突、即時 Delta、120fps 平滑跟手)
    private func mainPhotoViewer(record: ArtworkRecord, size: CGSize) -> some View {
        let activeIndex = currentIndex
        let pageStride = size.width + 24

        return ZStack {
            // 背景點擊區
            Color.clear
                .contentShape(Rectangle())

            // 多頁水平滑動（顯示上一張、當前張、下一張）
            ForEach(Array(allArtworks.enumerated()), id: \.element.id) { index, item in
                if abs(index - activeIndex) <= 1 {
                    let isCurrent = (index == activeIndex)
                    singlePhotoView(record: item, size: size, isCurrent: isCurrent)
                        .frame(width: size.width, height: size.height)
                        .offset(x: CGFloat(index - activeIndex) * pageStride + (isImageZoomed ? 0 : horizontalDragOffset))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            guard !isDraggingDownToDismiss else { return }
            // 雙擊：已放大時彈簧還原至 1.0x；未放大時平滑放大至 2.5x 並進入沉浸全螢幕
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                if isImageZoomed {
                    zoomScale = 1.0
                    activePinchScale = 1.0
                    zoomPanOffset = .zero
                    activeZoomPanDelta = .zero
                } else {
                    zoomScale = 2.5
                    activePinchScale = 1.0
                    isChromeHidden = true
                }
            }
        }
        .onTapGesture(count: 1) {
            guard !isDraggingDownToDismiss else { return }
            // 單擊：切換頂部與底部工具列顯隱
            withAnimation(.easeInOut(duration: 0.2)) {
                isChromeHidden.toggle()
            }
        }
        .gesture(cardMagnifyGesture())
        .simultaneousGesture(cardDragGesture(viewportSize: size))
    }

    private func cardMagnifyGesture() -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                activePinchScale = max(0.8, min(4.5, value.magnification))
                if isImageZoomed && !isChromeHidden {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isChromeHidden = true
                    }
                }
            }
            .onEnded { value in
                let rawFinal = zoomScale * value.magnification
                if rawFinal <= 1.05 {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        zoomScale = 1.0
                        activePinchScale = 1.0
                        zoomPanOffset = .zero
                        activeZoomPanDelta = .zero
                    }
                } else {
                    let finalScale = min(4.0, rawFinal)
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        zoomScale = finalScale
                        activePinchScale = 1.0
                    }
                }
            }
    }

    private func cardDragGesture(viewportSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .onChanged { value in
                if isImageZoomed {
                    activeZoomPanDelta = value.translation
                    return
                }

                let dx = value.translation.width
                let dy = value.translation.height

                // 1. 若已經處於下拉返回狀態，直接 1:1 跟隨手指位移
                if isDraggingDownToDismiss {
                    dismissDragOffset = CGSize(width: dx, height: max(-10, dy))
                    return
                }

                // 2. 下拉手勢判定優先權：僅 iOS 支援下滑返回首頁卡片；macOS 不執行移動淡出手勢
                if Self.shouldAllowPullDownDismiss(), dy > 0 && (dy > abs(dx) * 0.55 || dy > 14) {
                    dragAxisLock = .vertical
                    isDraggingDownToDismiss = true
                    dismissDragOffset = CGSize(width: dx, height: dy)
                    return
                }

                // 3. 判斷水平滑動或鎖定
                if dragAxisLock == nil {
                    if abs(dx) > 6 || abs(dy) > 6 {
                        if Self.shouldAllowPullDownDismiss(), dy > 0 && dy > abs(dx) * 0.5 {
                            dragAxisLock = .vertical
                            isDraggingDownToDismiss = true
                            dismissDragOffset = CGSize(width: dx, height: dy)
                            return
                        } else if abs(dx) >= abs(dy) {
                            dragAxisLock = .horizontal
                        } else {
                            dragAxisLock = .vertical
                        }
                    }
                }

                if dragAxisLock == .vertical {
                    if Self.shouldAllowPullDownDismiss(), (dy > 0 || isDraggingDownToDismiss) {
                        isDraggingDownToDismiss = true
                        dismissDragOffset = CGSize(width: dx, height: max(-10, dy))
                    }
                    return
                }

                guard dragAxisLock == .horizontal else { return }

                // 水平滑動時若使用者突然朝下拖曳 (dy > 24 且 dy > abs(dx) * 1.2)，轉向為下拉返回
                if Self.shouldAllowPullDownDismiss(), dy > 24 && dy > abs(dx) * 1.2 {
                    dragAxisLock = .vertical
                    horizontalDragOffset = 0
                    isDraggingDownToDismiss = true
                    dismissDragOffset = CGSize(width: dx, height: dy)
                    return
                }

                let count = allArtworks.count
                let idx = currentIndex
                let isLeading = (idx == 0 && dx > 0)
                let isTrailing = (idx >= count - 1 && dx < 0)

                if isLeading || isTrailing {
                    horizontalDragOffset = dx * 0.28
                } else {
                    horizontalDragOffset = dx
                }
            }
            .onEnded { value in
                defer { dragAxisLock = nil }

                if isImageZoomed {
                    let currentScale = zoomScale
                    let maxPanX = max(40, (viewportSize.width * (currentScale - 1.0)) * 0.5)
                    let maxPanY = max(60, (viewportSize.height * (currentScale - 1.0)) * 0.5)
                    let targetX = min(max(zoomPanOffset.width + value.translation.width, -maxPanX), maxPanX)
                    let targetY = min(max(zoomPanOffset.height + value.translation.height, -maxPanY), maxPanY)
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        zoomPanOffset = CGSize(width: targetX, height: targetY)
                        activeZoomPanDelta = .zero
                    }
                    return
                }

                let dx = value.translation.width
                let dy = value.translation.height
                let predictedDx = value.predictedEndTranslation.width
                let predictedDy = value.predictedEndTranslation.height

                // 下拉返回結束判定
                if isDraggingDownToDismiss {
                    if Self.shouldDismissOnEnded(dragY: dy, predictedDy: predictedDy) {
                        performAnimatedDismiss()
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            isDraggingDownToDismiss = false
                            dismissDragOffset = .zero
                        }
                    }
                    return
                }

                let threshold: CGFloat = min(75.0, viewportSize.width * 0.18)
                let idx = currentIndex
                let count = allArtworks.count

                if (dx < -threshold || predictedDx < -140), idx + 1 < count {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selectFilmstripItem(allArtworks[idx + 1])
                        horizontalDragOffset = 0
                    }
                } else if (dx > threshold || predictedDx > 140), idx > 0 {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selectFilmstripItem(allArtworks[idx - 1])
                        horizontalDragOffset = 0
                    }
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        horizontalDragOffset = 0
                    }
                }
            }
    }

    private func singlePhotoView(record: ArtworkRecord, size: CGSize, isCurrent: Bool) -> some View {
        let layoutMetrics = Self.contentLayoutMetrics(viewportSize: size, isChromeHidden: isChromeHidden)

        return ZStack {
            if let image = loadUIImage(for: record) {
                let targetTransform = Self.calculateTargetTransform(
                    targetRect: cardFrames[record.id],
                    imageSize: image.size,
                    viewportSize: layoutMetrics.maxSize
                )

                let effectiveScale: CGFloat = {
                    guard isCurrent else { return 1.0 }
                    if isDismissing {
                        return dismissAnimScale
                    }
                    if isDraggingDownToDismiss {
                        let dragProgress = min(1.0, max(0, dismissDragOffset.height) / 280.0)
                        return 1.0 - dragProgress * max(0.18, (1.0 - targetTransform.scale) * 0.65)
                    }
                    if isImageZoomed {
                        return zoomScale * activePinchScale
                    }
                    return 1.0
                }()

                let effectiveOffset: CGSize = {
                    guard isCurrent else { return CGSize(width: 0, height: layoutMetrics.yOffset) }
                    if isDismissing {
                        return dismissAnimOffset
                    }
                    if isDraggingDownToDismiss {
                        let dragProgress = min(1.0, max(0, dismissDragOffset.height) / 280.0)
                        return CGSize(
                            width: dismissDragOffset.width + dragProgress * (targetTransform.offset.width * 0.18),
                            height: dismissDragOffset.height + layoutMetrics.yOffset * (1.0 - dragProgress)
                        )
                    }
                    if isImageZoomed {
                        return CGSize(
                            width: zoomPanOffset.width + activeZoomPanDelta.width,
                            height: zoomPanOffset.height + activeZoomPanDelta.height
                        )
                    }
                    return CGSize(width: 0, height: layoutMetrics.yOffset)
                }()

                let effectiveCornerRadius: CGFloat = {
                    guard isCurrent else { return 0 }
                    if isDismissing {
                        return dismissAnimCornerRadius
                    }
                    if isDraggingDownToDismiss {
                        let dragProgress = min(1.0, max(0, dismissDragOffset.height) / 280.0)
                        return dragProgress * 8.0
                    }
                    return 0
                }()

                Group {
                    #if canImport(UIKit)
                    Image(uiImage: image)
                        .resizable()
                    #else
                    Image(nsImage: image)
                        .resizable()
                    #endif
                }
                    .scaledToFit()
                    .frame(maxWidth: layoutMetrics.maxSize.width, maxHeight: layoutMetrics.maxSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: effectiveCornerRadius, style: .continuous))
                    .scaleEffect(effectiveScale)
                    .offset(effectiveOffset)
                    .opacity(!isCurrent && (isDraggingDownToDismiss || isDismissing) ? 0.0 : 1.0)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: - 3. 底部控制列（縮圖膠卷滾動條 + 左導出、中[愛心+資訊]、右垃圾桶）
    private func bottomControlsStack(record: ArtworkRecord) -> some View {
        VStack(spacing: 16) {
            // 底部縮圖膠卷 (Filmstrip Scrubber)
            filmstripScrubberBar

            // Apple Photos 標準工具列按鈕（左圓導出、中膠囊[愛心+資訊]、右圓刪除）
            toolbarButtons(record: record)
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: - 3.1 縮圖膠卷滾動條 (Filmstrip Scrubber)
    private var filmstripScrubberBar: some View {
        let currentWidth: CGFloat = 26
        let currentHeight: CGFloat = 36
        let normalWidth: CGFloat = 19
        let normalHeight: CGFloat = 26

        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: 4.5) {
                    ForEach(allArtworks) { stripItem in
                        let isCurrent = (stripItem.id == currentArtworkID)
                        Button {
                            selectFilmstripItem(stripItem)
                        } label: {
                            ZStack {
                                if let thumbData = stripItem.displayPreviewData,
                                   let pImage = PlatformImage(data: thumbData) {
                                    Group {
                                        #if canImport(UIKit)
                                        Image(uiImage: pImage)
                                            .resizable()
                                        #else
                                        Image(nsImage: pImage)
                                            .resizable()
                                        #endif
                                    }
                                        .scaledToFill()
                                        .frame(
                                            width: isCurrent ? currentWidth : normalWidth,
                                            height: isCurrent ? currentHeight : normalHeight
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: isCurrent ? 2.5 : 2, style: .continuous))
                                } else {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(Color(white: 0.25))
                                        .frame(
                                            width: isCurrent ? currentWidth : normalWidth,
                                            height: isCurrent ? currentHeight : normalHeight
                                        )
                                }
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: isCurrent ? 2.5 : 2, style: .continuous)
                                    .strokeBorder(.white, lineWidth: isCurrent ? 1.6 : 0.0)
                            )
                            .opacity(isCurrent ? 1.0 : 0.56)
                        }
                        .buttonStyle(.chromePressable)
                        .id(stripItem.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 3)
            }
            .onAppear {
                proxy.scrollTo(currentArtworkID, anchor: .center)
            }
            .onChange(of: currentArtworkID) { _, newID in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }

    // MARK: - 3.2 底部工具列（左圓導出、中膠囊[愛心+資訊]、右圓刪除）
    private func toolbarButtons(record: ArtworkRecord) -> some View {
        let iconFontSize = ChromeMetrics.iconPointSize
        let pillHeight = ChromeMetrics.circle

        return HStack(alignment: .center) {
            // 左側獨立圓形按鈕：導出 (Share / Export)
            Button {
                exportArtwork(record)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: iconFontSize, weight: .medium))
                    .foregroundStyle(.white)
                    .detailLiquidGlassCircle(size: pillHeight)
            }
            .buttonStyle(.chromePressable)
            .accessibilityLabel("導出")
            .accessibilityIdentifier("artwork_detail_share_button")

            Spacer()

            // 中央膠囊：只保留【愛心】跟【資訊】(兩端留白適度加回一半，保持優美比例)
            HStack(spacing: 4) {
                // 愛心 / 收藏 (Favorite)
                Button {
                    toggleFavorite(record)
                } label: {
                    Image(systemName: record.isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: iconFontSize, weight: .medium))
                        .foregroundStyle(record.isFavorite ? .pink : .white)
                        .symbolEffect(.bounce, value: record.isFavorite)
                        .frame(width: 40, height: pillHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.chromePressable)
                .accessibilityLabel(record.isFavorite ? "取消最愛" : "最愛")
                .accessibilityIdentifier("artwork_detail_favorite_button")

                // ℹ️ 資訊與導出設定 (Info Sheet)
                Button {
                    showingInfoSheet = true
                } label: {
                    Image(systemName: showingInfoSheet ? "info.circle.fill" : "info.circle")
                        .font(.system(size: iconFontSize, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: pillHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.chromePressable)
                .accessibilityLabel("資訊")
                .accessibilityIdentifier("artwork_detail_info_button")
            }
            .padding(.horizontal, 8)
            .frame(height: pillHeight)
            .detailLiquidGlassCapsule(horizontalPadding: 0)

            Spacer()

            // 右側獨立圓形按鈕：垃圾桶刪除 (Delete)
            Button(role: .destructive) {
                showingDeleteAlert = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: iconFontSize, weight: .medium))
                    .foregroundStyle(.white)
                    .detailLiquidGlassCircle(size: pillHeight)
            }
            .buttonStyle(.chromePressable)
            .accessibilityLabel("刪除")
            .accessibilityIdentifier("artwork_detail_delete_button")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 互動邏輯
    private func selectFilmstripItem(_ item: ArtworkRecord) {
        guard item.id != currentArtworkID else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            currentArtworkID = item.id
            zoomScale = 1.0
            activePinchScale = 1.0
            zoomPanOffset = .zero
            activeZoomPanDelta = .zero
        }
        prefetchNeighboringImages()
    }

    private func performDismiss() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private func currentTargetTransform() -> TargetTransform {
        let vpSize = currentViewportSize.width > 0 ? currentViewportSize : CGSize(width: 393, height: 852)
        guard let record = currentRecord else {
            return TargetTransform(
                scale: 0.54,
                offset: CGSize(width: 0, height: vpSize.height * 0.35)
            )
        }
        let targetRect = cardFrames[record.id]
        let imgSize = loadUIImage(for: record)?.size ?? CGSize(width: 1000, height: 1000)
        return Self.calculateTargetTransform(
            targetRect: targetRect,
            imageSize: imgSize,
            viewportSize: vpSize
        )
    }

    private func performAnimatedDismiss() {
        guard !isDismissing else { return }
        guard Self.usesFlybackDismissAnimation() else {
            performDismiss()
            return
        }
        let target = currentTargetTransform()
        
        let currentDragProgress = min(1.0, max(0, dismissDragOffset.height) / 280.0)
        dismissAnimScale = 1.0 - currentDragProgress * max(0.18, (1.0 - target.scale) * 0.65)
        dismissAnimOffset = CGSize(
            width: dismissDragOffset.width + currentDragProgress * (target.offset.width * 0.18),
            height: dismissDragOffset.height
        )
        dismissAnimCornerRadius = currentDragProgress * 8.0

        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            isDismissing = true
            isDraggingDownToDismiss = true
            dismissAnimScale = target.scale
            dismissAnimOffset = target.offset
            dismissAnimCornerRadius = 8.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            performDismiss()
        }
    }

    private func performBackDismiss() {
        guard !isDismissing else { return }
        guard Self.usesFlybackDismissAnimation() else {
            performDismiss()
            return
        }
        let target = currentTargetTransform()
        
        dismissAnimScale = 1.0
        dismissAnimOffset = .zero
        dismissAnimCornerRadius = 0.0

        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            isDismissing = true
            isDraggingDownToDismiss = true
            dismissAnimScale = target.scale
            dismissAnimOffset = target.offset
            dismissAnimCornerRadius = 8.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            performDismiss()
        }
    }

    private func prefetchNeighboringImages() {
        let idx = currentIndex
        let neighbors = [idx - 1, idx + 1]
        Task(priority: .background) {
            for i in neighbors where allArtworks.indices.contains(i) {
                let rec = allArtworks[i]
                _ = loadUIImage(for: rec)
            }
        }
    }

    private func toggleFavorite(_ record: ArtworkRecord) {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
            record.isFavorite.toggle()
            try? modelContext.save()
        }
    }

    private func exportArtwork(_ record: ArtworkRecord) {
        #if os(macOS)
        let items = ArtworkExportHelper.exportDirectoryItems(for: [record])
        if !items.isEmpty {
            let written = ExportDirectoryService.shared.saveExportedItems(items)
            if !written.isEmpty {
                ExportDirectoryService.shared.revealInFinder(urls: written)
            }
        }
        #else
        let urls = ArtworkExportHelper.exportShareFileURLs(for: [record])
        if !urls.isEmpty {
            shareItems = urls
            showingShareSheet = true
        } else if let img = loadUIImage(for: record) ?? ArtworkExportHelper.exportImage(for: record) {
            shareItems = [img]
            showingShareSheet = true
        }
        #endif
    }

    private func deleteArtwork(_ record: ArtworkRecord) {
        let nextItem = allArtworks.first(where: { $0.id != record.id })
        onDelete?(record)
        if let next = nextItem {
            currentArtworkID = next.id
        } else {
            performAnimatedDismiss()
        }
    }

    private func prepareAndLaunchEditor(for record: ArtworkRecord) {
        guard !isPreparingEdit else { return }
        isPreparingEdit = true
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        Task {
            let session = await ArtworkEditSessionBuilder.makeSessionAsync(for: record)
            self.isPreparingEdit = false
            if let onOpenEditor {
                onOpenEditor(session, record)
            } else {
                self.editingSession = session
                let img = loadUIImage(for: record)
                onReEdit?(record, img)
            }
        }
    }

    private func loadUIImage(for record: ArtworkRecord) -> PlatformImage? {
        if let cached = ArtworkPreviewImageCache.image(for: record.id) {
            return cached
        }
        if let data = record.displayPreviewData, let img = ArtworkPreviewImageCache.image(for: data) {
            ArtworkPreviewImageCache.store(img, for: record.id)
            return img
        }
        if let generated = ArtworkExportHelper.exportImage(for: record) {
            ArtworkPreviewImageCache.store(generated, for: record.id)
            return generated
        }
        return nil
    }

    private func datePillPrimaryString(from date: Date) -> String {
        let calendar = Calendar.current
        let isCurrentYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.dateFormat = isCurrentYear ? "M月d日" : "yyyy年M月d日"
        return formatter.string(from: date)
    }

    private func datePillTimeString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func recordSubtitle(_ record: ArtworkRecord) -> String {
        let camera = record.exif.cameraDisplayString
        if !camera.isEmpty {
            return camera
        }
        if !record.title.isEmpty && record.title != "Untitled" {
            return record.title
        }
        return ""
    }

    #if os(macOS)
    private func toggleFullScreen() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            isFullScreen.toggle()
            if isFullScreen {
                isChromeHidden = true
            } else {
                isChromeHidden = false
            }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            let targetWindow = window.sheetParent ?? window
            let isNativeFS = targetWindow.styleMask.contains(.fullScreen)
            if isFullScreen != isNativeFS {
                targetWindow.toggleFullScreen(nil)
            }
        }
    }

    private func exitFullScreen() {
        guard isFullScreen else { return }
        toggleFullScreen()
    }
    #endif
}

private struct ArtworkDetailMacInteractionsModifier: ViewModifier {
    let canPrevious: Bool
    let canNext: Bool
    let hasModalPresented: Bool
    let isFullScreen: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onExport: () -> Void
    let onDismiss: () -> Void
    let onExitFullScreen: () -> Void

    #if os(macOS)
    @FocusState private var isFocused: Bool
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onAppear {
                isFocused = true
            }
            .onChange(of: hasModalPresented) { _, presented in
                if !presented {
                    isFocused = true
                }
            }
            .onKeyPress(.leftArrow) {
                guard !hasModalPresented, canPrevious else { return .ignored }
                onPrevious()
                return .handled
            }
            .onKeyPress(.rightArrow) {
                guard !hasModalPresented, canNext else { return .ignored }
                onNext()
                return .handled
            }
            .onKeyPress(.return) {
                guard !hasModalPresented else { return .ignored }
                onExport()
                return .handled
            }
            .onKeyPress(.escape) {
                guard !hasModalPresented else { return .ignored }
                if isFullScreen {
                    onExitFullScreen()
                    return .handled
                }
                onDismiss()
                return .handled
            }
        #else
        content
        #endif
    }
}
