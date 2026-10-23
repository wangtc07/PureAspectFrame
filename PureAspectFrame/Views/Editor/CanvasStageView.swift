import SwiftUI

/// 上方主畫布舞台視圖 (Aspect-Fit 完整全覽、單一排版引擎 FrameScene + FramePainter 驅動、嚴格隔離手勢 E21)
public struct CanvasStageView: View {
    @Bindable var session: EditSession
    var currentLevel: EditorBottomLevel
    @Binding var isBottomPanelCollapsed: Bool

    // 手勢追蹤
    @State private var dragOffset: CGSize = .zero
    @State private var pinchScale: CGFloat = 1.0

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
        isBottomPanelCollapsed: Binding<Bool>
    ) {
        self.session = session
        self.currentLevel = currentLevel
        self._isBottomPanelCollapsed = isBottomPanelCollapsed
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
                let scaleFactor = min(
                    (geo.size.width - 24) / canvasW,
                    (geo.size.height - 24) / canvasH
                )
                let displayW = canvasW * scaleFactor
                let displayH = canvasH * scaleFactor

                ZStack {
                    // 背景點擊區域：點擊空白處收合 / 展開底部導覽面板
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                isBottomPanelCollapsed.toggle()
                            }
                        }

                    // 畫布內容
                    Canvas { ctx, size in
                        ctx.withCGContext { cgContext in
                            FramePainter.paint(
                                scene: scene,
                                photo: photo,
                                into: cgContext,
                                scale: scaleFactor,
                                drawGuides: true
                            )
                        }
                    }
                    .frame(width: displayW, height: displayH)
                    .clipShape(Rectangle())
                    .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 4)
                    // 手勢只在調整層 D 生效 (E21)
                    .simultaneousGesture(cropDragGesture(scene: scene))
                    .simultaneousGesture(cropPinchGesture(scene: scene))
                    .simultaneousGesture(borderDragGesture(scene: scene))
                    .simultaneousGesture(infoDragGesture(scene: scene))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
    }

    private var currentPhotoCGImage: CGImage? {
        let entry = session.entries.first(where: { $0.id == session.selectedPhotoID }) ?? session.entries.first
        return entry?.cgImage
    }

    // MARK: - 手勢配置 (E21: 手勢只在對應的調整層 D 生效)
    private func cropDragGesture(scene: FrameScene) -> some Gesture {
        DragGesture()
            .onChanged { val in
                guard case .adjust(_, .photoCrop) = currentLevel else { return }
                guard let id = session.selectedPhotoID else { return }
                let current = session.crop(for: id)
                let updated = invertCropTransform(
                    currentCrop: current,
                    display: scene.display,
                    pixelAspect: Double(scene.display.width) / max(1, Double(scene.display.height)),
                    panTranslation: CGPoint(x: val.translation.width, y: val.translation.height)
                )
                session.editCrop(for: id) { $0 = updated }
            }
    }

    private func cropPinchGesture(scene: FrameScene) -> some Gesture {
        MagnificationGesture()
            .onChanged { val in
                guard case .adjust(_, .photoCrop) = currentLevel else { return }
                guard let id = session.selectedPhotoID else { return }
                let current = session.crop(for: id)
                let updated = invertCropTransform(
                    currentCrop: current,
                    display: scene.display,
                    pixelAspect: Double(scene.display.width) / max(1, Double(scene.display.height)),
                    pinchFactor: val
                )
                session.editCrop(for: id) { $0 = updated }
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
        if case .existing(.info(let slot)) = target { return slot }
        return session.displayedDocument.layers.infos.keys.first
    }
}
