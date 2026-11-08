import SwiftUI

private struct OutputControlsHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 編輯器底部導覽面板 (E18, E19, E22, §16.10, §16.11)
/// 四層結構：A 基礎控制、B 工具、C 工具選項、D 選項調整。C 與 D 同高。
public struct EditorBottomBar: View {
    @Bindable var session: EditSession
    @Binding var currentLevel: EditorBottomLevel
    @Namespace private var barNamespace
    @State private var outputCheckpoint: OutputSettings?
    /// 沒有膠片顆粒滑桿時，調整區上半部的高度。滑桿打開後卡片維持這個高度。
    @State private var outputControlsHeight: CGFloat = 0

    public init(session: EditSession, currentLevel: Binding<EditorBottomLevel>) {
        self.session = session
        self._currentLevel = currentLevel
    }

    public var body: some View {
        VStack(spacing: 0) {
            switch currentLevel {
            case .basic:
                levelABasicView
                    .accessibilityIdentifier("editor_level_basic")
            case .tools:
                levelBToolsView
                    .accessibilityIdentifier("editor_level_tools")
            case .output:
                outputSettingsView
                    .accessibilityIdentifier("editor_level_output")
            case .options(let target):
                levelCOptionsView(target: target)
                    .accessibilityIdentifier("editor_level_options")
            case .adjust(let target, let option):
                levelDAdjustView(target: target, option: option)
                    .accessibilityIdentifier("editor_level_adjust")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                )
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    // MARK: - A. 基礎控制
    private var levelABasicView: some View {
        VStack(spacing: 12) {
            // 選項列：比例、裁切、旋轉
            HStack(spacing: 32) {
                optionIconButton(
                    icon: "aspectratio",
                    label: "比例",
                    enabled: !session.displayedDocument.layers.isPolaroidCanvas
                ) {
                    if session.activeDraft == nil {
                        session.enter(.photo)
                    }
                    session.beginOption()
                    currentLevel = .adjust(.photo, .photoRatio)
                }

                optionIconButton(icon: "crop", label: "裁切") {
                    if session.activeDraft == nil {
                        session.enter(.photo)
                    }
                    session.beginOption()
                    currentLevel = .adjust(.photo, .photoCrop)
                }

                optionIconButton(icon: "rotate.right", label: "旋轉") {
                    if session.activeDraft == nil {
                        session.enter(.photo)
                    }
                    session.rotateComposition90Clockwise()
                }
            }
            .frame(height: 56)

            // 底部控制列：✕、工具、✓
            HStack {
                Button {
                    session.cancel()
                    currentLevel = .tools
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .liquidGlassCircle(size: 44, ink: .secondary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityIdentifier("editor_level_cancel")

                Spacer()

                Button {
                    // 基礎控制有未提交變更時先提交
                    session.commit()
                    currentLevel = .tools
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("工具")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .liquidGlassCapsule(height: 44, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityIdentifier("editor_open_tools")

                Spacer()

                Button {
                    session.commit()
                    currentLevel = .tools
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .liquidGlassCircle(size: 44, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityIdentifier("editor_level_commit")
            }
        }
    }

    // MARK: - B. 只有工具選項
    private var levelBToolsView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                optionIconButton(icon: "square.arrow.up", label: "導出") {
                    if outputCheckpoint == nil {
                        outputCheckpoint = session.displayedDocument.output
                    }
                    var output = session.displayedDocument.output
                    output.isAdded = true
                    session.setOutput(output)
                    currentLevel = .output
                }

                optionIconButton(icon: "square.inset.filled", label: "邊框") {
                    session.enter(.new(.border))
                    currentLevel = .options(.new(.border))
                }

                optionIconButton(icon: "info.circle", label: "資訊") {
                    session.enter(.new(.info()))
                    currentLevel = .options(.new(.info()))
                }

                optionIconButton(icon: "rectangle.split.2x1", label: "切割") {
                    session.enter(.new(.split))
                    currentLevel = .options(.new(.split))
                }
            }
            .frame(height: 64)
        }
    }

    private var outputSettingsView: some View {
        let grainOn = session.displayedDocument.output.filmGrain.isOn
        let showScroll = grainOn && outputControlsHeight > 1
        return VStack(spacing: 10) {
            // 高度以沒有滑桿的內容為準。滑桿只在這段裡面上下滑，卡片不再變高，預覽也就不會跟著縮小。
            ZStack(alignment: .top) {
                outputSettingsControls(filmSliders: false)
                    .opacity(showScroll ? 0 : 1)
                    .allowsHitTesting(!showScroll)
                    .accessibilityHidden(showScroll)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: OutputControlsHeightKey.self,
                                value: proxy.size.height
                            )
                        }
                    }

                if showScroll {
                    ScrollView(.vertical) {
                        outputSettingsControls(filmSliders: true)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                    .contentMargins(0, for: .scrollContent)
                    .frame(height: outputControlsHeight)
                }
            }

            outputConfirmRow
        }
        .onPreferenceChange(OutputControlsHeightKey.self) { height in
            guard height > 1, abs(height - outputControlsHeight) > 0.5 else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                outputControlsHeight = height
            }
        }
        .onAppear {
            if outputCheckpoint == nil {
                outputCheckpoint = session.displayedDocument.output
            }
        }
    }

    private func outputSettingsControls(filmSliders: Bool) -> some View {
        let output = session.displayedDocument.output
        let aspect = outputAspect
        return VStack(spacing: 10) {
            Picker("輸出尺寸", selection: sizeChoice) {
                Text("SNS 高畫質").tag(OutputSizeTag.snsHigh)
                Text("自訂大小").tag(OutputSizeTag.custom)
                Text("原圖輸出").tag(OutputSizeTag.original)
            }
            .pickerStyle(.segmented)

            if case .custom(let width) = output.size {
                let linked = OutputSettings.linkedCanvas(width: width, height: nil, widthOverHeight: aspect)
                HStack {
                    Text("寬 \(width)")
                    Spacer()
                    Text("高 \(Int(linked.height))")
                }
                .font(.footnote.monospacedDigit())
                Slider(
                    value: Binding(
                        get: { Double(width) },
                        set: { newValue in
                            updateOutput { $0.size = .custom(width: max(64, Int(newValue.rounded()))) }
                        }
                    ),
                    in: 64...4096
                )
            }

            HStack {
                Text("保留原顆粒")
                Spacer()
                Text("\(Int((output.retainedGrain * 100).rounded()))")
            }
            .font(.footnote)
            Slider(
                value: Binding(
                    get: { output.retainedGrain },
                    set: { newValue in updateOutput { $0.retainedGrain = newValue } }
                ),
                in: 0...1
            )

            Toggle("加上膠片顆粒", isOn: Binding(
                get: { output.filmGrain.isOn },
                set: { isOn in
                    updateOutput {
                        $0.filmGrain.isOn = isOn
                    }
                }
            ))
            .font(.footnote)

            if filmSliders, output.filmGrain.isOn {
                filmGrainSliders(output.filmGrain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func filmGrainSliders(_ grain: FilmGrainSettings) -> some View {
        VStack(spacing: 10) {
            filmGrainSlider("強度", value: grain.strength) { value in
                updateOutput { $0.filmGrain.strength = value }
            }
            filmGrainSlider("顆粒大小", value: grain.size) { value in
                updateOutput { $0.filmGrain.size = value }
            }
            filmGrainSlider("暗部", value: grain.shadow) { value in
                updateOutput { $0.filmGrain.shadow = value }
            }
            filmGrainSlider("高光", value: grain.highlight) { value in
                updateOutput { $0.filmGrain.highlight = value }
            }
        }
    }

    private func filmGrainSlider(
        _ title: String,
        value: Double,
        set: @escaping (Double) -> Void
    ) -> some View {
        HStack {
            Text(title)
            Slider(
                value: Binding(get: { value }, set: set),
                in: 0...100
            )
            Text("\(Int(value.rounded()))")
                .frame(width: 28)
        }
        .font(.footnote.monospacedDigit())
    }

    private var outputConfirmRow: some View {
        HStack {
            Button {
                if let outputCheckpoint {
                    session.setOutput(outputCheckpoint)
                }
                outputCheckpoint = nil
                currentLevel = .tools
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .liquidGlassCircle(size: 44, ink: .secondary)
            }
            .buttonStyle(.chromePressable)
            .accessibilityIdentifier("editor_level_cancel")

            Spacer()

            Text("導出")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                outputCheckpoint = nil
                currentLevel = .tools
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .liquidGlassCircle(size: 44, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .accessibilityIdentifier("editor_level_commit")
        }
    }

    private enum OutputSizeTag: Hashable {
        case snsHigh
        case custom
        case original
    }

    private var sizeChoice: Binding<OutputSizeTag> {
        Binding(
            get: {
                switch session.displayedDocument.output.size {
                case .snsHigh: return .snsHigh
                case .custom: return .custom
                case .originalPhoto: return .original
                }
            },
            set: { tag in
                updateOutput { output in
                    switch tag {
                    case .snsHigh:
                        output.size = .snsHigh
                    case .custom:
                        output.size = .custom(width: 1080)
                    case .original:
                        output.size = .originalPhoto
                    }
                }
            }
        )
    }

    private var outputAspect: Double {
        let scene = session.displayedScene
        guard scene.unitCanvas.height > 0 else { return 1 }
        return scene.unitCanvas.width / scene.unitCanvas.height
    }

    private func updateOutput(_ change: (inout OutputSettings) -> Void) {
        var output = session.displayedDocument.output
        output.isAdded = true
        change(&output)
        session.setOutput(output)
    }

    // MARK: - C. 工具選項列
    private func levelCOptionsView(target: ToolTarget) -> some View {
        VStack(spacing: 12) {
            // 工具選項列 (水平滾動)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(optionsForTarget(target), id: \.self) { opt in
                        let polaroid = session.displayedDocument.layers.isPolaroidCanvas
                        let isRatio = borderSizingIsRatio(for: target)
                        let locked = (polaroid && opt.isLockedByPolaroidCanvas)
                            || (isRatio && opt == .borderPerSideOrEqual)
                        optionIconButton(
                            icon: iconForOption(opt),
                            label: labelForOption(opt),
                            enabled: !locked
                        ) {
                            session.beginOption()
                            currentLevel = .adjust(target, opt)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 72)

            // 最底一列：左 ✕、中央名稱、右 ✓
            HStack {
                Button {
                    session.cancel()
                    currentLevel = .tools
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .liquidGlassCircle(size: 44, ink: .secondary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityIdentifier("editor_level_cancel")

                Spacer()

                Text(titleForTarget(target))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    session.commit()
                    currentLevel = .tools
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .liquidGlassCircle(size: 44, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityIdentifier("editor_level_commit")
            }
        }
        .frame(minHeight: 140)
    }

    // MARK: - D. 選項調整
    private func levelDAdjustView(target: ToolTarget, option: ActiveOption) -> some View {
        VStack(spacing: 8) {
            // 調整內容面板
            EditorOptionAdjustViews(session: session, target: target, option: option) { newTarget in
                currentLevel = .adjust(newTarget, option)
            }
                .frame(minHeight: 72)

            // 最底一列：左 ✕、右 ✓
            HStack {
                Button {
                    session.cancelOption()
                    if target == .photo {
                        currentLevel = .basic
                    } else {
                        currentLevel = .options(target)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .liquidGlassCircle(size: 44, ink: .secondary)
                }
                .buttonStyle(.chromePressable)

                Spacer()

                Button {
                    session.confirmOption()
                    if target == .photo {
                        currentLevel = .basic
                    } else {
                        currentLevel = .options(target)
                    }
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .liquidGlassCircle(size: 44, ink: .primary)
                }
                .buttonStyle(.chromePressable)
            }
        }
        .frame(minHeight: 140) // C 與 D 同高
    }

    // MARK: - 輔助函式
    private func optionIconButton(
        icon: String,
        label: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard enabled else { return }
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(enabled ? 0.06 : 0.03), in: Circle())
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(enabled ? .secondary : Color.secondary.opacity(0.45))
            }
            .opacity(enabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(enabled ? [] : .isStaticText)
    }

    private func titleForTarget(_ target: ToolTarget) -> String {
        switch target {
        case .photo:
            return "照片"
        case .new(let kind):
            switch kind {
            case .border: return "邊框"
            case .info: return "資訊"
            case .split: return "切割"
            }
        case .existing(let ref):
            switch ref {
            case .photo: return "照片"
            case .border: return "邊框"
            case .info: return "資訊"
            case .split: return "切割"
            }
        }
    }

    private func borderSizingIsRatio(for target: ToolTarget) -> Bool {
        let layers = session.displayedDocument.layers
        if case .existing(.border(let id)) = target {
            return layers.border(id)?.sizing.isRatio == true
        }
        return layers.borders.last?.sizing.isRatio == true
    }

    private func optionsForTarget(_ target: ToolTarget) -> [ActiveOption] {
        switch target {
        case .photo:
            return [.photoRatio, .photoCrop]
        case .new(let kind):
            switch kind {
            case .border:
                return [.borderSizingType, .borderPerSideOrEqual, .borderCanvasAspect, .borderWidth, .borderColor, .borderOpacity, .borderBackground]
            case .info:
                return [.infoSlot, .infoSpacing, .infoRegions, .infoContent, .infoRotation, .infoLensOverride, .infoSignature]
            case .split:
                return [.splitCount, .splitGap]
            }
        case .existing(let ref):
            switch ref {
            case .photo:
                return [.photoRatio, .photoCrop]
            case .border:
                return [.borderSizingType, .borderPerSideOrEqual, .borderCanvasAspect, .borderWidth, .borderColor, .borderOpacity, .borderBackground]
            case .info:
                return [.infoSlot, .infoSpacing, .infoRegions, .infoContent, .infoRotation, .infoLensOverride, .infoSignature]
            case .split:
                return [.splitCount, .splitGap]
            }
        }
    }

    private func iconForOption(_ option: ActiveOption) -> String {
        switch option {
        case .photoRatio: return "aspectratio"
        case .photoCrop: return "crop"
        case .borderSizingType: return "slider.horizontal.2"
        case .borderPerSideOrEqual: return "square.split.diagonal.2x2"
        case .borderCanvasAspect: return "rectangle.ratio.4.to.3"
        case .borderWidth: return "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left"
        case .borderColor: return "paintpalette"
        case .borderOpacity: return "circle.lefthalf.filled"
        case .borderBackground: return "sparkles"
        case .infoSlot: return "rectangle.portrait.and.arrow.forward"
        case .infoSpacing: return "arrow.up.and.down"
        case .infoRegions: return "text.alignleft"
        case .infoContent: return "square.grid.2x2"
        case .infoRotation: return "rotate.right"
        case .infoLensOverride: return "camera.metering.matrix"
        case .infoSignature: return "signature"
        case .infoWatermark: return "drop"
        case .splitCount: return "number"
        case .splitGap: return "pause"
        }
    }

    private func labelForOption(_ option: ActiveOption) -> String {
        switch option {
        case .photoRatio: return "比例"
        case .photoCrop: return "裁切"
        case .borderSizingType: return "方式"
        case .borderPerSideOrEqual: return "留白"
        case .borderCanvasAspect: return "畫布比例"
        case .borderWidth: return "寬度"
        case .borderColor: return "顏色"
        case .borderOpacity: return "透明度"
        case .borderBackground: return "底色"
        case .infoSlot: return "位置"
        case .infoSpacing: return "間距"
        case .infoRegions: return "區塊"
        case .infoContent: return "內容"
        case .infoRotation: return "旋轉"
        case .infoLensOverride: return "鏡頭"
        case .infoSignature: return "簽名"
        case .infoWatermark: return "水印"
        case .splitCount: return "張數"
        case .splitGap: return "間距"
        }
    }
}
