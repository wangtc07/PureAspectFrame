import SwiftUI
import PhotosUI

/// 邊框寬度以 0.5 為一級，輸入的數字也收進這個級距。
nonisolated enum BorderWidthStep {
    static let range: ClosedRange<Double> = 0...40
    static let step = 0.5

    static func snapped(_ value: Double) -> Double {
        let steps = (value / step).rounded()
        let snapped = steps * step
        return min(range.upperBound, max(range.lowerBound, snapped))
    }

    static func label(_ value: Double) -> String {
        let snapped = snapped(value)
        if abs(snapped.rounded() - snapped) < 0.001 {
            return String(format: "%.0f", snapped)
        }
        return String(format: "%.1f", snapped)
    }
}

/// 逐邊寬度的連結。長按後可再點多邊；開始拖其中一條滑桿才編成同一組。雙擊已連結的邊則退出該組。
struct BorderEdgeLinks {
    var groups: [Set<PaddingEdge>] = []
    var pending: Set<PaddingEdge> = []
    var lastTap: (edge: PaddingEdge, date: Date)?

    var isChoosing: Bool { !pending.isEmpty }

    func isPending(_ edge: PaddingEdge) -> Bool {
        pending.contains(edge)
    }

    func targets(for edge: PaddingEdge) -> Set<PaddingEdge> {
        if let group = groups.first(where: { $0.contains(edge) && $0.count >= 2 }) {
            return group
        }
        return [edge]
    }

    func isLinked(_ edge: PaddingEdge) -> Bool {
        targets(for: edge).count >= 2
    }

    mutating func longPress(_ edge: PaddingEdge) {
        pending = [edge]
        lastTap = nil
    }

    mutating func tap(_ edge: PaddingEdge, now: Date = Date()) {
        if isChoosing {
            if pending.contains(edge) {
                pending.remove(edge)
            } else {
                pending.insert(edge)
            }
            lastTap = nil
            return
        }
        if let lastTap, lastTap.edge == edge, now.timeIntervalSince(lastTap.date) < 0.35 {
            unlink(edge)
            self.lastTap = nil
            return
        }
        lastTap = (edge, now)
    }

    /// 拖到待選裡的邊時，才把目前點選的邊收成一組。
    mutating func beginDrag(on edge: PaddingEdge) -> Set<PaddingEdge> {
        if pending.contains(edge) {
            if pending.count >= 2 {
                let selected = pending
                groups = groups
                    .map { $0.subtracting(selected) }
                    .filter { $0.count >= 2 }
                groups.append(selected)
            }
            pending = []
        } else if isChoosing {
            pending = []
        }
        return targets(for: edge)
    }

    mutating func unlink(_ edge: PaddingEdge) {
        groups.removeAll { $0.contains(edge) }
    }
}

/// 選項調整層 (D) 具體調整介面 (E19, E22, D4, D5)
public struct EditorOptionAdjustViews: View {
    @Bindable var session: EditSession
    var target: ToolTarget
    var option: ActiveOption
    var onRetarget: (ToolTarget) -> Void
    @FocusState private var isSignatureFieldFocused: Bool
    @FocusState private var isBorderWidthFocused: Bool
    @State private var signaturePickerItem: PhotosPickerItem?
    @State private var borderWidthText = ""
    @State private var borderEdgeLinks = BorderEdgeLinks()
    @State private var showingBorderColorPicker = false
    @State private var showingBackgroundColorPicker = false

    public init(
        session: EditSession,
        target: ToolTarget,
        option: ActiveOption,
        onRetarget: @escaping (ToolTarget) -> Void = { _ in }
    ) {
        self.session = session
        self.target = target
        self.option = option
        self.onRetarget = onRetarget
    }

    public var body: some View {
        VStack(spacing: 12) {
            switch option {
            case .photoRatio:
                photoRatioView
            case .photoCrop:
                photoCropView
            case .borderSizingType:
                borderSizingTypeView
            case .borderPerSideOrEqual:
                borderPerSideOrEqualView
            case .borderCanvasAspect:
                borderCanvasAspectView
            case .borderWidth:
                borderWidthView
            case .borderColor:
                borderColorView
            case .borderOpacity:
                borderOpacityView
            case .borderBackground:
                borderBackgroundView
            case .infoSlot:
                infoSlotView
            case .infoSpacing:
                infoSpacingView
            case .infoRegions:
                infoRegionsView
            case .infoContent:
                infoContentView
            case .infoRotation:
                infoRotationView
            case .infoLensOverride:
                infoLensOverrideView
            case .infoSignature:
                infoSignatureView
            case .infoWatermark:
                infoWatermarkView
            case .splitCount:
                splitCountView
            case .splitGap:
                splitGapView
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - 照片調整
    private var photoRatioView: some View {
        let locked = session.displayedDocument.layers.isPolaroidCanvas
        let photo = session.displayedDocument.layers.photo
        let current = photo.imageRatio
        let rotated = photo.ratioRotated
        return VStack(spacing: 8) {
            Text(locked ? "拍立得圖窗已固定，圖片比例不可改" : "圖片比例")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ImageRatio.allCases, id: \.self) { ratio in
                            let selected = (ratio == current)
                            Button {
                                guard !locked else { return }
                                session.edit { snapshot in
                                    snapshot.document.layers.photo.imageRatio = ratio
                                    if !ratio.canRotate {
                                        snapshot.document.layers.photo.ratioRotated = false
                                    }
                                }
                            } label: {
                                Text(ratio.displayName(rotated: selected && rotated))
                                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(locked)
                            .opacity(locked ? 0.45 : 1)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                Button {
                    guard !locked, current.canRotate else { return }
                    session.edit { snapshot in
                        snapshot.document.layers.photo.ratioRotated.toggle()
                    }
                } label: {
                    Image(systemName: "rotate.right")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(locked || !current.canRotate)
                .opacity(locked || !current.canRotate ? 0.35 : 1)
                .accessibilityLabel("旋轉圖片比例直橫")
            }
        }
    }

    private var photoCropView: some View {
        HStack(spacing: 8) {
            Text("雙指縮放或拖曳裁切")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                session.rotateSelectedPhoto()
            } label: {
                Label("旋轉相片", systemImage: "rotate.right")
                    .font(.footnote)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("旋轉內部相片")

            Button("重設") {
                if let photoID = session.selectedPhotoID {
                    session.editCrop(for: photoID) { crop in
                        crop = .identity
                    }
                }
            }
            .font(.footnote)
            .buttonStyle(.bordered)
        }
    }

    // MARK: - 邊框調整
    private var currentBorderID: BorderRing.ID? {
        if case .existing(.border(let id)) = target { return id }
        return session.displayedDocument.layers.borders.last?.id
    }

    private var borderSizingTypeView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        let isRatio = ring.sizing.isRatio
        return AnyView(
            VStack(spacing: 8) {
                Text("邊寬方式")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("邊寬方式", selection: Binding(
                    get: { isRatio ? 0 : 1 },
                    set: { val in
                        session.edit { snapshot in
                            if val == 0 {
                                // 邊框比例
                                let aspect: CanvasAspect = .r1x1
                                let minVal = ring.sizing.convertedToPerSide()
                                let wasEqual = if case .equal = ring.sizing { true } else { false }
                                let sizing = RatioSizing(
                                    aspect: aspect,
                                    minimum: wasEqual ? minVal.equalizedToNearest() : minVal,
                                    role: .drives,
                                    equalBorders: wasEqual
                                )
                                try? snapshot.document.layers.setSizing(.ratio(sizing), on: id)
                            } else {
                                // 直接設定邊寬
                                let minVal = ring.sizing.convertedToPerSide()
                                try? snapshot.document.layers.setSizing(.perSide(minVal), on: id)
                            }
                        }
                    }
                )) {
                    Text("邊框比例").tag(0)
                    Text("直接設定邊寬").tag(1)
                }
                .pickerStyle(.segmented)
            }
        )
    }

    private var borderPerSideOrEqualView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        let polaroidLocked = session.displayedDocument.layers.isPolaroidCanvas
        let isEqual = ring.sizing.usesEqualWidthSlider
        return AnyView(
            VStack(spacing: 8) {
                Text(polaroidLocked ? "拍立得圖窗已固定，留白不可改" : "留白模式")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Picker("留白模式", selection: Binding(
                    get: { isEqual ? 0 : 1 },
                    set: { val in
                        guard !polaroidLocked else { return }
                        session.edit { snapshot in
                            guard let current = snapshot.document.layers.border(id)?.sizing else { return }
                            if case .ratio(let sizing) = current {
                                try? snapshot.document.layers.setSizing(
                                    .ratio(sizing.withEqualBorders(val == 0)),
                                    on: id
                                )
                            } else if val == 0 {
                                let perSide = current.convertedToPerSide()
                                try? snapshot.document.layers.setSizing(.equal(perSide.top), on: id)
                            } else {
                                let perSide = current.convertedToPerSide()
                                try? snapshot.document.layers.setSizing(.perSide(perSide), on: id)
                            }
                        }
                    }
                )) {
                    Text("四邊等距").tag(0)
                    Text("逐邊調整").tag(1)
                }
                .pickerStyle(.segmented)
                .disabled(polaroidLocked)
                .opacity(polaroidLocked ? 0.45 : 1)
            }
        )
    }

    private var borderCanvasAspectView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id),
              case .ratio(let ratioSizing) = ring.sizing else {
            return AnyView(EmptyView())
        }
        let isFollowing = (ratioSizing.role != .drives && ratioSizing.role != .detached)
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                if isFollowing {
                    Text("已連結至驅動圈 (鎖定比例)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .center, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(
                                [CanvasAspect.r1x1, .r4x5, .r3x2, .r9x16, .r3x4, .polaroidMini, .polaroidSquare, .polaroidWide],
                                id: \.self
                            ) { aspect in
                                let selected = (aspect == ratioSizing.aspect)
                                Button {
                                    guard !isFollowing else { return }
                                    session.edit { snapshot in
                                        try? snapshot.document.layers.setRatioAspect(aspect, on: id)
                                    }
                                } label: {
                                    Text(aspect.displayName(rotated: selected && ratioSizing.rotated))
                                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06),
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule().strokeBorder(
                                                selected ? Color.accentColor : Color.clear,
                                                lineWidth: 1
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(isFollowing)
                            }
                        }
                    }
                    Button {
                        guard !isFollowing else { return }
                        session.edit { snapshot in
                            try? snapshot.document.layers.toggleCanvasOrientation(on: id)
                        }
                    } label: {
                        Image(systemName: "rotate.right")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isFollowing || !ratioSizing.aspect.canRotate)
                    .opacity(isFollowing || !ratioSizing.aspect.canRotate ? 0.35 : 1)
                    .accessibilityLabel("旋轉畫布比例")
                }
            }
        )
    }

    private var borderWidthView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        if session.displayedDocument.layers.isPolaroidCanvas {
            return AnyView(
                Text("拍立得圖窗已固定，邊框寬度不可改")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            )
        }
        let perSide = ring.sizing.convertedToPerSide()
        if ring.sizing.usesEqualWidthSlider {
            let shown = ring.sizing.ratioSizing?.equalBorders == true
                ? perSide.equalizedToNearest()
                : perSide
            return AnyView(equalWidthControls(perSide: shown, id: id))
        }
        return AnyView(perSideWidthControls(perSide: perSide, id: id))
    }

    private func equalWidthControls(perSide: EdgeValues<Percent>, id: BorderRing.ID) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text("邊框寬度")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                TextField("寬度", text: $borderWidthText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .multilineTextAlignment(.trailing)
                    .font(.footnote.monospacedDigit())
                    .frame(width: 56)
                    .focused($isBorderWidthFocused)
                    .onSubmit(commitBorderWidthText)
                    #if os(iOS)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            if isBorderWidthFocused {
                                Spacer()
                                Button(action: commitBorderWidthText) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .bold))
                                }
                                .accessibilityLabel("完成輸入")
                            }
                        }
                    }
                    #endif
                Text("%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { perSide.top.value },
                    set: { newVal in
                        applyBorderWidth(BorderWidthStep.snapped(newVal), id: id)
                    }
                ),
                in: BorderWidthStep.range,
                step: BorderWidthStep.step
            )
            .onAppear {
                guard !isBorderWidthFocused else { return }
                borderWidthText = BorderWidthStep.label(perSide.top.value)
            }
            .onChange(of: perSide.top.value) { _, newValue in
                guard !isBorderWidthFocused else { return }
                borderWidthText = BorderWidthStep.label(newValue)
            }
            .onChange(of: isBorderWidthFocused) { _, focused in
                if !focused { commitBorderWidthText() }
            }
        }
    }

    private func perSideWidthControls(perSide: EdgeValues<Percent>, id: BorderRing.ID) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("邊框寬度")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                if borderEdgeLinks.isChoosing {
                    Text("再點其他邊，滑動後連結")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
            }
            ForEach(PaddingEdge.allCases) { edge in
                perSideWidthRow(edge: edge, perSide: perSide, id: id)
            }
        }
    }

    private func perSideWidthRow(edge: PaddingEdge, perSide: EdgeValues<Percent>, id: BorderRing.ID) -> some View {
        let linked = borderEdgeLinks.isLinked(edge)
        let armed = borderEdgeLinks.isPending(edge)
        let value = perSide[edge].value
        return HStack(spacing: 8) {
            Text(edge.rawValue)
                .font(.footnote.weight(linked || armed ? .semibold : .regular))
                .foregroundStyle(armed ? Color.accentColor : (linked ? Color.primary : Color.secondary))
                .frame(width: 28, height: 28)
                .background(
                    (armed || linked) ? Color.accentColor.opacity(armed ? 0.22 : 0.12) : Color.primary.opacity(0.06),
                    in: Circle()
                )
                .overlay {
                    if linked {
                        Circle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1)
                    }
                }
                .contentShape(Circle())
                .onLongPressGesture(minimumDuration: 0.45) {
                    borderEdgeLinks.longPress(edge)
                }
                .onTapGesture {
                    borderEdgeLinks.tap(edge)
                }
            Slider(
                value: Binding(
                    get: { value },
                    set: { newValue in
                        let edges = borderEdgeLinks.beginDrag(on: edge)
                        applyBorderWidth(
                            BorderWidthStep.snapped(newValue),
                            id: id,
                            edges: edges
                        )
                    }
                ),
                in: BorderWidthStep.range,
                step: BorderWidthStep.step
            )
            Text("\(BorderWidthStep.label(value))%")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func commitBorderWidthText() {
        guard let id = currentBorderID,
              let ring = session.displayedDocument.layers.border(id) else { return }
        let normalized = borderWidthText.replacingOccurrences(of: ",", with: ".")
        guard let number = Double(normalized) else {
            borderWidthText = BorderWidthStep.label(ring.sizing.convertedToPerSide().top.value)
            isBorderWidthFocused = false
            return
        }
        let snapped = BorderWidthStep.snapped(number)
        applyBorderWidth(snapped, id: id)
        borderWidthText = BorderWidthStep.label(snapped)
        isBorderWidthFocused = false
    }

    private func applyBorderWidth(
        _ value: Double,
        id: BorderRing.ID,
        edges targets: Set<PaddingEdge>? = nil
    ) {
        let percent = Percent(BorderWidthStep.snapped(value))
        session.edit { snapshot in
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

    private var borderColorView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        let hsb = ColorSpaceService.rgbToHsb(r: ring.color.red, g: ring.color.green, b: ring.color.blue)
        return AnyView(
            HStack(spacing: 16) {
                Text("顏色")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    session.edit { snapshot in
                        snapshot.document.layers.setColor(.white, on: id)
                    }
                } label: {
                    Circle().fill(Color.white).frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                Button {
                    session.edit { snapshot in
                        snapshot.document.layers.setColor(.black, on: id)
                    }
                } label: {
                    Circle().fill(Color.black).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                Button {
                    session.edit { snapshot in
                        snapshot.document.layers.setColor(RGBColor(red: 0.95, green: 0.92, blue: 0.88), on: id)
                    }
                } label: {
                    Circle().fill(Color(red: 0.95, green: 0.92, blue: 0.88)).frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                Button {
                    showingBorderColorPicker = true
                } label: {
                    Image(systemName: "eyedropper.halffull")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(
                            Color(red: ring.color.red, green: ring.color.green, blue: ring.color.blue),
                            in: Circle()
                        )
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("自訂邊框顏色")
                .sheet(isPresented: $showingBorderColorPicker) {
                    HSBColorPickerView(
                        hue: Binding(
                            get: { hsb.h },
                            set: { newH in
                                let cur = ColorSpaceService.rgbToHsb(
                                    r: session.displayedDocument.layers.border(id)?.color.red ?? 1,
                                    g: session.displayedDocument.layers.border(id)?.color.green ?? 1,
                                    b: session.displayedDocument.layers.border(id)?.color.blue ?? 1
                                )
                                let rgb = ColorSpaceService.hsbToRgb(h: newH, s: cur.s, b: cur.b)
                                session.edit { snapshot in
                                    snapshot.document.layers.setColor(RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b), on: id)
                                }
                            }
                        ),
                        saturation: Binding(
                            get: { hsb.s },
                            set: { newS in
                                let cur = ColorSpaceService.rgbToHsb(
                                    r: session.displayedDocument.layers.border(id)?.color.red ?? 1,
                                    g: session.displayedDocument.layers.border(id)?.color.green ?? 1,
                                    b: session.displayedDocument.layers.border(id)?.color.blue ?? 1
                                )
                                let rgb = ColorSpaceService.hsbToRgb(h: cur.h, s: newS, b: cur.b)
                                session.edit { snapshot in
                                    snapshot.document.layers.setColor(RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b), on: id)
                                }
                            }
                        ),
                        brightness: Binding(
                            get: { hsb.b },
                            set: { newB in
                                let cur = ColorSpaceService.rgbToHsb(
                                    r: session.displayedDocument.layers.border(id)?.color.red ?? 1,
                                    g: session.displayedDocument.layers.border(id)?.color.green ?? 1,
                                    b: session.displayedDocument.layers.border(id)?.color.blue ?? 1
                                )
                                let rgb = ColorSpaceService.hsbToRgb(h: cur.h, s: cur.s, b: newB)
                                session.edit { snapshot in
                                    snapshot.document.layers.setColor(RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b), on: id)
                                }
                            }
                        )
                    )
                    #if os(macOS)
                    .frame(minWidth: 400, minHeight: 420)
                    #endif
                }
            }
        )
    }

    private var borderOpacityView: some View {
        guard let id = currentBorderID, let ring = session.displayedDocument.layers.border(id) else {
            return AnyView(EmptyView())
        }
        return AnyView(
            VStack(spacing: 6) {
                HStack {
                    Text("不透明度")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(ring.opacity * 100))%")
                        .font(.footnote.monospacedDigit())
                }
                Slider(
                    value: Binding(
                        get: { ring.opacity },
                        set: { val in
                            session.edit { snapshot in
                                snapshot.document.layers.setOpacity(val, on: id)
                            }
                        }
                    ),
                    in: 0.05...1.0,
                    step: 0.05
                )
            }
        )
    }

    private var borderBackgroundView: some View {
        let bg = session.displayedDocument.background
        let hsb = ColorSpaceService.rgbToHsb(r: bg.color.red, g: bg.color.green, b: bg.color.blue)
        return VStack(spacing: 10) {
            HStack {
                Text("底色")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    session.edit { snapshot in
                        snapshot.document.background.color = .white
                    }
                } label: {
                    Circle().fill(Color.white).frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                Button {
                    session.edit { snapshot in
                        snapshot.document.background.color = .black
                    }
                } label: {
                    Circle().fill(Color.black).frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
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
                .buttonStyle(.plain)
                .accessibilityLabel("自訂底色")
                .sheet(isPresented: $showingBackgroundColorPicker) {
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
                                session.edit { snapshot in
                                    snapshot.document.background.color = RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b)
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
                                session.edit { snapshot in
                                    snapshot.document.background.color = RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b)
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
                                session.edit { snapshot in
                                    snapshot.document.background.color = RGBColor(red: rgb.r, green: rgb.g, blue: rgb.b)
                                }
                            }
                        )
                    )
                    #if os(macOS)
                    .frame(minWidth: 400, minHeight: 420)
                    #endif
                }
            }

            HStack {
                Text("毛玻璃半徑")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(bg.frostRadius?.value ?? 0))%")
                    .font(.footnote.monospacedDigit())
            }
            Slider(
                value: Binding(
                    get: { bg.frostRadius?.value ?? 0 },
                    set: { val in
                        session.edit { snapshot in
                            snapshot.document.background.frostRadius = val > 0 ? Percent(val) : nil
                        }
                    }
                ),
                in: 0...30,
                step: 1
            )
        }
    }

    // MARK: - 資訊調整 (E22, D4, D5)
    private var currentInfoSlot: InfoSlot? {
        target.resolvedInfoSlot(in: session.displayedDocument.layers.infos.keys)
    }

    private var infoSlotView: some View {
        guard let slot = currentInfoSlot else { return AnyView(EmptyView()) }
        let anchor = slot.placementAnchor
        let edge = slot.placementEdge
        return AnyView(
            VStack(spacing: 10) {
                Picker("範圍", selection: Binding(
                    get: { anchor },
                    set: { moveInfo(to: InfoSlot.placed($0, edge)) }
                )) {
                    Text("照片").tag(InfoPlacementAnchor.photo)
                    Text("邊框").tag(InfoPlacementAnchor.frame)
                }
                .pickerStyle(.segmented)

                Picker("邊", selection: Binding(
                    get: { edge },
                    set: { moveInfo(to: InfoSlot.placed(anchor, $0)) }
                )) {
                    Text("上").tag(InfoPlacementEdge.top)
                    Text("下").tag(InfoPlacementEdge.bottom)
                    Text("左").tag(InfoPlacementEdge.left)
                    Text("右").tag(InfoPlacementEdge.right)
                }
                .pickerStyle(.segmented)
            }
        )
    }

    private func moveInfo(to destination: InfoSlot) {
        guard let slot = currentInfoSlot else { return }
        guard let updated = session.moveInfo(from: slot, to: destination) else { return }
        onRetarget(updated)
    }

    private var infoSpacingView: some View {
        guard let slot = currentInfoSlot, let bar = session.displayedDocument.layers.infos[slot] else {
            return AnyView(EmptyView())
        }
        return AnyView(
            VStack(spacing: 6) {
                HStack {
                    Text("與邊界間距")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(bar.spacing.value))%")
                        .font(.footnote.monospacedDigit())
                }
                Slider(
                    value: Binding(
                        get: { bar.spacing.value },
                        set: { val in
                            session.edit { snapshot in
                                var updated = bar
                                updated.spacing = Percent(val)
                                snapshot.document.layers.setInfo(updated, at: slot)
                            }
                        }
                    ),
                    in: 0...20,
                    step: 1
                )
            }
        )
    }

    private var infoRegionsView: some View {
        guard let slot = currentInfoSlot, let bar = session.displayedDocument.layers.infos[slot] else {
            return AnyView(EmptyView())
        }
        let isVertical = (slot == .photoLeft || slot == .photoRight || slot == .frameLeft || slot == .frameRight)
        let filled = bar.regions.enumerated().filter { !$0.element.bricks.isEmpty }
        return AnyView(
            VStack(alignment: .leading, spacing: 10) {
                Text(isVertical ? "各段對齊：上／中／下" : "各段對齊：前／中／後")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if filled.isEmpty {
                    Text("先到「內容」加入元素。間隔會把一行分成最多三段。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filled, id: \.offset) { idx, region in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("第 \(idx + 1) 段・\(region.bricks.count) 項")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("對齊", selection: Binding(
                                get: { region.alignment },
                                set: { alignment in
                                    session.edit { snapshot in
                                        guard var updated = snapshot.document.layers.infos[slot],
                                              updated.regions.indices.contains(idx) else { return }
                                        updated.regions[idx].alignment = alignment
                                        snapshot.document.layers.setInfo(updated, at: slot)
                                    }
                                }
                            )) {
                                Text(isVertical ? "上" : "前").tag(InfoAlignment.leading)
                                Text("中").tag(InfoAlignment.center)
                                Text(isVertical ? "下" : "後").tag(InfoAlignment.trailing)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                }
            }
        )
    }

    // MARK: - 內容元素雙區模擬編輯器 (上方模擬區域 + 下方元素庫)
    @ViewBuilder
    private var infoContentView: some View {
        if let slot = currentInfoSlot {
            InfoBrickBoardView(session: session, slot: slot)
        }
    }

    private var infoRotationView: some View {
        Text("選左或右時，整段文字會轉 90°。橫向的上、下不會轉，這裡沒有另外的開關。")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var infoLensOverrideView: some View {
        // D4: 只覆寫鏡頭名與焦距，不改光圈
        let override = session.displayedDocument.lensOverride
        return VStack(spacing: 10) {
            Text("手動老鏡覆寫 (不改光圈)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField(
                "鏡頭名稱 (如 Noct-Nikkor 58mm f/1.2)",
                text: Binding(
                    get: { override?.lensName ?? "" },
                    set: { name in
                        session.edit { snapshot in
                            let fl = snapshot.document.lensOverride?.focalLengthMillimeters ?? 50.0
                            snapshot.document.lensOverride = LensOverride(lensName: name, focalLengthMillimeters: fl)
                        }
                    }
                )
            )
            .textFieldStyle(.roundedBorder)

            HStack {
                Text("焦距 (mm)")
                    .font(.footnote)
                Spacer()
                TextField(
                    "50",
                    value: Binding(
                        get: { override?.focalLengthMillimeters ?? 50.0 },
                        set: { val in
                            session.edit { snapshot in
                                let name = snapshot.document.lensOverride?.lensName ?? "Manual Lens"
                                snapshot.document.lensOverride = LensOverride(lensName: name, focalLengthMillimeters: val)
                            }
                        }
                    ),
                    format: .number
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            }
        }
    }

    private var infoSignatureView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("個性簽名")
                .font(.footnote)
                .foregroundStyle(.secondary)
            signatureInputRow
        }
        .onChange(of: signaturePickerItem) { _, item in
            guard let item else { return }
            Task { await importSignatureImage(item) }
        }
    }

    private var signatureInputRow: some View {
        HStack(spacing: 10) {
            TextField(
                "簽名文字",
                text: Binding(
                    get: { session.displayedDocument.signatureText },
                    set: { txt in
                        session.edit { snapshot in
                            snapshot.document.signatureText = txt
                        }
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.body)
            .focused($isSignatureFieldFocused)

            if let data = session.displayedDocument.signatureImagePNG,
               let image = SignatureImage.image(from: data) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 36, height: 28)
            }

            if session.displayedDocument.signatureImagePNG != nil {
                Button {
                    session.edit { snapshot in
                        snapshot.document.signatureImagePNG = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("移除簽名圖片")
            }

            PhotosPicker(selection: $signaturePickerItem, matching: .images) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 16, weight: .semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上傳透明簽名圖片")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
        )
    }

    private func importSignatureImage(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let png = SignatureImage.normalizedPNG(data) else { return }
        session.edit { snapshot in
            snapshot.document.signatureImagePNG = png
        }
    }

    private var infoWatermarkView: some View {
        Text("浮水印支援含透明度 (Alpha) 的 PNG 圖像")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // MARK: - 切割調整
    private var splitCountView: some View {
        let count = session.displayedDocument.layers.split?.count ?? 2
        return VStack(spacing: 8) {
            HStack {
                Text("切割張數")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(count) 張")
                    .font(.footnote.monospacedDigit())
            }
            Stepper("張數", value: Binding(
                get: { count },
                set: { val in
                    session.edit { snapshot in
                        let gap = snapshot.document.layers.split?.gap ?? .custom(Percent(0))
                        snapshot.document.layers.setSplit(SplitLayer(count: val, gap: gap))
                    }
                }
            ), in: SplitLayer.minimumCount...SplitLayer.maximumCount)
        }
    }

    private var splitGapView: some View {
        VStack(spacing: 8) {
            Text("切片間隙")
                .font(.footnote)
                .foregroundStyle(.secondary)
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button("IG 無縫") {
                        setSplitGap(.custom(Percent(0)))
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)

                    Button("Threads (6pt)") {
                        setSplitGap(.platform(.threads))
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
                HStack(spacing: 10) {
                    Button("X 瀏覽器") {
                        setSplitGap(.xCalibrated(.browser))
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)

                    Button("X iPhone App") {
                        setSplitGap(.xCalibrated(.iPhoneApp))
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
            }
        }
    }

    private func setSplitGap(_ gap: SplitGap) {
        session.edit { snapshot in
            let count = snapshot.document.layers.split?.count ?? 2
            snapshot.document.layers.setSplit(SplitLayer(count: count, gap: gap))
        }
    }
}

/// 彈性間距專屬圖示元件 (|←→|)
public struct SpacerIconBadge: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 2.5) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.85))
                .frame(width: 2, height: 11)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 8, weight: .bold))
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.85))
                .frame(width: 2, height: 11)
        }
    }
}
