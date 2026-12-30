import SwiftUI
import SwiftData
import PhotosUI

#if os(macOS)
private enum MacToolStripTool: Equatable {
    case photo
    case border
    case info
    case split
    case output
    case templates
}

/// macOS 桌面端專屬右側編輯工作台（Lightroom / Capture One 樣式）
/// 嚴格遵循 `UIUX_SPEC.md` 第 6 節與 `.agents/AGENTS.md` 材質層級鐵律：
/// - 最右側細長工具軌（48pt）：實心不透明自適應背景（`Color(nsColor: .controlBackgroundColor)`），無右上藍點，未選取按鈕與背景同色（`Color.clear`），點選邊框/資訊可新增多個圖層。
/// - 右側可展開檢視器面板（320pt）：第二級一般霧面材質（Standard Matte Surface），內部滑桿、數值框與分段按鈕全部採用純色霧面，嚴禁玻璃疊玻璃或雙層按鈕邊框。
public struct MacEditorInspectorView: View {
    @Bindable var session: EditSession
    @Binding var isCollapsed: Bool
    @Binding var currentLevel: EditorBottomLevel

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ManualLens.createdAt, order: .reverse) private var manualLenses: [ManualLens]
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var savedTemplates: [FrameTemplate]

    @State private var expandedSections: Set<String> = ["photo"]
    @State private var selectedStripTool: MacToolStripTool? = nil
    @State private var borderEdgeLinks: [BorderRing.ID: BorderEdgeLinks] = [:]
    @State private var activeColorPickerBorderID: BorderRing.ID?
    @State private var showingBackgroundColorPicker: Bool = false
    @State private var signaturePickerItem: PhotosPickerItem?
    @State private var newTemplateName: String = ""
    @State private var editingTemplateID: UUID?
    @State private var editingTemplateName: String = ""

    public var panelWidth: CGFloat

    /// 新增資訊列時的優先插槽順序（最多可同時加入 8 個位置）
    private static let preferredInfoSlots: [InfoSlot] = [
        .frameBottom, .frameTop, .frameLeft, .frameRight,
        .photoBottom, .photoTop, .photoLeft, .photoRight
    ]

    public init(
        session: EditSession,
        isCollapsed: Binding<Bool>,
        currentLevel: Binding<EditorBottomLevel>,
        panelWidth: CGFloat = 320
    ) {
        self.session = session
        self._isCollapsed = isCollapsed
        self._currentLevel = currentLevel
        self.panelWidth = panelWidth
    }

    public var body: some View {
        HStack(spacing: 0) {
            if !isCollapsed {
                inspectorAccordionPanel
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            farRightToolStrip
                .zIndex(1)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipped()
        .onAppear {
            syncInitialExpandedSections()
        }
        .onChange(of: isCollapsed) { _, collapsed in
            if collapsed {
                selectedStripTool = nil
            }
        }
        .onChange(of: session.displayedDocument.layers) { _, layers in
            if layers.borders.isEmpty && selectedStripTool == .border {
                selectedStripTool = nil
            }
            if layers.infos.isEmpty && selectedStripTool == .info {
                selectedStripTool = nil
            }
            if layers.split == nil && selectedStripTool == .split {
                selectedStripTool = nil
            }
        }
        .onChange(of: signaturePickerItem) { _, item in
            guard let item else { return }
            Task { await importSignatureImage(item) }
        }
    }

    // MARK: - 1. 最右側細長工具軌（48pt・實心不透明底色・無縫隙・無右上藍點）
    private var farRightToolStrip: some View {
        VStack(spacing: 8) {
            toolStripButton(
                icon: "crop",
                tooltip: "照片與比例",
                isSelected: !isCollapsed && selectedStripTool == .photo
            ) {
                selectedStripTool = .photo
                ensurePanelOpen(expanding: "photo")
                currentLevel = .basic
            }

            Divider()
                .frame(width: 22)
                .overlay(Color.primary.opacity(0.12))
                .padding(.vertical, 2)

            toolStripButton(
                icon: "square.inset.filled",
                tooltip: "新增邊框層（可疊加多層）",
                isSelected: !isCollapsed && selectedStripTool == .border
            ) {
                selectedStripTool = .border
                addBorderLayer()
            }

            toolStripButton(
                icon: "info.circle",
                tooltip: "新增資訊列（可加入多個位置）",
                isSelected: !isCollapsed && selectedStripTool == .info
            ) {
                selectedStripTool = .info
                addInfoLayer()
            }

            toolStripButton(
                icon: "rectangle.split.2x1",
                tooltip: "橫向左右切割",
                isSelected: !isCollapsed && selectedStripTool == .split
            ) {
                selectedStripTool = .split
                addOrFocusSplitLayer()
            }

            toolStripButton(
                icon: "sparkles",
                tooltip: "輸出尺寸與膠片顆粒",
                isSelected: !isCollapsed && selectedStripTool == .output
            ) {
                selectedStripTool = .output
                addOrFocusOutputSection()
            }

            toolStripButton(
                icon: "square.grid.2x2",
                tooltip: "畫布模板（新增／套用／修改名稱）",
                isSelected: !isCollapsed && selectedStripTool == .templates
            ) {
                selectedStripTool = .templates
                ensurePanelOpen(expanding: "templates")
            }

            Spacer()

            toolStripButton(
                icon: "sidebar.right",
                tooltip: isCollapsed ? "展開工具面板" : "收合工具面板",
                isSelected: false
            ) {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                    isCollapsed.toggle()
                }
            }
        }
        .padding(.vertical, 12)
        .frame(width: MacToolStripStyle.stripWidth)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 1)
        }
    }

    private func toolStripButton(
        icon: String,
        tooltip: String,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        MacToolStripHoverButton(icon: icon, tooltip: tooltip, isSelected: isSelected, action: action)
    }

    // MARK: - 2. 右側主編輯面板（320pt・第二級一般霧面 Matte Surface）
    private var inspectorAccordionPanel: some View {
        VStack(spacing: 0) {
            // 頂部標題列
            HStack(spacing: 8) {
                Text("編輯工具")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                headerIconButton(icon: "chevron.right.2", help: "收合面板") {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                        isCollapsed = true
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.primary.opacity(0.09))
                    .frame(height: 1)
            }

            // 可展開折疊手風琴列表
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    // (1) 照片與比例（常駐）
                    photoAccordionSection

                    // (2) 多層邊框列表（可新增多個）
                    let borders = session.displayedDocument.layers.borders
                    ForEach(Array(borders.enumerated()), id: \.element.id) { index, ring in
                        borderAccordionSection(ring: ring, index: index, totalCount: borders.count)
                    }

                    // (3) 多個資訊列列表（依 preferredInfoSlots 排序，可新增多個）
                    let activeSlots = Self.preferredInfoSlots.filter {
                        session.displayedDocument.layers.infos[$0] != nil
                    }
                    ForEach(Array(activeSlots.enumerated()), id: \.element) { index, slot in
                        if let bar = session.displayedDocument.layers.infos[slot] {
                            infoAccordionSection(slot: slot, bar: bar, index: index)
                        }
                    }

                    // (4) 橫向左右切割（加入後顯示）
                    if let split = session.displayedDocument.layers.split {
                        splitAccordionSection(split: split)
                    }

                    // (5) 輸出尺寸與膠片顆粒
                    outputAccordionSection

                    // (6) 畫布模板（新增自訂名稱、套用、修改名稱、刪除）
                    templatesAccordionSection
                }
                .padding(.bottom, 24)
            }
        }
        .frame(width: panelWidth)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 1)
        }
    }

    // MARK: - Section 1: 照片與比例
    private var photoAccordionSection: some View {
        let key = "photo"
        let photo = session.displayedDocument.layers.photo
        let locked = session.displayedDocument.layers.isPolaroidCanvas
        let summary = photo.imageRatio.displayName(rotated: photo.ratioRotated)

        return accordionContainer(
            key: key,
            title: "照片與比例",
            subtitle: summary,
            onReset: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.photo = PhotoLayer()
                    snapshot.document.compositionQuarterTurns = 0
                }
                if let photoID = session.selectedPhotoID {
                    session.editCrop(for: photoID) { $0 = .identity }
                    session.commit()
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                // 圖片比例膠囊列
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(locked ? "圖片比例（拍立得已鎖定）" : "圖片比例")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            guard !locked, photo.imageRatio.canRotate else { return }
                            performImmediateEdit { snapshot in
                                snapshot.document.layers.photo.ratioRotated.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "rotate.right")
                                Text("直橫對調")
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.chromePressable)
                        .disabled(locked || !photo.imageRatio.canRotate)
                        .opacity(locked || !photo.imageRatio.canRotate ? 0.4 : 1)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(ImageRatio.allCases, id: \.self) { ratio in
                            let selected = (ratio == photo.imageRatio)
                            matteOptionPill(
                                title: ratio.displayName(rotated: selected && photo.ratioRotated),
                                isSelected: selected,
                                disabled: locked
                            ) {
                                performImmediateEdit { snapshot in
                                    snapshot.document.layers.photo.imageRatio = ratio
                                    if !ratio.canRotate {
                                        snapshot.document.layers.photo.ratioRotated = false
                                    }
                                }
                            }
                        }
                    }
                }

                // 旋轉與裁切控制
                HStack(spacing: 6) {
                    matteActionButton(title: "旋轉構圖 90°", icon: "rotate.right") {
                        if session.activeDraft == nil {
                            session.enter(.photo)
                        }
                        session.rotateComposition90Clockwise()
                        session.commit()
                    }

                    matteActionButton(title: "旋轉相片 90°", icon: "photo.badge.arrow.down") {
                        session.rotateSelectedPhoto()
                        session.commit()
                    }

                    matteActionButton(title: "重設裁切", icon: "arrow.counterclockwise") {
                        if let photoID = session.selectedPhotoID {
                            session.editCrop(for: photoID) { $0 = .identity }
                            session.commit()
                        }
                    }
                }

                // 照片圓角滑桿
                matteSliderRow(
                    label: "照片圓角",
                    value: photo.cornerRadius.value,
                    range: 0...20,
                    step: 0.5,
                    valueText: "\(BorderWidthStep.label(photo.cornerRadius.value))%"
                ) { newVal in
                    performContinuousEdit { snapshot in
                        snapshot.document.layers.photo.cornerRadius = Percent(newVal)
                    }
                } onEnded: {
                    session.commit()
                }
            }
        }
    }

    // MARK: - Section 2: 邊框層（支援多層疊加、排序、重設、刪除）
    private func borderAccordionSection(ring: BorderRing, index: Int, totalCount: Int) -> some View {
        let key = "border-\(ring.id)"
        let summary = borderSummaryText(ring)
        let isRatio = ring.sizing.isRatio
        let polaroidLocked = session.displayedDocument.layers.isPolaroidCanvas
        let perSide = ring.sizing.convertedToPerSide()
        let hsb = ColorSpaceService.rgbToHsb(r: ring.color.red, g: ring.color.green, b: ring.color.blue)

        return accordionContainer(
            key: key,
            title: "邊框層 #\(index + 1)",
            subtitle: summary,
            canMoveUp: index > 0,
            canMoveDown: index < totalCount - 1,
            onMoveUp: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.moveBorder(ring.id, to: index - 1)
                }
            },
            onMoveDown: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.moveBorder(ring.id, to: index + 1)
                }
            },
            onReset: {
                performImmediateEdit { snapshot in
                    try? snapshot.document.layers.setSizing(.equal(Percent(5)), on: ring.id)
                    snapshot.document.layers.setAppearance(color: .white, opacity: 1.0, on: ring.id)
                }
            },
            onRemove: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.removeBorder(ring.id)
                }
                expandedSections.remove(key)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                // 1. 邊寬方式切換：邊框比例 vs 直接設定邊寬
                HStack(spacing: 6) {
                    matteOptionPill(title: "邊框比例", isSelected: isRatio) {
                        performImmediateEdit { snapshot in
                            let minVal = ring.sizing.convertedToPerSide()
                            let role: RatioRole = (snapshot.document.layers.driverID == nil || snapshot.document.layers.driverID == ring.id) ? .drives : .detached
                            let wasEqual = if case .equal = ring.sizing { true } else { false }
                            let sizing = RatioSizing(
                                aspect: .r1x1,
                                minimum: wasEqual ? minVal.equalizedToNearest() : minVal,
                                role: role,
                                equalBorders: wasEqual
                            )
                            try? snapshot.document.layers.setSizing(.ratio(sizing), on: ring.id)
                        }
                    }
                    matteOptionPill(title: "直接設定邊寬", isSelected: !isRatio) {
                        performImmediateEdit { snapshot in
                            let minVal = ring.sizing.convertedToPerSide()
                            try? snapshot.document.layers.setSizing(.equal(minVal.top), on: ring.id)
                        }
                    }
                }

                // 2. 當選「邊框比例」時顯示畫布比例選項
                if case .ratio(let ratioSizing) = ring.sizing {
                    let isFollowing = (ratioSizing.role != .drives && ratioSizing.role != .detached)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(isFollowing ? "畫布比例（跟隨驅動層）" : "畫布比例")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                guard !isFollowing, ratioSizing.aspect.canRotate else { return }
                                performImmediateEdit { snapshot in
                                    try? snapshot.document.layers.toggleCanvasOrientation(on: ring.id)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "rotate.right")
                                    Text("直橫")
                                }
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.chromePressable)
                            .disabled(isFollowing || !ratioSizing.aspect.canRotate)
                            .opacity(isFollowing || !ratioSizing.aspect.canRotate ? 0.4 : 1)
                        }

                        let aspects: [CanvasAspect] = [
                            .r1x1, .r4x5, .r3x2, .r9x16,
                            .r3x4, .polaroidMini, .polaroidSquare, .polaroidWide
                        ]
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                            ForEach(aspects, id: \.self) { aspect in
                                let selected = (aspect == ratioSizing.aspect)
                                matteOptionPill(
                                    title: aspect.displayName(rotated: selected && ratioSizing.rotated),
                                    isSelected: selected,
                                    disabled: isFollowing
                                ) {
                                    performImmediateEdit { snapshot in
                                        try? snapshot.document.layers.setRatioAspect(aspect, on: ring.id)
                                    }
                                }
                            }
                        }
                    }
                    equalOrPerSideControls(ring: ring, perSide: perSide, polaroidLocked: polaroidLocked)
                } else {
                    equalOrPerSideControls(ring: ring, perSide: perSide, polaroidLocked: polaroidLocked)
                }

                // 4. 寬度滑桿（Lightroom 風格左標籤 + 中滑桿 + 右霧面數值框）
                if polaroidLocked && ring.sizing.isDriving {
                    Text("拍立得圖窗尺寸已固定")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if ring.sizing.usesEqualWidthSlider {
                    let equalEdge = ring.sizing.ratioSizing?.equalBorders == true
                        ? perSide.equalizedToNearest().top
                        : perSide.top
                    matteSliderRow(
                        label: "四邊寬度",
                        value: equalEdge.value,
                        range: BorderWidthStep.range,
                        step: BorderWidthStep.step,
                        valueText: "\(BorderWidthStep.label(equalEdge.value))%"
                    ) { newVal in
                        applyBorderWidth(BorderWidthStep.snapped(newVal), id: ring.id)
                    } onEnded: {
                        session.commit()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(PaddingEdge.allCases) { edge in
                            let val = perSide[edge].value
                            matteSliderRow(
                                label: "\(edge.rawValue)邊距",
                                value: val,
                                range: BorderWidthStep.range,
                                step: BorderWidthStep.step,
                                valueText: "\(BorderWidthStep.label(val))%"
                            ) { newVal in
                                var links = borderEdgeLinks[ring.id] ?? BorderEdgeLinks()
                                let targets = links.beginDrag(on: edge)
                                borderEdgeLinks[ring.id] = links
                                applyBorderWidth(BorderWidthStep.snapped(newVal), id: ring.id, edges: targets)
                            } onEnded: {
                                session.commit()
                            }
                        }
                    }
                }

                // 5. 邊框顏色與不透明度
                HStack(spacing: 10) {
                    Text("邊框顏色")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    colorSwatchButton(color: .white, current: ring.color) {
                        performImmediateEdit { $0.document.layers.setColor(.white, on: ring.id) }
                    }
                    colorSwatchButton(color: .black, current: ring.color) {
                        performImmediateEdit { $0.document.layers.setColor(.black, on: ring.id) }
                    }
                    colorSwatchButton(color: RGBColor(red: 0.95, green: 0.92, blue: 0.88), current: ring.color) {
                        performImmediateEdit { $0.document.layers.setColor(RGBColor(red: 0.95, green: 0.92, blue: 0.88), on: ring.id) }
                    }
                    Button {
                        activeColorPickerBorderID = ring.id
                    } label: {
                        Image(systemName: "eyedropper.halffull")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(
                                Color(red: ring.color.red, green: ring.color.green, blue: ring.color.blue),
                                in: Circle()
                            )
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.chromePressable)
                    .popover(
                        isPresented: Binding(
                            get: { activeColorPickerBorderID == ring.id },
                            set: { if !$0 { activeColorPickerBorderID = nil } }
                        )
                    ) {
                        HSBColorPickerView(
                            hue: Binding(
                                get: { hsb.h },
                                set: { newH in
                                    let cur = ColorSpaceService.rgbToHsb(
                                        r: session.displayedDocument.layers.border(ring.id)?.color.red ?? 1,
                                        g: session.displayedDocument.layers.border(ring.id)?.color.green ?? 1,
                                        b: session.displayedDocument.layers.border(ring.id)?.color.blue ?? 1
                                    )
                                    let rgb = ColorSpaceService.hsbToRgb(h: newH, s: cur.s, b: cur.b)
                                    performImmediateEdit {
                                        $0.document.layers.setColor(RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b), on: ring.id)
                                    }
                                }
                            ),
                            saturation: Binding(
                                get: { hsb.s },
                                set: { newS in
                                    let cur = ColorSpaceService.rgbToHsb(
                                        r: session.displayedDocument.layers.border(ring.id)?.color.red ?? 1,
                                        g: session.displayedDocument.layers.border(ring.id)?.color.green ?? 1,
                                        b: session.displayedDocument.layers.border(ring.id)?.color.blue ?? 1
                                    )
                                    let rgb = ColorSpaceService.hsbToRgb(h: cur.h, s: newS, b: cur.b)
                                    performImmediateEdit {
                                        $0.document.layers.setColor(RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b), on: ring.id)
                                    }
                                }
                            ),
                            brightness: Binding(
                                get: { hsb.b },
                                set: { newB in
                                    let cur = ColorSpaceService.rgbToHsb(
                                        r: session.displayedDocument.layers.border(ring.id)?.color.red ?? 1,
                                        g: session.displayedDocument.layers.border(ring.id)?.color.green ?? 1,
                                        b: session.displayedDocument.layers.border(ring.id)?.color.blue ?? 1
                                    )
                                    let rgb = ColorSpaceService.hsbToRgb(h: cur.h, s: cur.s, b: newB)
                                    performImmediateEdit {
                                        $0.document.layers.setColor(RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b), on: ring.id)
                                    }
                                }
                            )
                        )
                        .frame(width: 360, height: 430)
                    }
                }

                matteSliderRow(
                    label: "不透明度",
                    value: ring.opacity * 100,
                    range: 5...100,
                    step: 1,
                    valueText: "\(Int((ring.opacity * 100).rounded()))%"
                ) { newVal in
                    performContinuousEdit { snapshot in
                        snapshot.document.layers.setOpacity(newVal / 100.0, on: ring.id)
                    }
                } onEnded: {
                    session.commit()
                }

                // 6. 底色與毛玻璃半徑（於第一層邊框顯示）
                if index == 0 {
                    Divider()
                        .overlay(Color.primary.opacity(0.08))
                    backgroundControlsView
                }
            }
        }
    }

    private var backgroundControlsView: some View {
        let bg = session.displayedDocument.background
        let hsb = ColorSpaceService.rgbToHsb(r: bg.color.red, g: bg.color.green, b: bg.color.blue)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("畫布底色")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                colorSwatchButton(color: .white, current: bg.color) {
                    performImmediateEdit { $0.document.background.color = .white }
                }
                colorSwatchButton(color: .black, current: bg.color) {
                    performImmediateEdit { $0.document.background.color = .black }
                }
                Button {
                    showingBackgroundColorPicker = true
                } label: {
                    Image(systemName: "eyedropper.halffull")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(
                            Color(red: bg.color.red, green: bg.color.green, blue: bg.color.blue),
                            in: Circle()
                        )
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.chromePressable)
                .popover(isPresented: $showingBackgroundColorPicker) {
                    HSBColorPickerView(
                        hue: Binding(
                            get: { hsb.h },
                            set: { newH in
                                let cur = ColorSpaceService.rgbToHsb(
                                    r: session.displayedDocument.background.color.red,
                                    g: session.displayedDocument.background.color.green,
                                    b: session.displayedDocument.background.color.blue
                                )
                                let rgb = ColorSpaceService.hsbToRgb(h: newH, s: cur.s, b: cur.b)
                                performImmediateEdit {
                                    $0.document.background.color = RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b)
                                }
                            }
                        ),
                        saturation: Binding(
                            get: { hsb.s },
                            set: { newS in
                                let cur = ColorSpaceService.rgbToHsb(
                                    r: session.displayedDocument.background.color.red,
                                    g: session.displayedDocument.background.color.green,
                                    b: session.displayedDocument.background.color.blue
                                )
                                let rgb = ColorSpaceService.hsbToRgb(h: cur.h, s: newS, b: cur.b)
                                performImmediateEdit {
                                    $0.document.background.color = RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b)
                                }
                            }
                        ),
                        brightness: Binding(
                            get: { hsb.b },
                            set: { newB in
                                let cur = ColorSpaceService.rgbToHsb(
                                    r: session.displayedDocument.background.color.red,
                                    g: session.displayedDocument.background.color.green,
                                    b: session.displayedDocument.background.color.blue
                                )
                                let rgb = ColorSpaceService.hsbToRgb(h: cur.h, s: cur.s, b: newB)
                                performImmediateEdit {
                                    $0.document.background.color = RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b)
                                }
                            }
                        )
                    )
                    .frame(width: 360, height: 430)
                }
            }

            matteSliderRow(
                label: "毛玻璃半徑",
                value: bg.frostRadius?.value ?? 0,
                range: 0...30,
                step: 1,
                valueText: "\(Int(bg.frostRadius?.value ?? 0))%"
            ) { newVal in
                performContinuousEdit { snapshot in
                    snapshot.document.background.frostRadius = newVal > 0 ? Percent(newVal) : nil
                }
            } onEnded: {
                session.commit()
            }
        }
    }

    // MARK: - Section 3: 資訊列（支援多個資訊列位置同時存在）
    private func infoAccordionSection(slot: InfoSlot, bar: InfoBar, index: Int) -> some View {
        let key = "info-\(slot.rawValue)"
        let anchor = slot.placementAnchor
        let edge = slot.placementEdge
        let isVertical = (edge == .left || edge == .right)

        return accordionContainer(
            key: key,
            title: "資訊列 #\(index + 1)",
            subtitle: slotDisplayName(slot),
            onReset: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.setInfo(
                        InfoBar(
                            spacing: Percent(0),
                            regions: InfoBar.makeRegions(from: [.camera, .spacer, .lens, .spacer, .parameters])
                        ),
                        at: slot
                    )
                }
            },
            onRemove: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.removeInfo(slot)
                }
                expandedSections.remove(key)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                // 位置範圍：照片內 vs 邊框
                VStack(alignment: .leading, spacing: 6) {
                    Text("顯示位置")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        matteOptionPill(title: "邊框區", isSelected: anchor == .frame) {
                            moveInfoSlot(from: slot, to: InfoSlot.placed(.frame, edge))
                        }
                        matteOptionPill(title: "照片內", isSelected: anchor == .photo) {
                            moveInfoSlot(from: slot, to: InfoSlot.placed(.photo, edge))
                        }
                    }

                    HStack(spacing: 6) {
                        ForEach([
                            (InfoPlacementEdge.bottom, "下"),
                            (InfoPlacementEdge.top, "上"),
                            (InfoPlacementEdge.left, "左"),
                            (InfoPlacementEdge.right, "右")
                        ], id: \.0) { item in
                            matteOptionPill(title: item.1, isSelected: edge == item.0) {
                                moveInfoSlot(from: slot, to: InfoSlot.placed(anchor, item.0))
                            }
                        }
                    }
                }

                // 與邊界間距
                matteSliderRow(
                    label: "邊界間距",
                    value: bar.spacing.value,
                    range: 0...20,
                    step: 1,
                    valueText: "\(Int(bar.spacing.value))%"
                ) { newVal in
                    performContinuousEdit { snapshot in
                        var updated = bar
                        updated.spacing = Percent(newVal)
                        snapshot.document.layers.setInfo(updated, at: slot)
                    }
                } onEnded: {
                    session.commit()
                }

                // 內容元素積木板
                VStack(alignment: .leading, spacing: 6) {
                    Text("顯示內容（點選下方積木加入，點選上方 ✕ 移除）")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    InfoBrickBoardView(session: session, slot: slot)
                        .onChange(of: session.displayedDocument.layers.infos[slot]) { _, _ in
                            session.commit()
                        }
                }

                // 各段對齊
                let filled = bar.regions.enumerated().filter { !$0.element.bricks.isEmpty }
                if !filled.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(isVertical ? "區段對齊（上 / 中 / 下）" : "區段對齊（前 / 中 / 後）")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(filled, id: \.offset) { idx, region in
                            HStack(spacing: 6) {
                                Text("第 \(idx + 1) 段")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .leading)
                                matteOptionPill(
                                    title: isVertical ? "上" : "前",
                                    isSelected: region.alignment == .leading
                                ) {
                                    setRegionAlignment(.leading, slot: slot, regionIndex: idx)
                                }
                                matteOptionPill(
                                    title: "中",
                                    isSelected: region.alignment == .center
                                ) {
                                    setRegionAlignment(.center, slot: slot, regionIndex: idx)
                                }
                                matteOptionPill(
                                    title: isVertical ? "下" : "後",
                                    isSelected: region.alignment == .trailing
                                ) {
                                    setRegionAlignment(.trailing, slot: slot, regionIndex: idx)
                                }
                            }
                        }
                    }
                }

                Divider()
                    .overlay(Color.primary.opacity(0.08))

                // 手動老鏡覆寫与個性簽名
                lensAndSignatureControls
            }
        }
    }

    private var lensAndSignatureControls: some View {
        let override = session.displayedDocument.lensOverride
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("手動老鏡覆寫")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if !manualLenses.isEmpty {
                    Menu {
                        ForEach(manualLenses) { lens in
                            Button(lens.displayTitle) {
                                performImmediateEdit { snapshot in
                                    snapshot.document.lensOverride = LensOverride(
                                        lensName: lens.name,
                                        focalLengthMillimeters: lens.focalLength
                                    )
                                }
                            }
                        }
                        if override != nil {
                            Divider()
                            Button("清除覆寫") {
                                performImmediateEdit { $0.document.lensOverride = nil }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "camera.aperture")
                            Text("從鏡頭庫帶入")
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                MacFocusableTextField(
                    placeholder: "鏡頭名稱",
                    text: Binding(
                        get: { override?.lensName ?? "" },
                        set: { name in
                            performImmediateEdit { snapshot in
                                if name.isEmpty {
                                    snapshot.document.lensOverride = nil
                                } else {
                                    let fl = snapshot.document.lensOverride?.focalLengthMillimeters ?? 50.0
                                    snapshot.document.lensOverride = LensOverride(lensName: name, focalLengthMillimeters: fl)
                                }
                            }
                        }
                    )
                )

                MacNumericValueField(
                    valueText: "\(Int((override?.focalLengthMillimeters ?? 50.0).rounded())) mm",
                    range: 1...2000,
                    step: 1,
                    fieldWidth: 66,
                    onLiveChange: { val in
                        performContinuousEdit { snapshot in
                            let name = snapshot.document.lensOverride?.lensName ?? "Manual Lens"
                            snapshot.document.lensOverride = LensOverride(lensName: name, focalLengthMillimeters: val)
                        }
                    },
                    onEndEditing: {
                        session.commit()
                    }
                )
            }

            // 個性簽名文字與透明 PNG
            Text("個性簽名")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                MacFocusableTextField(
                    placeholder: "輸入簽名文字",
                    text: Binding(
                        get: { session.displayedDocument.signatureText },
                        set: { txt in
                            performImmediateEdit { $0.document.signatureText = txt }
                        }
                    )
                )

                if session.displayedDocument.signatureImagePNG != nil {
                    headerIconButton(icon: "xmark", isDestructive: true, help: "移除簽名圖片") {
                        performImmediateEdit { $0.document.signatureImagePNG = nil }
                    }
                }

                PhotosPicker(selection: $signaturePickerItem, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(6)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.chromePressable)
                .help("上傳透明 PNG 簽名檔")
            }
        }
    }

    // MARK: - Section 4: 橫向左右切割
    private func splitAccordionSection(split: SplitLayer) -> some View {
        let key = "split"
        return accordionContainer(
            key: key,
            title: "橫向左右切割",
            subtitle: "\(split.count) 張",
            onReset: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.setSplit(SplitLayer(count: 2, gap: .custom(Percent(0))))
                }
            },
            onRemove: {
                performImmediateEdit { snapshot in
                    snapshot.document.layers.setSplit(nil)
                }
                expandedSections.remove(key)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                matteSliderRow(
                    label: "切割張數",
                    value: Double(split.count),
                    range: Double(SplitLayer.minimumCount)...Double(SplitLayer.maximumCount),
                    step: 1,
                    valueText: "\(split.count) 張"
                ) { newVal in
                    performContinuousEdit { snapshot in
                        let gap = snapshot.document.layers.split?.gap ?? .custom(Percent(0))
                        snapshot.document.layers.setSplit(SplitLayer(count: Int(newVal.rounded()), gap: gap))
                    }
                } onEnded: {
                    session.commit()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("平台切片間隙")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            matteOptionPill(
                                title: "IG 無縫",
                                isSelected: split.gap == .custom(Percent(0))
                            ) {
                                performImmediateEdit { snapshot in
                                    snapshot.document.layers.setSplit(SplitLayer(count: split.count, gap: .custom(Percent(0))))
                                }
                            }
                            matteOptionPill(
                                title: "Threads 6pt",
                                isSelected: split.gap == .platform(.threads)
                            ) {
                                performImmediateEdit { snapshot in
                                    snapshot.document.layers.setSplit(SplitLayer(count: split.count, gap: .platform(.threads)))
                                }
                            }
                        }
                        HStack(spacing: 6) {
                            matteOptionPill(
                                title: "X 瀏覽器",
                                isSelected: split.gap == .xCalibrated(.browser) || split.gap == .platform(.x)
                            ) {
                                performImmediateEdit { snapshot in
                                    snapshot.document.layers.setSplit(SplitLayer(count: split.count, gap: .xCalibrated(.browser)))
                                }
                            }
                            matteOptionPill(
                                title: "X iPhone App",
                                isSelected: split.gap == .xCalibrated(.iPhoneApp)
                            ) {
                                performImmediateEdit { snapshot in
                                    snapshot.document.layers.setSplit(SplitLayer(count: split.count, gap: .xCalibrated(.iPhoneApp)))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Section 5: 輸出尺寸與膠片顆粒
    private var outputAccordionSection: some View {
        let key = "output"
        let output = session.displayedDocument.output
        let isPreviewing = (currentLevel == .output)
        let sizeLabel: String = {
            switch output.size {
            case .snsHigh: return "SNS 高畫質"
            case .custom(let w): return "寬 \(w)px"
            case .originalPhoto: return "原圖輸出"
            }
        }()

        return accordionContainer(
            key: key,
            title: "輸出尺寸與膠片顆粒",
            subtitle: sizeLabel,
            onReset: {
                session.setOutput(.unset)
                currentLevel = .basic
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    matteOptionPill(
                        title: "SNS 高畫質",
                        isSelected: { if case .snsHigh = output.size { return true }; return false }()
                    ) {
                        updateOutput { $0.size = .snsHigh }
                    }
                    matteOptionPill(
                        title: "自訂大小",
                        isSelected: { if case .custom = output.size { return true }; return false }()
                    ) {
                        updateOutput { $0.size = .custom(width: 1080) }
                    }
                    matteOptionPill(
                        title: "原圖輸出",
                        isSelected: { if case .originalPhoto = output.size { return true }; return false }()
                    ) {
                        updateOutput { $0.size = .originalPhoto }
                    }
                }

                if case .custom(let width) = output.size {
                    let scene = session.displayedScene
                    let aspect = scene.unitCanvas.height > 0 ? (scene.unitCanvas.width / scene.unitCanvas.height) : 1.0
                    let linked = OutputSettings.linkedCanvas(width: width, height: nil, widthOverHeight: aspect)
                    matteSliderRow(
                        label: "輸出寬度 (高 \(Int(linked.height)))",
                        value: Double(width),
                        range: 64...4096,
                        step: 1,
                        valueText: "\(width)"
                    ) { newVal in
                        updateOutput { $0.size = .custom(width: max(64, Int(newVal.rounded()))) }
                    }
                }

                matteSliderRow(
                    label: "保留原顆粒",
                    value: output.retainedGrain * 100,
                    range: 0...100,
                    step: 1,
                    valueText: "\(Int((output.retainedGrain * 100).rounded()))%"
                ) { newVal in
                    updateOutput { $0.retainedGrain = newVal / 100.0 }
                }

                HStack {
                    Toggle("加上膠片顆粒", isOn: Binding(
                        get: { output.filmGrain.isOn },
                        set: { isOn in
                            updateOutput { $0.filmGrain.isOn = isOn }
                            if isOn {
                                currentLevel = .output
                            }
                        }
                    ))
                    .font(.system(size: 12, weight: .medium))

                    Spacer()

                    Button {
                        currentLevel = isPreviewing ? .basic : .output
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isPreviewing ? "eye.fill" : "eye")
                            Text(isPreviewing ? "成品預覽中" : "預覽顆粒")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isPreviewing ? Color.accentColor : Color.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            isPreviewing ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                    }
                    .buttonStyle(.chromePressable)
                }

                if output.filmGrain.isOn {
                    VStack(spacing: 8) {
                        matteSliderRow(
                            label: "強度",
                            value: output.filmGrain.strength,
                            range: 0...100,
                            step: 1,
                            valueText: "\(Int(output.filmGrain.strength.rounded()))"
                        ) { val in
                            updateOutput { $0.filmGrain.strength = val }
                        }
                        matteSliderRow(
                            label: "顆粒大小",
                            value: output.filmGrain.size,
                            range: 0...100,
                            step: 1,
                            valueText: "\(Int(output.filmGrain.size.rounded()))"
                        ) { val in
                            updateOutput { $0.filmGrain.size = val }
                        }
                        matteSliderRow(
                            label: "暗部",
                            value: output.filmGrain.shadow,
                            range: 0...100,
                            step: 1,
                            valueText: "\(Int(output.filmGrain.shadow.rounded()))"
                        ) { val in
                            updateOutput { $0.filmGrain.shadow = val }
                        }
                        matteSliderRow(
                            label: "高光",
                            value: output.filmGrain.highlight,
                            range: 0...100,
                            step: 1,
                            valueText: "\(Int(output.filmGrain.highlight.rounded()))"
                        ) { val in
                            updateOutput { $0.filmGrain.highlight = val }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Section 6: 畫布模板（支援輸入自訂名稱新增、一鍵套用、修改名稱與刪除）
    private var templatesAccordionSection: some View {
        let key = "templates"
        return accordionContainer(
            key: key,
            title: "畫布模板",
            subtitle: "\(savedTemplates.count) 組"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text("將目前畫布儲存為新模板")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    MacFocusableTextField(
                        placeholder: "輸入模板名稱（選填）",
                        text: $newTemplateName,
                        onSubmitAction: {
                            saveCurrentAsTemplate()
                        }
                    )

                    matteActionButton(title: "新增模板", icon: "plus") {
                        saveCurrentAsTemplate()
                    }
                    .frame(width: 82)
                }

                if !savedTemplates.isEmpty {
                    let orderedTemplates = FrameTemplateOrder.sorted(savedTemplates)
                    Divider()
                        .overlay(Color.primary.opacity(0.08))

                    HStack {
                        Text("已儲存的模板")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if orderedTemplates.count > 1 {
                            Text("長按可拖動排序")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    MacTemplateReorderableList(
                        templates: orderedTemplates,
                        rowSpacing: 6,
                        cornerRadius: 8,
                        canReorderRow: { editingTemplateID != $0.id },
                        onCommitReorder: { source, destination in
                            _ = FrameTemplateOrder.applyMove(on: orderedTemplates, from: source, to: destination)
                            try? modelContext.save()
                        }
                    ) { template, isDragging in
                        HStack(spacing: 6) {
                            if editingTemplateID == template.id {
                                MacFocusableTextField(
                                    placeholder: "模板名稱",
                                    text: $editingTemplateName,
                                    onSubmitAction: {
                                        commitTemplateRename(template)
                                    },
                                    onCancelAction: {
                                        editingTemplateID = nil
                                    }
                                )

                                RowIconActionButton(systemName: "checkmark", tint: .accentColor, size: 28, helpText: "確認名稱") {
                                    commitTemplateRename(template)
                                }
                                RowIconActionButton(systemName: "xmark", size: 28, helpText: "取消") {
                                    editingTemplateID = nil
                                }
                            } else {
                                if orderedTemplates.count > 1 {
                                    Image(systemName: "line.3.horizontal")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(isDragging ? Color.accentColor : Color.secondary.opacity(0.6))
                                }

                                TemplateListThumbnailView(
                                    template: template,
                                    maxEdge: 28,
                                    fallbackPhoto: session.currentEntry?.cgImage,
                                    fallbackExif: session.currentEntry?.exif
                                )

                                Text(template.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                RowIconActionButton(systemName: "pencil", size: 28, helpText: "修改模板名稱") {
                                    editingTemplateID = template.id
                                    editingTemplateName = template.name
                                }

                                CapsuleActionButton("套用", style: .prominent, height: 28) {
                                    performImmediateEdit { snapshot in
                                        snapshot.apply(template: template.document)
                                    }
                                }

                                RowIconActionButton(systemName: "trash", isDestructive: true, size: 28, helpText: "刪除模板") {
                                    modelContext.delete(template)
                                    try? modelContext.save()
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isDragging ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04))
                        )
                    }
                }
            }
        }
    }

    private func saveCurrentAsTemplate() {
        let trimmed = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty
            ? "我的風格 \(Date().formatted(date: .numeric, time: .shortened))"
            : trimmed
        let previewData = QuickImportRendering.generateTemplatePreviewData(
            document: session.displayedDocument,
            photo: session.currentEntry?.cgImage,
            exif: session.currentEntry?.exif
        )
        let template = FrameTemplate(
            name: finalName,
            documentJSON: try? String(data: JSONEncoder().encode(session.displayedDocument), encoding: .utf8),
            previewImageData: previewData,
            sortOrder: FrameTemplateOrder.topSortOrderForNewTemplate(existing: savedTemplates)
        )
        modelContext.insert(template)
        try? modelContext.save()
        newTemplateName = ""
    }

    private func commitTemplateRename(_ template: FrameTemplate) {
        let trimmed = editingTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            template.name = trimmed
            try? modelContext.save()
        }
        editingTemplateID = nil
    }

    // MARK: - 共用霧面 Accordion 區塊與控制元件（嚴禁玻璃疊玻璃、嚴禁雙層邊框）
    private func accordionContainer<Content: View>(
        key: String,
        title: String,
        subtitle: String = "",
        canMoveUp: Bool = false,
        canMoveDown: Bool = false,
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil,
        onReset: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = expandedSections.contains(key)
        return VStack(spacing: 0) {
            // 標題列（如圖 3：左 `⌄ / ›` + 標題 + 右側快速操作小圖示）
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if isExpanded {
                            expandedSections.remove(key)
                            clearToolStripSelectionIfCollapsed(sectionKey: key)
                        } else {
                            expandedSections.insert(key)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12)

                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)

                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // 右側工具小按鈕（移動順序、重設、移除圖層）
                HStack(spacing: 4) {
                    if let onMoveUp, canMoveUp {
                        headerIconButton(icon: "arrow.up", help: "上移圖層", action: onMoveUp)
                    }
                    if let onMoveDown, canMoveDown {
                        headerIconButton(icon: "arrow.down", help: "下移圖層", action: onMoveDown)
                    }
                    if let onReset {
                        headerIconButton(icon: "arrow.counterclockwise", help: "重設此項", action: onReset)
                    }
                    if let onRemove {
                        headerIconButton(icon: "xmark", isDestructive: true, help: "移除此圖層", action: onRemove)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(isExpanded ? 0.045 : 0.02))

            if isExpanded {
                content()
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 14)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
        }
    }

    private func headerIconButton(icon: String, isDestructive: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        MacInspectorHeaderIconButton(icon: icon, isDestructive: isDestructive, help: help, action: action)
    }

    /// 圖 3 樣式滑桿列：左標籤 + 中間無級距純淨滑桿 + 右側深灰霧面數值框
    private func matteSliderRow(
        label: String,
        value: Double,
        range: ClosedRange<Double>,
        step: Double,
        valueText: String,
        onChange: @escaping (Double) -> Void,
        onEnded: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .leading)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { min(range.upperBound, max(range.lowerBound, value)) },
                    set: { raw in
                        onChange(NumericFieldInput.snap(raw, step: step, range: range))
                    }
                ),
                in: range
            ) { editing in
                if editing {
                    if let keyWindow = NSApp.keyWindow, keyWindow.firstResponder is NSTextView {
                        keyWindow.makeFirstResponder(nil)
                    }
                } else {
                    onEnded?()
                }
            }
            .controlSize(.small)

            MacNumericValueField(
                valueText: valueText,
                range: range,
                step: step,
                onLiveChange: onChange,
                onEndEditing: onEnded
            )
        }
    }

    private func matteOptionPill(
        title: String,
        isSelected: Bool,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        MacMatteOptionPill(title: title, isSelected: isSelected, isDisabled: disabled, action: action)
    }

    private func matteActionButton(
        title: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        MacMatteActionButton(title: title, icon: icon, action: action)
    }

    private func colorSwatchButton(
        color: RGBColor,
        current: RGBColor,
        action: @escaping () -> Void
    ) -> some View {
        let isSelected = abs(color.red - current.red) < 0.02
            && abs(color.green - current.green) < 0.02
            && abs(color.blue - current.blue) < 0.02
        return MacColorSwatchButton(color: color, isSelected: isSelected, action: action)
    }

    // MARK: - 動作與狀態輔助函式
    private func syncInitialExpandedSections() {
        expandedSections.insert("photo")
        for ring in session.displayedDocument.layers.borders {
            expandedSections.insert("border-\(ring.id)")
        }
        for slot in session.displayedDocument.layers.infos.keys {
            expandedSections.insert("info-\(slot.rawValue)")
        }
        if session.displayedDocument.layers.split != nil {
            expandedSections.insert("split")
        }
    }

    private func ensurePanelOpen(expanding key: String) {
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            if isCollapsed {
                isCollapsed = false
            }
            expandedSections.insert(key)
        }
    }

    private func clearToolStripSelectionIfCollapsed(sectionKey key: String) {
        switch selectedStripTool {
        case .photo where key == "photo":
            selectedStripTool = nil
        case .border where key.hasPrefix("border-") && session.displayedDocument.layers.borders.allSatisfy { !expandedSections.contains("border-\($0.id)") }:
            selectedStripTool = nil
        case .info where key.hasPrefix("info-") && session.displayedDocument.layers.infos.keys.allSatisfy { !expandedSections.contains("info-\($0.rawValue)") }:
            selectedStripTool = nil
        case .split where key == "split":
            selectedStripTool = nil
        case .output where key == "output":
            selectedStripTool = nil
        case .templates where key == "templates":
            selectedStripTool = nil
        default:
            break
        }
    }

    /// 點擊最右側「邊框」圖示：支援新增多層邊框（#1, #2, #3...）並自動展開
    private func addBorderLayer() {
        var addedID: BorderRing.ID?
        performImmediateEdit { snapshot in
            addedID = try? snapshot.document.layers.addBorder(
                color: .white,
                sizing: .equal(Percent(5))
            )
        }
        if let id = addedID ?? session.displayedDocument.layers.borders.last?.id {
            ensurePanelOpen(expanding: "border-\(id)")
        }
        currentLevel = .basic
    }

    /// 點擊最右側「資訊」圖示：支援在剩餘空插槽新增多個資訊列（最多 8 個位置）並自動展開
    private func addInfoLayer() {
        let existing = session.displayedDocument.layers.infos
        if let nextSlot = Self.preferredInfoSlots.first(where: { existing[$0] == nil }) {
            performImmediateEdit { snapshot in
                let defaultBar = InfoBar(
                    spacing: Percent(0),
                    regions: InfoBar.makeRegions(from: [.camera, .spacer, .lens, .spacer, .parameters])
                )
                snapshot.document.layers.setInfo(defaultBar, at: nextSlot)
            }
            ensurePanelOpen(expanding: "info-\(nextSlot.rawValue)")
        } else if let firstSlot = Self.preferredInfoSlots.first {
            ensurePanelOpen(expanding: "info-\(firstSlot.rawValue)")
        }
        currentLevel = .basic
    }

    private func addOrFocusSplitLayer() {
        if session.displayedDocument.layers.split == nil {
            performImmediateEdit { snapshot in
                snapshot.document.layers.setSplit(SplitLayer(count: 2, gap: .custom(Percent(0))))
            }
        }
        ensurePanelOpen(expanding: "split")
        currentLevel = .basic
    }

    private func addOrFocusOutputSection() {
        var output = session.displayedDocument.output
        output.isAdded = true
        session.setOutput(output)
        ensurePanelOpen(expanding: "output")
    }

    private func moveInfoSlot(from source: InfoSlot, to destination: InfoSlot) {
        guard source != destination else { return }
        if session.activeDraft == nil {
            session.enter(.existing(.info(source)))
        }
        _ = session.moveInfo(from: source, to: destination)
        session.commit()
        expandedSections.remove("info-\(source.rawValue)")
        expandedSections.insert("info-\(destination.rawValue)")
    }

    private func setRegionAlignment(_ alignment: InfoAlignment, slot: InfoSlot, regionIndex: Int) {
        performImmediateEdit { snapshot in
            guard var updated = snapshot.document.layers.infos[slot],
                  updated.regions.indices.contains(regionIndex) else { return }
            updated.regions[regionIndex].alignment = alignment
            snapshot.document.layers.setInfo(updated, at: slot)
        }
    }

    @ViewBuilder
    private func equalOrPerSideControls(
        ring: BorderRing,
        perSide: EdgeValues<Percent>,
        polaroidLocked: Bool
    ) -> some View {
        let isEqual = ring.sizing.usesEqualWidthSlider
        HStack(spacing: 6) {
            matteOptionPill(title: "四邊等距", isSelected: isEqual, disabled: polaroidLocked) {
                performImmediateEdit { snapshot in
                    guard let current = snapshot.document.layers.border(ring.id)?.sizing else { return }
                    if case .ratio(let sizing) = current {
                        try? snapshot.document.layers.setSizing(.ratio(sizing.withEqualBorders(true)), on: ring.id)
                    } else {
                        try? snapshot.document.layers.setSizing(.equal(perSide.top), on: ring.id)
                    }
                }
            }
            matteOptionPill(title: "逐邊調整", isSelected: !isEqual, disabled: polaroidLocked) {
                performImmediateEdit { snapshot in
                    guard let current = snapshot.document.layers.border(ring.id)?.sizing else { return }
                    if case .ratio(let sizing) = current {
                        try? snapshot.document.layers.setSizing(.ratio(sizing.withEqualBorders(false)), on: ring.id)
                    } else {
                        try? snapshot.document.layers.setSizing(.perSide(perSide), on: ring.id)
                    }
                }
            }
        }
    }

    private func applyBorderWidth(
        _ value: Double,
        id: BorderRing.ID,
        edges targets: Set<PaddingEdge>? = nil
    ) {
        let percent = Percent(BorderWidthStep.snapped(value))
        performContinuousEdit { snapshot in
            guard let ring = snapshot.document.layers.border(id) else { return }
            switch ring.sizing {
            case .equal:
                try? snapshot.document.layers.setSizing(.equal(percent), on: id)
            case .perSide:
                var edges = ring.sizing.convertedToPerSide()
                let written = targets ?? Set(PaddingEdge.allCases)
                for edge in written {
                    edges[edge] = percent
                }
                try? snapshot.document.layers.setSizing(.perSide(edges), on: id)
            case .ratio(var ratio):
                let written = targets ?? Set(PaddingEdge.allCases)
                for edge in written {
                    ratio.minimum[edge] = percent
                }
                try? snapshot.document.layers.setSizing(.ratio(ratio), on: id)
            }
        }
    }

    private func updateOutput(_ change: (inout OutputSettings) -> Void) {
        var output = session.displayedDocument.output
        output.isAdded = true
        change(&output)
        session.setOutput(output)
    }

    private func performImmediateEdit(_ update: (inout EditSnapshot) -> Void) {
        if session.activeDraft == nil {
            session.enter(.photo)
        }
        session.edit(update)
        session.commit()
    }

    private func performContinuousEdit(_ update: (inout EditSnapshot) -> Void) {
        if session.activeDraft == nil {
            session.enter(.photo)
        }
        session.edit(update)
    }

    private func importSignatureImage(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let png = SignatureImage.normalizedPNG(data) else { return }
        performImmediateEdit { snapshot in
            snapshot.document.signatureImagePNG = png
        }
    }

    private func borderSummaryText(_ ring: BorderRing) -> String {
        switch ring.sizing {
        case .equal(let p):
            return "等距 \(BorderWidthStep.label(p.value))%"
        case .perSide(let edges):
            return "逐邊 \(BorderWidthStep.label(edges.top.value))/\(BorderWidthStep.label(edges.bottom.value))%"
        case .ratio(let r):
            return r.aspect.displayName(rotated: r.rotated)
        }
    }

    private func slotDisplayName(_ slot: InfoSlot) -> String {
        switch slot {
        case .photoTop: return "照片內・上"
        case .photoBottom: return "照片內・下"
        case .photoLeft: return "照片內・左"
        case .photoRight: return "照片內・右"
        case .frameTop: return "邊框・上"
        case .frameBottom: return "邊框・下"
        case .frameLeft: return "邊框・左"
        case .frameRight: return "邊框・右"
        }
    }
}

// MARK: - 面板專屬 Hover 霧面輔助元件（維持純霧面層級，不嵌套玻璃）

private struct MacToolStripHoverButton: View {
    let icon: String
    let tooltip: String
    var isSelected: Bool = false
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        let backgroundOpacity = MacToolStripStyle.buttonBackgroundOpacity(isSelected: isSelected, isHovered: isHovered)
        let strokeOpacity = MacToolStripStyle.buttonStrokeOpacity(isSelected: isSelected, isHovered: isHovered)
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.accentColor : (isHovered ? Color.primary : Color.primary.opacity(0.85)))
                .frame(width: MacToolStripStyle.buttonSize, height: MacToolStripStyle.buttonSize)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            backgroundOpacity > 0
                                ? (isSelected ? Color.accentColor.opacity(backgroundOpacity) : Color.primary.opacity(backgroundOpacity))
                                : Color.clear
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            strokeOpacity > 0
                                ? (isSelected ? Color.accentColor.opacity(strokeOpacity) : Color.primary.opacity(strokeOpacity))
                                : Color.clear,
                            lineWidth: isSelected ? 0.8 : 0.6
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .help(tooltip)
    }
}

private struct MacInspectorHeaderIconButton: View {
    let icon: String
    var isDestructive: Bool = false
    let help: String
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isDestructive ? (isHovered ? .red : .red.opacity(0.8)) : (isHovered ? .primary : .secondary))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isDestructive ? Color.red.opacity(isHovered ? 0.20 : 0.08) : Color.primary.opacity(isHovered ? 0.14 : 0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isDestructive ? Color.red.opacity(isHovered ? 0.30 : 0.12) : Color.primary.opacity(isHovered ? 0.16 : 0.06),
                            lineWidth: 0.5
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

private struct MacMatteOptionPill: View {
    let title: String
    let isSelected: Bool
    var isDisabled: Bool = false
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button {
            guard !isDisabled else { return }
            action()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 1.0 : 0.85))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.accentColor.opacity(isHovered ? 0.24 : 0.16)
                                : Color.primary.opacity(isHovered ? 0.12 : 0.06)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? Color.accentColor.opacity(0.75)
                                : Color.primary.opacity(isHovered ? 0.20 : 0.08),
                            lineWidth: 0.8
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1)
    }
}

private struct MacMatteActionButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.14 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isHovered ? 0.22 : 0.10), lineWidth: 0.6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
    }
}

private struct MacColorSwatchButton: View {
    let color: RGBColor
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(red: color.red, green: color.green, blue: color.blue))
                .frame(width: 22, height: 22)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.gray.opacity(isHovered ? 0.85 : 0.45),
                            lineWidth: isSelected ? 2 : (isHovered ? 1.5 : 1)
                        )
                )
                .scaleEffect(isHovered ? 1.08 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.chromePressable)
        .onHover { isHovered = $0 }
    }
}
#endif


#if os(macOS)
/// 編輯選項右側的數值框：
/// - 點擊輸入數字，Enter 或點旁邊空白/其他元件立即套用並取消焦點，Esc 取消並還原。
/// - 輸入中可直接拖曳滑桿（即時同步數值，結束後不回退為舊輸入文字）。
/// - 輸入中按 ↑/↓ 依 step 調整數值，按 Shift+↑/↓ 依 10 倍調整。
struct MacNumericValueField: View {
    var valueText: String
    var range: ClosedRange<Double>
    var step: Double = 1
    var fieldWidth: CGFloat = 48
    var onLiveChange: (Double) -> Void
    var onEndEditing: (() -> Void)? = nil

    @State private var text: String
    @State private var editState: MacNumericEditState
    @State private var modifiedViaStep = false
    @State private var resignToken = 0
    @FocusState private var isFocused: Bool

    init(
        valueText: String,
        range: ClosedRange<Double>,
        step: Double = 1,
        fieldWidth: CGFloat = 48,
        onLiveChange: @escaping (Double) -> Void,
        onEndEditing: (() -> Void)? = nil
    ) {
        self.valueText = valueText
        self.range = range
        self.step = step
        self.fieldWidth = fieldWidth
        self.onLiveChange = onLiveChange
        self.onEndEditing = onEndEditing
        let initial = MacNumericEditState(initialValueText: valueText)
        self._editState = State(initialValue: initial)
        self._text = State(initialValue: initial.text)
    }

    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 11, design: .monospaced))
                .focused($isFocused)
                .onSubmit { commitAndEndEditing() }
            let suffix = NumericFieldInput.suffix(of: valueText)
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .onTapGesture {
                        isFocused = true
                    }
            }
        }
        .foregroundStyle(.primary)
        .frame(width: fieldWidth, height: 22)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(isFocused ? 0.12 : 0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(
                    isFocused ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.10),
                    lineWidth: isFocused ? 1 : 0.5
                )
        )
        .macTextFieldInteraction(
            isFocused: isFocused,
            resignToken: resignToken,
            onArrowStep: { direction, isShift in
                applyArrowStep(direction: direction, shiftPressed: isShift)
            },
            onEnter: {
                commitAndEndEditing()
            },
            onEscape: {
                cancelAndEndEditing()
            },
            onOutsideClick: {
                flushPendingEdits()
                isFocused = false
            }
        )
        .onAppear {
            syncFromModel(valueText)
        }
        .onChange(of: text) { _, newValue in
            if newValue != editState.text {
                editState.userEditedText(newValue)
            }
        }
        .onChange(of: valueText) { _, newValue in
            syncFromModel(newValue)
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                finishFocusLoss()
            }
        }
    }

    private func syncFromModel(_ newValue: String) {
        editState.syncFromModel(newValue)
        if text != editState.text {
            text = editState.text
        }
    }

    private func applyArrowStep(direction: Int, shiftPressed: Bool) {
        let next = editState.applyArrowStep(
            direction: direction,
            shiftPressed: shiftPressed,
            step: step,
            range: range,
            fallbackValueText: valueText
        )
        text = editState.text
        modifiedViaStep = true
        onLiveChange(next)
    }

    private func commitAndEndEditing() {
        flushPendingEdits()
        endFocus()
    }

    private func cancelAndEndEditing() {
        editState.cancelTypedEdit(modelValueText: valueText)
        text = editState.text
        if modifiedViaStep {
            modifiedViaStep = false
            onEndEditing?()
        }
        endFocus()
    }

    private func finishFocusLoss() {
        flushPendingEdits()
    }

    private func flushPendingEdits() {
        if editState.hasPendingTypedEdit {
            if let typed = editState.commitTypedValue(range: range) {
                let formatted = NumericFieldInput.format(typed, step: step)
                editState.text = formatted
                text = formatted
                modifiedViaStep = false
                onLiveChange(typed)
                onEndEditing?()
            } else {
                editState.cancelTypedEdit(modelValueText: valueText)
                text = editState.text
                if modifiedViaStep {
                    modifiedViaStep = false
                    onEndEditing?()
                }
            }
        } else if modifiedViaStep {
            modifiedViaStep = false
            onEndEditing?()
        }
    }

    private func endFocus() {
        isFocused = false
        resignToken += 1
    }
}

/// 檢視器一般文字欄位：按 Enter 或點擊旁邊時自動結束焦點，按 Esc 取消輸入狀態。
private struct MacFocusableTextField: View {
    var placeholder: String
    @Binding var text: String
    var onSubmitAction: (() -> Void)? = nil
    var onCancelAction: (() -> Void)? = nil

    @State private var resignToken = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
            .focused($isFocused)
            .onSubmit {
                onSubmitAction?()
                endFocus()
            }
            .macTextFieldInteraction(
                isFocused: isFocused,
                resignToken: resignToken,
                onEnter: {
                    onSubmitAction?()
                    endFocus()
                },
                onEscape: {
                    onCancelAction?()
                    endFocus()
                },
                onOutsideClick: {
                    isFocused = false
                }
            )
    }

    private func endFocus() {
        isFocused = false
        resignToken += 1
    }
}
#endif
