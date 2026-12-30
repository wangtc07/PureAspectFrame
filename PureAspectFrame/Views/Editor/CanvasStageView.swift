import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 上方主畫布舞台視圖 (Aspect-Fit 完整全覽、單一排版引擎 FrameScene + FramePainter 驅動、嚴格隔離手勢 E21)
public struct CanvasStageView: View {
    @Bindable var session: EditSession
    var currentLevel: EditorBottomLevel
    @Binding var isBottomPanelCollapsed: Bool

    // 手勢追蹤
    @State private var dragOffset: CGSize = .zero
    @State private var pinchScale: CGFloat = 1.0
    @State private var dragStartCrop: CropTransform? = nil
    @State private var pinchStartCrop: CropTransform? = nil

    // 舞台整體縮放檢視 (支援雙指自畫框外縮小檢視整體)
    /// 與成品預覽共用時（macOS）切換不會重置位置與縮放；沒有傳入就用自己的。
    var sharedTransform: StageTransform?
    @State private var ownTransform = StageTransform()
    private var stageTransform: StageTransform { sharedTransform ?? ownTransform }
    private var stageZoomScale: CGFloat {
        get { stageTransform.scale }
        nonmutating set { stageTransform.scale = newValue }
    }
    private var stageZoomOffset: CGSize {
        get { stageTransform.offset }
        nonmutating set { stageTransform.offset = newValue }
    }
    private var stageBaseScale: CGFloat {
        get { stageTransform.baseScale }
        nonmutating set { stageTransform.baseScale = newValue }
    }
    private var stageBaseOffset: CGSize {
        get { stageTransform.baseOffset }
        nonmutating set { stageTransform.baseOffset = newValue }
    }
    /// 長按照片進入的臨時裁切；雙擊套用，點空白取消並還原。
    @State private var isQuickCropping = false
    @State private var quickCropCheckpoint: CropTransform?
    /// 裁切期間凍結／只擴大的出血繪製範圍，避免跟手重算外框造成邊框晃動。
    @State private var cropBleedBounds: CGRect?
    @AppStorage(EditorGestureTips.tipSeenKey) private var hasSeenGestureTip = false
    @State private var showGestureTip = false
    /// 底部編輯欄與鍵盤佔掉的高度。畫布座標維持不變，只依這個高度重算中心與比例。
    var reservedBottom: CGFloat
    /// 鍵盤動畫進行中不改繪製基準，避免寬高跟著動畫重排。
    var referenceLocked: Bool
    /// 正式「裁切」調整層雙擊套用時回呼（確認選項並回到上一層）。
    var onConfirmCropOption: (() -> Void)?
    /// 鍵盤收合時的適配比例。縮小與復原都相對這張完整圖做中心縮放，避免重排寬高。
    @State private var referenceFit: CGFloat = 0

    public struct FitPlacement: Equatable {
        public var paintFit: CGFloat
        public var scale: CGFloat
        public var center: CGPoint
    }

    /// 以穩定繪製比例產出視覺縮放與中心點。比例只有一個，中心是剩餘區域的中心。
    public static func fitPlacement(
        slotSize: CGSize,
        canvasSize: CGSize,
        reservedBottom: CGFloat,
        referenceFit: CGFloat,
        margin: CGFloat = 24
    ) -> FitPlacement {
        let reserved = max(0, reservedBottom)
        let availableWidth = max(margin, slotSize.width)
        let availableHeight = max(margin, slotSize.height - reserved)
        let fit: CGFloat
        if canvasSize.width > 0, canvasSize.height > 0 {
            fit = min(
                (availableWidth - margin) / canvasSize.width,
                (availableHeight - margin) / canvasSize.height
            )
        } else {
            fit = 0
        }
        let safeFit = max(0, fit)
        let paintFit = referenceFit > 0 ? referenceFit : safeFit
        let scale = paintFit > 0 ? safeFit / paintFit : 1
        return FitPlacement(
            paintFit: paintFit,
            scale: scale,
            center: CGPoint(x: slotSize.width / 2, y: availableHeight / 2)
        )
    }

    /// 裁切出血可超出畫布，但版面錨點始終是畫布本身，避免邊框被內容外擴推走。
    public struct CropBleedLayout: Equatable {
        public var contentRect: CGRect
        public var contentOrigin: CGPoint
        /// 繪製層左上對應 contentOrigin；偏移此值後 scene (0,0) 對準版面左上。
        public var paintAlignOffset: CGSize
    }

    public static func cropBleedLayout(
        canvasSize: CGSize,
        imageRect: CGRect,
        expandForCrop: Bool
    ) -> CropBleedLayout {
        let canvasRect = CGRect(origin: .zero, size: canvasSize)
        let contentRect = expandForCrop ? canvasRect.union(imageRect) : canvasRect
        return cropBleedLayout(contentRect: contentRect)
    }

    public static func cropBleedLayout(contentRect: CGRect) -> CropBleedLayout {
        let origin = contentRect.origin
        return CropBleedLayout(
            contentRect: contentRect,
            contentOrigin: origin,
            // contentOrigin 為負時向左／上偏移，讓 scene 原點停在版面 (0,0)
            paintAlignOffset: CGSize(width: origin.x, height: origin.y)
        )
    }

    /// 進入裁切時預留 padding；之後只擴大、不縮小，拖曳時繪製外框穩定。
    public static func stabilizedCropBleedBounds(
        canvasSize: CGSize,
        imageRect: CGRect,
        previous: CGRect?,
        padFactor: CGFloat = 0.75
    ) -> CGRect {
        let canvasRect = CGRect(origin: .zero, size: canvasSize)
        let needed = canvasRect.union(imageRect)
        if let previous {
            return previous.union(needed)
        }
        let pad = max(canvasSize.width, canvasSize.height) * padFactor
        return needed.insetBy(dx: -pad, dy: -pad)
    }

    private var isOptionCropping: Bool {
        if case .adjust(_, .photoCrop) = currentLevel {
            return true
        }
        return false
    }

    private var isCropping: Bool {
        isQuickCropping || isOptionCropping
    }

    /// macOS 可放大到 100% 檢視細節，iOS 維持原上限。
    private static var stageMaximumScale: CGFloat {
        #if os(macOS)
        return 8.0
        #else
        return 3.0
        #endif
    }

    private var isStageZoomed: Bool {
        stageZoomScale > 1.05 || stageZoomScale < 0.95
    }

    // MARK: - 視覺樣式規範（細灰黑內部畫框線，無陰影模糊）
    public static let innerFrameStrokeStyle = StrokeStyle(lineWidth: 1.0, dash: [4, 3])
    public static func innerFrameColor(isDarkBackground: Bool) -> Color {
        isDarkBackground ? Color(hex: "#AEAEB2").opacity(0.85) : Color(hex: "#2C2C2E").opacity(0.8)
    }

    // MARK: - 切割指示線樣式常數
    public static let splitCutLineWidth: CGFloat = 1.0
    public static let splitCutLineBaseWidth: CGFloat = 2.0
    public static let splitCutLineWhiteColor: Color = Color.white.opacity(0.95)
    public static let splitCutLineDarkColor: Color = Color.black.opacity(0.65)

    public static func calculateCutLinePositions(totalWidth: CGFloat, splitSettings: SplitSettings) -> [CGFloat] {
        guard splitSettings.isEnabled, splitSettings.splitCount > 1 else { return [] }
        let count = splitSettings.splitCount
        let sliceWidth = totalWidth / CGFloat(count)
        var positions: [CGFloat] = []
        for i in 1..<count {
            positions.append(CGFloat(i) * sliceWidth)
        }
        return positions
    }

    public static func calculateSplitPreviewSlices(totalWidth: CGFloat, splitSettings: SplitSettings) -> [CGRect] {
        guard splitSettings.isEnabled, splitSettings.splitCount > 1 else {
            return [CGRect(x: 0, y: 0, width: totalWidth, height: 0)]
        }
        let count = CGFloat(splitSettings.splitCount)
        let totalGaps = (count - 1) * splitSettings.gapPx
        let availableWidth = max(0, totalWidth - totalGaps)
        let sliceWidth = availableWidth / count
        var slices: [CGRect] = []
        var currentX: CGFloat = 0
        for _ in 0..<splitSettings.splitCount {
            slices.append(CGRect(x: currentX, y: 0, width: sliceWidth, height: 0))
            currentX += sliceWidth + splitSettings.gapPx
        }
        return slices
    }

    public init(
        session: EditSession,
        currentLevel: EditorBottomLevel,
        isBottomPanelCollapsed: Binding<Bool>,
        reservedBottom: CGFloat = 0,
        referenceLocked: Bool = false,
        sharedTransform: StageTransform? = nil,
        onConfirmCropOption: (() -> Void)? = nil
    ) {
        self.sharedTransform = sharedTransform
        self.session = session
        self.currentLevel = currentLevel
        self._isBottomPanelCollapsed = isBottomPanelCollapsed
        self.reservedBottom = reservedBottom
        self.referenceLocked = referenceLocked
        self.onConfirmCropOption = onConfirmCropOption
    }

    // MARK: - 相容建構子 (供 UIWorkflowTests 使用)
    public init(
        image: CGImage,
        canvasRatio: CanvasRatio = .ig4x5,
        isLandscape: Bool = false,
        internalRatio: InternalCropRatio = .square1x1,
        isZeroCrop: Bool = false,
        borderSettings: Binding<BorderSettings> = .constant(BorderSettings()),
        backgroundMode: BackgroundMode = .white,
        footerSettings: FooterSettings = FooterSettings(),
        splitSettings: SplitSettings = SplitSettings(),
        exifMetadata: ExifMetadata = ExifMetadata(),
        showDistanceMarkers: Binding<Bool> = .constant(false),
        isBottomPanelCollapsed: Binding<Bool> = .constant(false),
        initialOffset: CGSize = .zero,
        initialScale: CGFloat = 1.0,
        initialIsAdjustingImage: Bool = false
    ) {
        let entry = PhotoEntry(
            pixelSize: CGSize(width: image.width, height: image.height),
            cgImage: image
        )
        self.init(
            session: EditSession(entries: [entry]),
            currentLevel: .basic,
            isBottomPanelCollapsed: isBottomPanelCollapsed
        )
    }

    public var body: some View {
        GeometryReader { geo in
            let scene = session.displayedScene
            let photo = currentPhotoCGImage
            let canvasW = CGFloat(scene.canvasSize.width)
            let canvasH = CGFloat(scene.canvasSize.height)

            if canvasW > 0, canvasH > 0 {
                let canvasSize = CGSize(width: canvasW, height: canvasH)
                let placement = Self.fitPlacement(
                    slotSize: geo.size,
                    canvasSize: canvasSize,
                    reservedBottom: reservedBottom,
                    referenceFit: referenceFit
                )
                let paintFit = placement.paintFit
                let centeredScale = placement.scale
                let visualFit = paintFit * centeredScale

                // 版面錨在畫布；出血用凍結／只擴大的 bounds 畫出黑底，拖曳不重算外框。
                let canvasPaintW = canvasW * paintFit
                let canvasPaintH = canvasH * paintFit
                let bleedContent: CGRect = {
                    guard isCropping else {
                        return CGRect(x: 0, y: 0, width: canvasW, height: canvasH)
                    }
                    return cropBleedBounds
                        ?? Self.stabilizedCropBleedBounds(
                            canvasSize: canvasSize,
                            imageRect: scene.imageRect,
                            previous: nil
                        )
                }()
                let bleed = Self.cropBleedLayout(contentRect: bleedContent)
                let paintW = bleed.contentRect.width * paintFit
                let paintH = bleed.contentRect.height * paintFit
                let paintAlign = CGSize(
                    width: bleed.paintAlignOffset.width * paintFit,
                    height: bleed.paintAlignOffset.height * paintFit
                )

                let cropW = CGFloat(scene.display.width) * paintFit
                let cropH = CGFloat(scene.display.height) * paintFit
                let cropX = CGFloat(scene.display.x) * paintFit
                let cropY = CGFloat(scene.display.y) * paintFit

                ZStack {
                    // 背景點擊與手勢區域：雙指縮放／拖移預覽、單擊收合底部、雙擊重設縮放
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(stageZoomGesture)
                        .onTapGesture(count: 2) {
                            resetStageZoom()
                        }
                        .onTapGesture(count: 1) {
                            if isQuickCropping {
                                cancelQuickCrop()
                            } else {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    isBottomPanelCollapsed.toggle()
                                }
                            }
                        }

                    // 以完整尺寸繪製，再用中心縮放進出，避免寬高動畫從左上角展開。
                    // 裁切出血與窗內主體同一張 Canvas／同一張圖，避免拖動時邊框區與窗內不同步。
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .frame(width: canvasPaintW, height: canvasPaintH)
                            .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 4)

                        Canvas { ctx, size in
                            ctx.withCGContext { cgContext in
                                FramePainter.paint(
                                    scene: scene,
                                    photo: photo,
                                    into: cgContext,
                                    scale: paintFit,
                                    drawGuides: true,
                                    dimmedOverflow: isCropping,
                                    contentOrigin: bleed.contentOrigin
                                )
                            }
                        }
                        .frame(width: paintW, height: paintH)
                        .offset(x: paintAlign.width, y: paintAlign.height)
                        .allowsHitTesting(false)

                        if isCropping {
                            RoundedRectangle(cornerRadius: 0)
                                .strokeBorder(
                                    Color.white.opacity(0.85),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                                )
                                .frame(width: cropW, height: cropH)
                                .position(x: cropX + cropW / 2.0, y: cropY + cropH / 2.0)
                                .allowsHitTesting(false)
                        }

                        // 長按照片區域進入裁切；裁切中改由雙擊套用。
                        Color.clear
                            .frame(width: max(1, cropW), height: max(1, cropH))
                            .position(x: cropX + cropW / 2.0, y: cropY + cropH / 2.0)
                            .contentShape(Rectangle())
                            .onLongPressGesture(minimumDuration: 0.45) {
                                beginQuickCrop()
                            }
                            .onTapGesture(count: 2) {
                                confirmCropGesture()
                            }
                    }
                    // 版面尺寸鎖在畫布；出血可畫出邊界，且不加 compositingGroup 以免裁掉黑底溢出。
                    .frame(width: canvasPaintW, height: canvasPaintH, alignment: .topLeading)
                    .transaction { $0.animation = nil }
                    .scaleEffect(centeredScale, anchor: .center)
                    .offset(
                        x: placement.center.x - geo.size.width / 2,
                        y: placement.center.y - geo.size.height / 2
                    )
                    .onTapGesture(count: 1) {
                        if isQuickCropping {
                            cancelQuickCrop()
                        }
                    }
                    .simultaneousGesture(stageZoomGesture)
                    .simultaneousGesture(cropDragGesture(scene: scene, scaleFactor: visualFit))
                    .simultaneousGesture(cropPinchGesture(scene: scene))
                    .simultaneousGesture(borderDragGesture(scene: scene))
                    .simultaneousGesture(infoDragGesture(scene: scene))
                    .scaleEffect(stageZoomScale, anchor: .center)
                    .offset(stageZoomOffset)

                    if showGestureTip {
                        gestureTipBanner
                            .padding(.horizontal, 20)
                            .padding(.bottom, max(24, reservedBottom + 12))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                #if os(macOS)
                .macTrackpadGestures(
                        isZoomed: { stageTransform.isZoomed },
                        onPan: { delta in
                            stageZoomOffset = CGSize(
                                width: stageZoomOffset.width + delta.width,
                                height: stageZoomOffset.height + delta.height
                            )
                            stageBaseOffset = stageZoomOffset
                        },
                        onSwipe: { direction in
                            guard !isCropping else { return }
                            session.selectAdjacentPhoto(direction == .previous ? -1 : 1)
                        },
                        onSmartZoom: { anchor in
                            guard !isCropping else { return }
                            smartZoomStage(
                                anchor: anchor,
                                actualScale: actualPhotoScale(scene: scene, visualFit: visualFit)
                            )
                        }
                )
                #endif
                #if os(macOS)
                .macGrabCursor(
                    isGrabbable: stageTransform.isZoomed && !isCropping,
                    isDragging: stageTransform.isPanning
                )
                #endif
                .onAppear {
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                    if !hasSeenGestureTip {
                        showGestureTip = true
                    }
                }
                .onChange(of: reservedBottom) { _, _ in
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                }
                .onChange(of: geo.size) { _, _ in
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                }
                .onChange(of: scene.canvasSize.width) { _, _ in
                    // 橫式（如 3:2）與直式的適配比例不同；沿用舊基準會讓畫布超出螢幕寬、看起來偏右。
                    referenceFit = 0
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                }
                .onChange(of: scene.canvasSize.height) { _, _ in
                    referenceFit = 0
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                }
                .onChange(of: isCropping) { _, cropping in
                    if cropping {
                        cropBleedBounds = Self.stabilizedCropBleedBounds(
                            canvasSize: canvasSize,
                            imageRect: scene.imageRect,
                            previous: nil
                        )
                    } else {
                        cropBleedBounds = nil
                    }
                }
                .onChange(of: scene.imageRect) { _, imageRect in
                    guard isCropping else { return }
                    let grown = Self.stabilizedCropBleedBounds(
                        canvasSize: canvasSize,
                        imageRect: imageRect,
                        previous: cropBleedBounds
                    )
                    if cropBleedBounds != grown {
                        cropBleedBounds = grown
                    }
                }
            } else {
                Color.clear
            }
        }
    }

    private func captureReferenceIfNeeded(slotSize: CGSize, canvasSize: CGSize) {
        guard referenceFit == 0, !referenceLocked else { return }
        let unlocked = Self.fitPlacement(
            slotSize: slotSize,
            canvasSize: canvasSize,
            reservedBottom: reservedBottom,
            referenceFit: 0
        )
        guard unlocked.paintFit > 0 else { return }
        referenceFit = unlocked.paintFit
    }

    private var currentPhotoCGImage: CGImage? {
        let entry = session.entries.first(where: { $0.id == session.selectedPhotoID }) ?? session.entries.first
        return entry?.cgImage
    }

    private var gestureTipBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(EditorGestureTips.tipMessage)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                hasSeenGestureTip = true
                withAnimation(.easeOut(duration: 0.2)) {
                    showGestureTip = false
                }
            } label: {
                Text("知道了")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
        )
    }

    #if os(macOS)
    /// 照片 1:1 顯示（一顆檔案像素對一顆螢幕像素）所需的舞台縮放。
    private func actualPhotoScale(scene: FrameScene, visualFit: CGFloat) -> CGFloat {
        guard let photo = currentPhotoCGImage, scene.imageRect.width > 0, visualFit > 0 else { return 2 }
        let backing = NSScreen.main?.backingScaleFactor ?? 2
        let pointsAtFit = scene.imageRect.width * visualFit
        return CGFloat(photo.width) / max(pointsAtFit, 1) / backing
    }

    private func smartZoomStage(anchor: CGSize, actualScale: CGFloat) {
        let target = min(Self.stageMaximumScale, StageTransform.smartZoomTarget(current: stageZoomScale, actual: actualScale))
        let offset = target <= 1.0001
            ? CGSize.zero
            : StageTransform.offsetKeepingAnchor(
                anchor: anchor,
                oldScale: stageZoomScale,
                newScale: target,
                offset: stageZoomOffset
            )
        withAnimation(.easeOut(duration: 0.2)) {
            stageZoomScale = target
            stageBaseScale = target
            stageZoomOffset = offset
            stageBaseOffset = offset
        }
    }
    #endif

    private func resetStageZoom() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            stageZoomScale = 1.0
            stageZoomOffset = .zero
            stageBaseScale = 1.0
            stageBaseOffset = .zero
        }
    }

    private func beginQuickCrop() {
        guard !isCropping, let id = session.selectedPhotoID else { return }
        quickCropCheckpoint = session.crop(for: id)
            isQuickCropping = true
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    private func confirmCropGesture() {
        if isQuickCropping {
            quickCropCheckpoint = nil
            isQuickCropping = false
            #if canImport(UIKit)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
            return
        }
        if isOptionCropping {
            onConfirmCropOption?()
        } else {
            resetStageZoom()
        }
    }

    private func cancelQuickCrop() {
        guard isQuickCropping else { return }
        if let id = session.selectedPhotoID, let checkpoint = quickCropCheckpoint {
            session.editCrop(for: id) { $0 = checkpoint }
        }
        quickCropCheckpoint = nil
        isQuickCropping = false
    }

    // MARK: - 整體畫框縮放手勢（空白處與畫布上都可用；裁切中改由裁切手勢接手捏合）
    private var stageZoomGesture: some Gesture {
        SimultaneousGesture(
            MagnificationGesture()
                .onChanged { val in
                    guard !isCropping else { return }
                    let newScale = stageBaseScale * val
                    stageZoomScale = max(0.4, min(Self.stageMaximumScale, newScale))
                }
                .onEnded { _ in
                    guard !isCropping else { return }
                    stageBaseScale = stageZoomScale
                },
            DragGesture()
                .onChanged { val in
                    guard isStageZoomed, !isCropping else { return }
                    stageTransform.isPanning = true
                    stageZoomOffset = CGSize(
                        width: stageBaseOffset.width + val.translation.width,
                        height: stageBaseOffset.height + val.translation.height
                    )
                }
                .onEnded { _ in
                    stageTransform.isPanning = false
                    guard isStageZoomed, !isCropping else { return }
                    stageBaseOffset = stageZoomOffset
                }
        )
    }

    // MARK: - 手勢配置
    private func cropDragGesture(scene: FrameScene, scaleFactor: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { val in
                guard isCropping else { return }
                guard let id = session.selectedPhotoID else { return }
                if dragStartCrop == nil {
                    dragStartCrop = session.crop(for: id)
                }
                guard let base = dragStartCrop else { return }
                let current = session.crop(for: id)

                let panInPixels = CGPoint(
                    x: val.translation.width / scaleFactor,
                    y: val.translation.height / scaleFactor
                )
                let photoSize = currentPhotoCGImage.map { CGSize(width: $0.width, height: $0.height) }
                    ?? CGSize(width: scene.display.width, height: scene.display.height)
                let pixelAspect = photoSize.height > 0 ? Double(photoSize.width) / Double(photoSize.height) : 1.0
                let adjustment = authoringCropAdjustment(
                    display: scene.display,
                    panInScenePixels: panInPixels,
                    compositionQuarterTurns: scene.compositionQuarterTurns
                )
                let updated = invertCropTransform(
                    currentCrop: CropTransform(scale: current.scale, offsetX: base.offsetX, offsetY: base.offsetY),
                    display: adjustment.display,
                    pixelAspect: pixelAspect,
                    panTranslation: adjustment.pan,
                    pinchFactor: 1.0
                )
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    session.editCrop(for: id) {
                        $0.offsetX = updated.offsetX
                        $0.offsetY = updated.offsetY
                    }
                }
            }
            .onEnded { _ in
                dragStartCrop = nil
            }
    }

    private func cropPinchGesture(scene: FrameScene) -> some Gesture {
        MagnificationGesture()
            .onChanged { val in
                guard isCropping else { return }
                guard let id = session.selectedPhotoID else { return }
                if pinchStartCrop == nil {
                    pinchStartCrop = session.crop(for: id)
                }
                guard let base = pinchStartCrop else { return }
                let current = session.crop(for: id)

                let photoSize = currentPhotoCGImage.map { CGSize(width: $0.width, height: $0.height) }
                    ?? CGSize(width: scene.display.width, height: scene.display.height)
                let pixelAspect = photoSize.height > 0 ? Double(photoSize.width) / Double(photoSize.height) : 1.0
                let adjustment = authoringCropAdjustment(
                    display: scene.display,
                    panInScenePixels: .zero,
                    compositionQuarterTurns: scene.compositionQuarterTurns
                )
                let updated = invertCropTransform(
                    currentCrop: CropTransform(scale: base.scale, offsetX: current.offsetX, offsetY: current.offsetY),
                    display: adjustment.display,
                    pixelAspect: pixelAspect,
                    panTranslation: .zero,
                    pinchFactor: val
                )
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    session.editCrop(for: id) {
                        $0.scale = updated.scale
                        $0.offsetX = updated.offsetX
                        $0.offsetY = updated.offsetY
                    }
                }
            }
            .onEnded { _ in
                pinchStartCrop = nil
            }
    }

    private func borderDragGesture(scene: FrameScene) -> some Gesture {
        DragGesture()
            .onChanged { val in
                guard !isCropping, !isStageZoomed else { return }
                guard !session.displayedDocument.layers.isPolaroidCanvas else { return }
                guard case .adjust(let target, let opt) = currentLevel,
                      opt == .borderWidth || opt == .borderPerSideOrEqual else { return }
                guard let ringID = currentBorderRingID(target: target) else { return }
                session.edit { snapshot in
                    invertDisplayDrag(
                        currentScene: scene,
                        ringID: ringID,
                        in: &snapshot.document,
                        translation: CGPoint(x: val.translation.width, y: val.translation.height)
                    )
                }
            }
    }

    private func infoDragGesture(scene: FrameScene) -> some Gesture {
        DragGesture()
            .onChanged { val in
                guard !isCropping, !isStageZoomed else { return }
                guard case .adjust(let target, .infoSpacing) = currentLevel else { return }
                guard let slot = currentInfoSlot(target: target) else { return }
                session.edit { snapshot in
                    invertInfoSpacingDrag(
                        slot: slot,
                        currentScene: scene,
                        in: &snapshot.document,
                        translation: CGPoint(x: val.translation.width, y: val.translation.height)
                    )
                }
            }
    }

    private func currentBorderRingID(target: ToolTarget) -> BorderRing.ID? {
        if case .existing(.border(let id)) = target { return id }
        return session.displayedDocument.layers.borders.last?.id
    }

    private func currentInfoSlot(target: ToolTarget) -> InfoSlot? {
        target.resolvedInfoSlot(in: session.displayedDocument.layers.infos.keys)
    }
}
