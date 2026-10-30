import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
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
    public var onReEdit: ((ArtworkRecord, UIImage?) -> Void)?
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

    /// 點擊畫面隱藏/顯示上下工具列（沉浸式全螢幕檢視）
    @State private var isChromeHidden: Bool = false
    @State private var showingInfoSheet: Bool = false
    @State private var showingDeleteAlert: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var shareItems: [Any] = []

    /// 編輯狀態：直接在預覽頁面內彈出 EditorView，消除與外層 fullScreenCover 的競爭衝突
    @State private var editingSession: EditSession? = nil
    @State private var isPreparingEdit: Bool = false

    public init(
        record: ArtworkRecord,
        onReEdit: ((ArtworkRecord, UIImage?) -> Void)? = nil,
        onDelete: ((ArtworkRecord) -> Void)? = nil
    ) {
        self.initialArtworkID = record.id
        self._currentArtworkID = State(initialValue: record.id)
        self.onReEdit = onReEdit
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

    public var body: some View {
        ZStack {
            // 背景底色：深色沉浸式全螢幕
            Color.black
                .ignoresSafeArea()

            if let activeRecord = currentRecord {
                // 1. 中央核心圖片檢視區（支援雙指縮放、雙擊放大、拖曳平移）
                GeometryReader { proxy in
                    mainPhotoViewer(record: activeRecord, size: proxy.size)
                }

                // 2. 頂部與底部懸浮控制列（常駐視圖樹，透過 opacity/offset 切換，消除視圖增刪抖動）
                VStack {
                    topOverlayNavigationBar(record: activeRecord)
                        .opacity(isChromeHidden ? 0.0 : 1.0)
                        .offset(y: isChromeHidden ? -18 : 0)

                    Spacer()

                    bottomControlsStack(record: activeRecord)
                        .opacity(isChromeHidden ? 0.0 : 1.0)
                        .offset(y: isChromeHidden ? 22 : 0)
                }
                .allowsHitTesting(!isChromeHidden)
                .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isChromeHidden)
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
        .fullScreenCover(item: $editingSession, onDismiss: {
            #if canImport(UIKit)
            ArtworkPreviewImageCache.clear()
            #endif
            prefetchNeighboringImages()
        }) { session in
            EditorView(session: session)
        }
        .onAppear {
            prefetchNeighboringImages()
        }
    }

    // MARK: - 1. 頂部懸浮導覽列 (ChekiLens 原生風格：返回 + 日期時間藥丸 + 編輯按鈕)
    private func topOverlayNavigationBar(record: ArtworkRecord) -> some View {
        HStack(alignment: .center, spacing: ChromeMetrics.groupSpacing) {
            // 左側：圓形液態玻璃返回按鈕
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .detailLiquidGlassCircle(size: ChromeMetrics.circle)
            }
            .buttonStyle(.plain)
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
            .buttonStyle(.plain)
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
            .buttonStyle(.plain)
            .disabled(isPreparingEdit)
            .accessibilityLabel("編輯")
            .accessibilityIdentifier("artwork_detail_edit_button")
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

                if dragAxisLock == nil {
                    if abs(dx) > 6 || abs(dy) > 6 {
                        dragAxisLock = abs(dx) >= abs(dy) ? .horizontal : .vertical
                    }
                }

                guard dragAxisLock == .horizontal else { return }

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
                let predictedDx = value.predictedEndTranslation.width
                let threshold: CGFloat = min(75.0, viewportSize.width * 0.18)
                let idx = currentIndex
                let count = allArtworks.count

                if (dx < -threshold || predictedDx < -140), idx + 1 < count {
                    #if canImport(UIKit)
                    UISelectionFeedbackGenerator().selectionChanged()
                    #endif
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selectFilmstripItem(allArtworks[idx + 1])
                        horizontalDragOffset = 0
                    }
                } else if (dx > threshold || predictedDx > 140), idx > 0 {
                    #if canImport(UIKit)
                    UISelectionFeedbackGenerator().selectionChanged()
                    #endif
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
        ZStack {
            if let image = loadUIImage(for: record) {
                let effectiveScale = isCurrent ? (zoomScale * activePinchScale) : 1.0
                let effectiveOffset = isCurrent ? CGSize(
                    width: zoomPanOffset.width + activeZoomPanDelta.width,
                    height: zoomPanOffset.height + activeZoomPanDelta.height
                ) : .zero

                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(effectiveScale)
                    .offset(effectiveOffset)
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
                                   let uiImage = UIImage(data: thumbData) {
                                    Image(uiImage: uiImage)
                                        .resizable()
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
                        .buttonStyle(.plain)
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
            .buttonStyle(.plain)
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
                .buttonStyle(.plain)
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
                .buttonStyle(.plain)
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
            .buttonStyle(.plain)
            .accessibilityLabel("刪除")
            .accessibilityIdentifier("artwork_detail_delete_button")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 互動邏輯
    private func selectFilmstripItem(_ item: ArtworkRecord) {
        guard item.id != currentArtworkID else { return }
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            currentArtworkID = item.id
            zoomScale = 1.0
            activePinchScale = 1.0
            zoomPanOffset = .zero
            activeZoomPanDelta = .zero
        }
        prefetchNeighboringImages()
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
        if let img = loadUIImage(for: record) ?? ArtworkExportHelper.exportImage(for: record) {
            shareItems = [img]
            showingShareSheet = true
        }
    }

    private func deleteArtwork(_ record: ArtworkRecord) {
        let nextItem = allArtworks.first(where: { $0.id != record.id })
        onDelete?(record)
        if let next = nextItem {
            currentArtworkID = next.id
        } else {
            dismiss()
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
            self.editingSession = session
            self.isPreparingEdit = false
            let img = loadUIImage(for: record)
            onReEdit?(record, img)
        }
    }

    private func loadUIImage(for record: ArtworkRecord) -> UIImage? {
        #if canImport(UIKit)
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
        #endif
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
}
