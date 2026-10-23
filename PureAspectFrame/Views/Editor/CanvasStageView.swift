import SwiftUI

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
    @State private var stageZoomScale: CGFloat = 1.0
    @State private var stageZoomOffset: CGSize = .zero
    @State private var stageBaseScale: CGFloat = 1.0
    @State private var stageBaseOffset: CGSize = .zero
    /// 底部編輯欄與鍵盤佔掉的高度。畫布座標維持不變，只依這個高度重算中心與比例。
    var reservedBottom: CGFloat
    /// 鍵盤動畫進行中不改繪製基準，避免寬高跟著動畫重排。
    var referenceLocked: Bool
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

    private var isCropping: Bool {
        if case .adjust(_, .photoCrop) = currentLevel {
            return true
        }
        return false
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
        referenceLocked: Bool = false
    ) {
        self.session = session
        self.currentLevel = currentLevel
        self._isBottomPanelCollapsed = isBottomPanelCollapsed
        self.reservedBottom = reservedBottom
        self.referenceLocked = referenceLocked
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
                let paintW = canvasW * paintFit
                let paintH = canvasH * paintFit
                let centeredScale = placement.scale
                let visualFit = paintFit * centeredScale

                ZStack {
                    // 背景點擊與手勢區域：支援雙指縮放整體畫框檢視、單擊收合底部、雙擊重設畫布縮放
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(stageZoomGesture)
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                stageZoomScale = 1.0
                                stageZoomOffset = .zero
                                stageBaseScale = 1.0
                                stageBaseOffset = .zero
                            }
                        }
                        .onTapGesture(count: 1) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                isBottomPanelCollapsed.toggle()
                            }
                        }

                    // 以完整尺寸繪製，再用中心縮放進出，避免寬高動畫從左上角展開。
                    ZStack(alignment: .center) {
                        if isCropping, let photo {
                            let imgW = scene.imageRect.width * paintFit
                            let imgH = scene.imageRect.height * paintFit
                            let imgX = scene.imageRect.origin.x * paintFit
                            let imgY = scene.imageRect.origin.y * paintFit

                            Image(decorative: photo, scale: 1.0)
                                .resizable()
                                .frame(width: imgW, height: imgH)
                                .opacity(0.35)
                                .position(x: imgX + imgW / 2.0, y: imgY + imgH / 2.0)
                                .allowsHitTesting(false)
                        }

                        Canvas { ctx, size in
                            ctx.withCGContext { cgContext in
                                FramePainter.paint(
                                    scene: scene,
                                    photo: photo,
                                    into: cgContext,
                                    scale: paintFit,
                                    drawGuides: true,
                                    dimmedOverflow: false
                                )
                            }
                        }
                        .frame(width: paintW, height: paintH)
                        .clipShape(Rectangle())
                        .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 4)

                        if isCropping {
                            let cropW = CGFloat(scene.display.width) * paintFit
                            let cropH = CGFloat(scene.display.height) * paintFit
                            let cropX = CGFloat(scene.display.x) * paintFit
                            let cropY = CGFloat(scene.display.y) * paintFit

                            RoundedRectangle(cornerRadius: 0)
                                .strokeBorder(
                                    Color.white.opacity(0.85),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                                )
                                .frame(width: cropW, height: cropH)
                                .position(x: cropX + cropW / 2.0, y: cropY + cropH / 2.0)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: paintW, height: paintH)
                    .compositingGroup()
                    .scaleEffect(centeredScale, anchor: .center)
                    .offset(
                        x: placement.center.x - geo.size.width / 2,
                        y: placement.center.y - geo.size.height / 2
                    )
                    .onTapGesture(count: 2) {
                        if isCropping, let id = session.selectedPhotoID {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                session.editCrop(for: id) { $0 = .identity }
                            }
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                stageZoomScale = 1.0
                                stageZoomOffset = .zero
                                stageBaseScale = 1.0
                                stageBaseOffset = .zero
                            }
                        }
                    }
                    .simultaneousGesture(cropDragGesture(scene: scene, scaleFactor: visualFit))
                    .simultaneousGesture(cropPinchGesture(scene: scene))
                    .simultaneousGesture(borderDragGesture(scene: scene))
                    .simultaneousGesture(infoDragGesture(scene: scene))
                    .scaleEffect(stageZoomScale, anchor: .center)
                    .offset(stageZoomOffset)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .onAppear {
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                }
                .onChange(of: reservedBottom) { _, _ in
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
                }
                .onChange(of: geo.size) { _, _ in
                    captureReferenceIfNeeded(slotSize: geo.size, canvasSize: canvasSize)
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

    // MARK: - 整體畫框縮放手勢 (自畫框外縮小檢視整體)
    private var stageZoomGesture: some Gesture {
        SimultaneousGesture(
            MagnificationGesture()
                .onChanged { val in
                    let newScale = stageBaseScale * val
                    stageZoomScale = max(0.4, min(3.0, newScale))
                }
                .onEnded { _ in
                    stageBaseScale = stageZoomScale
                },
            DragGesture()
                .onChanged { val in
                    guard stageZoomScale > 1.05 || stageZoomScale < 0.95 else { return }
                    stageZoomOffset = CGSize(
                        width: stageBaseOffset.width + val.translation.width,
                        height: stageBaseOffset.height + val.translation.height
                    )
                }
                .onEnded { _ in
                    stageBaseOffset = stageZoomOffset
                }
        )
    }

    // MARK: - 手勢配置 (E21: 手勢只在對應的調整層 D 生效)
    private func cropDragGesture(scene: FrameScene, scaleFactor: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { val in
                guard case .adjust(_, .photoCrop) = currentLevel else { return }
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
                let photoSize = currentPhotoCGImage.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: scene.display.width, height: scene.display.height)
                let pixelAspect = photoSize.height > 0 ? Double(photoSize.width) / Double(photoSize.height) : 1.0
                let updated = invertCropTransform(
                    currentCrop: CropTransform(scale: current.scale, offsetX: base.offsetX, offsetY: base.offsetY),
                    display: scene.display,
                    pixelAspect: pixelAspect,
                    panTranslation: panInPixels,
                    pinchFactor: 1.0
                )
                session.editCrop(for: id) {
                    $0.offsetX = updated.offsetX
                    $0.offsetY = updated.offsetY
                }
            }
            .onEnded { _ in
                dragStartCrop = nil
            }
    }

    private func cropPinchGesture(scene: FrameScene) -> some Gesture {
        MagnificationGesture()
            .onChanged { val in
                guard case .adjust(_, .photoCrop) = currentLevel else { return }
                guard let id = session.selectedPhotoID else { return }
                if pinchStartCrop == nil {
                    pinchStartCrop = session.crop(for: id)
                }
                guard let base = pinchStartCrop else { return }
                let current = session.crop(for: id)
                
                let photoSize = currentPhotoCGImage.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: scene.display.width, height: scene.display.height)
                let pixelAspect = photoSize.height > 0 ? Double(photoSize.width) / Double(photoSize.height) : 1.0
                let updated = invertCropTransform(
                    currentCrop: CropTransform(scale: base.scale, offsetX: current.offsetX, offsetY: current.offsetY),
                    display: scene.display,
                    pixelAspect: pixelAspect,
                    panTranslation: .zero,
                    pinchFactor: val
                )
                session.editCrop(for: id) {
                    $0.scale = updated.scale
                    $0.offsetX = updated.offsetX
                    $0.offsetY = updated.offsetY
                }
            }
            .onEnded { _ in
                pinchStartCrop = nil
            }
    }

    private func borderDragGesture(scene: FrameScene) -> some Gesture {
        DragGesture()
            .onChanged { val in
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
