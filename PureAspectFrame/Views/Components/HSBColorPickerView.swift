import SwiftUI

/// 支援 HSB、RGB 與 Hex 雙向連動之色彩選擇器
public struct HSBColorPickerView: View {
    @Binding var hue: Double
    @Binding var saturation: Double
    @Binding var brightness: Double
    @Environment(\.dismiss) private var dismiss
    
    public enum ColorPickerMode: String, CaseIterable, Identifiable {
        case hsb = "HSB"
        case rgb = "RGB"
        public var id: String { rawValue }
    }
    
    @State private var colorMode: ColorPickerMode
    @State private var red: Double = 0.0
    @State private var green: Double = 0.0
    @State private var blue: Double = 0.0
    @State private var hexInput: String = "FFFFFF"
    @FocusState private var isHexFocused: Bool
    #if os(macOS)
    @State private var hexResignToken: Int = 0
    #endif
    
    public init(
        hue: Binding<Double>,
        saturation: Binding<Double>,
        brightness: Binding<Double>,
        initialMode: ColorPickerMode = .hsb
    ) {
        self._hue = hue
        self._saturation = saturation
        self._brightness = brightness
        self._colorMode = State(initialValue: initialMode)
    }
    
    public var body: some View {
        #if os(iOS)
        NavigationStack {
            pickerContent
                .navigationTitle("自訂顏色")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseToolbarButton(accessibilityLabel: "關閉") {
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.fraction(0.66), .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            syncRGBFromHSB()
        }
        #else
        VStack(spacing: 0) {
            ChromeSheetHeader(title: "自訂顏色") {
                dismiss()
            }

            Divider()

            pickerContent
        }
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .macDismissOnOutsideClick()
        .onAppear {
            syncRGBFromHSB()
        }
        #endif
    }

    private var pickerContent: some View {
        VStack(spacing: 16) {
                // MARK: - 1. 上方色彩預覽區塊（含右下角 Hex 輸入欄位）
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(hue: hue, saturation: saturation, brightness: brightness))
                        .frame(height: 96)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.18), radius: 8, x: 0, y: 3)
                    
                    // 右下角 Hex 輸入欄位
                    HStack(spacing: 4) {
                        Text("#")
                            .font(.system(.subheadline, design: .monospaced, weight: .bold))
                            .foregroundStyle(.secondary)
                        
                        TextField("FFFFFF", text: $hexInput)
                            .font(.system(.subheadline, design: .monospaced, weight: .bold))
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                            .autocorrectionDisabled()
                            .frame(width: 72)
                            .focused($isHexFocused)
                            .onChange(of: hexInput) { _, newValue in
                                handleHexInputChange(newValue)
                            }
                            .onSubmit {
                                commitHexInput()
                            }
                            .onChange(of: isHexFocused) { _, focused in
                                if !focused {
                                    commitHexInput()
                                }
                            }
                            #if os(iOS)
                            .toolbar {
                                ToolbarItemGroup(placement: .keyboard) {
                                    Spacer()
                                    Button {
                                        isHexFocused = false
                                        commitHexInput()
                                    } label: {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                    }
                                    .buttonStyle(.chromePressable)
                                    .accessibilityLabel("完成 Hex 輸入")
                                    .accessibilityIdentifier("keyboard_hex_checkmark_done")
                                }
                            }
                            #endif
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.35), lineWidth: 1)
                    )
                    #if os(macOS)
                    .macTextFieldInteraction(
                        isFocused: isHexFocused,
                        resignToken: hexResignToken,
                        onEnter: {
                            commitHexInput()
                            isHexFocused = false
                            hexResignToken += 1
                        },
                        onEscape: {
                            syncRGBFromHSB()
                            isHexFocused = false
                            hexResignToken += 1
                        },
                        onOutsideClick: {
                            commitHexInput()
                            isHexFocused = false
                        }
                    )
                    #endif
                    .padding(10)
                }
                
                // MARK: - 2. HSB / RGB 分頁切換器 (自訂無縫切換列＋Hover 效果)
                HStack(spacing: 0) {
                    ForEach(ColorPickerMode.allCases) { mode in
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                colorMode = mode
                                if mode == .rgb {
                                    syncRGBFromHSB()
                                } else {
                                    syncHSBFromRGB()
                                }
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(.subheadline.weight(colorMode == mode ? .semibold : .medium))
                                .foregroundStyle(colorMode == mode ? .primary : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                                .background {
                                    if colorMode == mode {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            #if canImport(UIKit)
                                            .fill(Color(.systemBackground))
                                            #else
                                            .fill(Color(nsColor: .windowBackgroundColor))
                                            #endif
                                            .shadow(color: Color.black.opacity(0.12), radius: 3, x: 0, y: 1)
                                    }
                                }
                        }
                        .buttonStyle(.chromePressable)
                        .accessibilityLabel("\(mode.rawValue) 模式")
                    }
                }
                .padding(3)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                
                // MARK: - 3. 滑桿控制區
                VStack(spacing: 14) {
                    if colorMode == .hsb {
                        hsbSlidersView
                    } else {
                        rgbSlidersView
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                )
                
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)
    }
    
    // MARK: - HSB 滑桿群組
    private var hsbSlidersView: some View {
        VStack(spacing: 14) {
            // 色相 (Hue 0 ~ 360°)
            HStack(spacing: 12) {
                Text("色相")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 44, alignment: .leading)
                
                GradientSlider(
                    value: $hue,
                    gradientColors: [
                        Color(hue: 0.0, saturation: 1.0, brightness: 1.0),
                        Color(hue: 0.167, saturation: 1.0, brightness: 1.0),
                        Color(hue: 0.333, saturation: 1.0, brightness: 1.0),
                        Color(hue: 0.5, saturation: 1.0, brightness: 1.0),
                        Color(hue: 0.667, saturation: 1.0, brightness: 1.0),
                        Color(hue: 0.833, saturation: 1.0, brightness: 1.0),
                        Color(hue: 1.0, saturation: 1.0, brightness: 1.0)
                    ],
                    onValueChanged: { _ in
                        syncRGBFromHSB()
                    }
                )
                
                SliderDirectValueInput(
                    value: $hue,
                    range: 0...360,
                    suffix: "°",
                    onCommit: {
                        syncRGBFromHSB()
                    }
                )
            }
            
            // 飽和度 (Saturation 0 ~ 100%)
            HStack(spacing: 12) {
                Text("飽和")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 44, alignment: .leading)
                
                GradientSlider(
                    value: $saturation,
                    gradientColors: [
                        Color(hue: hue, saturation: 0.0, brightness: max(brightness, 0.2)),
                        Color(hue: hue, saturation: 1.0, brightness: max(brightness, 0.2))
                    ],
                    onValueChanged: { _ in
                        syncRGBFromHSB()
                    }
                )
                
                SliderDirectValueInput(
                    value: $saturation,
                    range: 0...100,
                    suffix: "%",
                    onCommit: {
                        syncRGBFromHSB()
                    }
                )
            }
            
            // 亮度 (Brightness 0 ~ 100%)
            HStack(spacing: 12) {
                Text("亮度")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 44, alignment: .leading)
                
                GradientSlider(
                    value: $brightness,
                    gradientColors: [
                        Color(hue: hue, saturation: saturation, brightness: 0.0),
                        Color(hue: hue, saturation: saturation, brightness: 1.0)
                    ],
                    onValueChanged: { _ in
                        syncRGBFromHSB()
                    }
                )
                
                SliderDirectValueInput(
                    value: $brightness,
                    range: 0...100,
                    suffix: "%",
                    onCommit: {
                        syncRGBFromHSB()
                    }
                )
            }
        }
    }
    
    // MARK: - RGB 滑桿群組
    private var rgbSlidersView: some View {
        VStack(spacing: 14) {
            // 紅色 (Red 0 ~ 255)
            HStack(spacing: 12) {
                Text("紅")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 44, alignment: .leading)
                
                GradientSlider(
                    value: $red,
                    gradientColors: [
                        Color(red: 0.0, green: green, blue: blue),
                        Color(red: 1.0, green: green, blue: blue)
                    ],
                    onValueChanged: { _ in
                        syncHSBFromRGB()
                    }
                )
                
                SliderDirectValueInput(
                    value: $red,
                    range: 0...255,
                    suffix: "",
                    onCommit: {
                        syncHSBFromRGB()
                    }
                )
            }
            
            // 綠色 (Green 0 ~ 255)
            HStack(spacing: 12) {
                Text("綠")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 44, alignment: .leading)
                
                GradientSlider(
                    value: $green,
                    gradientColors: [
                        Color(red: red, green: 0.0, blue: blue),
                        Color(red: red, green: 1.0, blue: blue)
                    ],
                    onValueChanged: { _ in
                        syncHSBFromRGB()
                    }
                )
                
                SliderDirectValueInput(
                    value: $green,
                    range: 0...255,
                    suffix: "",
                    onCommit: {
                        syncHSBFromRGB()
                    }
                )
            }
            
            // 藍色 (Blue 0 ~ 255)
            HStack(spacing: 12) {
                Text("藍")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 44, alignment: .leading)
                
                GradientSlider(
                    value: $blue,
                    gradientColors: [
                        Color(red: red, green: green, blue: 0.0),
                        Color(red: red, green: green, blue: 1.0)
                    ],
                    onValueChanged: { _ in
                        syncHSBFromRGB()
                    }
                )
                
                SliderDirectValueInput(
                    value: $blue,
                    range: 0...255,
                    suffix: "",
                    onCommit: {
                        syncHSBFromRGB()
                    }
                )
            }
        }
    }
    
    // MARK: - 數值同步邏輯
    
    private func syncRGBFromHSB() {
        let rgb = ColorSpaceService.hsbToRgb(h: hue, s: saturation, b: brightness)
        self.red = rgb.r
        self.green = rgb.g
        self.blue = rgb.b
        if !isHexFocused {
            self.hexInput = ColorSpaceService.rgbToHex(r: rgb.r, g: rgb.g, b: rgb.b)
                .replacingOccurrences(of: "#", with: "")
        }
    }
    
    private func syncHSBFromRGB() {
        let hsb = ColorSpaceService.rgbToHsb(r: red, g: green, b: blue)
        if hsb.s > 0.01 {
            self.hue = hsb.h
        }
        self.saturation = hsb.s
        self.brightness = hsb.b
        if !isHexFocused {
            self.hexInput = ColorSpaceService.rgbToHex(r: red, g: green, b: blue)
                .replacingOccurrences(of: "#", with: "")
        }
    }
    
    private func handleHexInputChange(_ newValue: String) {
        var clean = newValue.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("#") {
            clean.removeFirst()
        }
        let filtered = clean.filter { "0123456789ABCDEF".contains($0) }
        let trimmed = String(filtered.prefix(6))
        if trimmed != hexInput {
            hexInput = trimmed
        }
        if trimmed.count == 6 {
            applyHex(trimmed)
        }
    }
    
    private func commitHexInput() {
        let padded = hexInput.padding(toLength: 6, withPad: "0", startingAt: 0)
        applyHex(padded)
        hexInput = padded
    }
    
    private func applyHex(_ hex: String) {
        guard let rgb = ColorSpaceService.hexToRgb("#" + hex) else { return }
        self.red = rgb.r
        self.green = rgb.g
        self.blue = rgb.b
        let hsb = ColorSpaceService.rgbToHsb(r: rgb.r, g: rgb.g, b: rgb.b)
        if hsb.s > 0.01 {
            self.hue = hsb.h
        }
        self.saturation = hsb.s
        self.brightness = hsb.b
    }
}

// MARK: - 漸層軌道自訂滑桿 (GradientSlider: 纖細優雅設計＋震動反饋手感)
public struct GradientSlider: View {
    @Binding var value: Double // 0.0 ... 1.0
    let gradientColors: [Color]
    var onValueChanged: ((Double) -> Void)? = nil
    
    @State private var lastHapticStep: Int = -1
    
    public init(value: Binding<Double>, gradientColors: [Color], onValueChanged: ((Double) -> Void)? = nil) {
        self._value = value
        self.gradientColors = gradientColors
        self.onValueChanged = onValueChanged
    }
    
    public var body: some View {
        GeometryReader { geo in
            let totalWidth = geo.size.width
            let thumbDiameter: CGFloat = 20
            let usableWidth = max(totalWidth - thumbDiameter, 1)
            let currentOffset = CGFloat(min(max(value, 0.0), 1.0)) * usableWidth
            
            ZStack(alignment: .leading) {
                // 纖細漸層軌道 (7pt 高度，洗鍊高級感)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: gradientColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 7)
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.4), lineWidth: 0.8)
                    )
                    .padding(.horizontal, thumbDiameter / 2)
                
                // 靈巧滑塊 (Thumb 20pt)
                Circle()
                    .fill(Color.white)
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .shadow(color: Color.black.opacity(0.2), radius: 2.5, x: 0, y: 1)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
                    )
                    .offset(x: currentOffset)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let rawX = gesture.location.x - (thumbDiameter / 2)
                        let clampedX = min(max(rawX, 0), usableWidth)
                        let newValue = Double(clampedX / usableWidth)
                        value = newValue
                        onValueChanged?(newValue)
                        
                        // 滑動震動手感 (Haptic feedback)
                        let currentStep = Int(newValue * 100)
                        if currentStep != lastHapticStep {
                            lastHapticStep = currentStep
                            #if canImport(UIKit)
                            UISelectionFeedbackGenerator().selectionChanged()
                            #endif
                        }
                    }
                    .onEnded { _ in
                        lastHapticStep = -1
                    }
            )
        }
        .frame(height: 26)
    }
}

// MARK: - 滑桿直接數值輸入組件 (SliderDirectValueInput: 支援鍵盤確認勾勾)
public struct SliderDirectValueInput: View {
    @Binding var value: Double // 0.0 ... 1.0
    let range: ClosedRange<Double> // 例如 0...360 或 0...100 或 0...255
    let suffix: String
    var onCommit: (() -> Void)? = nil
    
    @State private var text: String = ""
    @FocusState private var isFocused: Bool
    #if os(macOS)
    @State private var resignToken: Int = 0
    @State private var lastValueSetByTyping: Double? = nil
    #endif
    
    public init(
        value: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String,
        onCommit: (() -> Void)? = nil
    ) {
        self._value = value
        self.range = range
        self.suffix = suffix
        self.onCommit = onCommit
    }
    
    public var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .multilineTextAlignment(.trailing)
                .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                .focused($isFocused)
                .onChange(of: text) { _, newText in
                    handleTextChange(newText)
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused {
                        commitText()
                    }
                }
                .onSubmit {
                    commitText()
                }
                #if os(iOS)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button {
                            isFocused = false
                            commitText()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("完成輸入")
                        .accessibilityIdentifier("keyboard_slider_checkmark_done")
                    }
                }
                #endif
            
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    #if os(macOS)
                    .onTapGesture {
                        isFocused = true
                    }
                    #endif
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(width: 58, height: 30)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        #if os(macOS)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isFocused ? Color.accentColor.opacity(0.8) : Color.clear,
                    lineWidth: isFocused ? 1 : 0
                )
        )
        .macTextFieldInteraction(
            isFocused: isFocused,
            resignToken: resignToken,
            onArrowStep: { direction, shiftPressed in
                stepValue(direction: direction, shiftPressed: shiftPressed)
            },
            onEnter: {
                commitText()
                isFocused = false
                resignToken += 1
            },
            onEscape: {
                updateTextFromValue()
                isFocused = false
                resignToken += 1
            },
            onOutsideClick: {
                commitText()
                isFocused = false
            }
        )
        #endif
        .onAppear {
            updateTextFromValue()
        }
        .onChange(of: value) { _, newValue in
            #if os(macOS)
            if let typedValue = lastValueSetByTyping, abs(newValue - typedValue) < 1e-6 {
                lastValueSetByTyping = nil
                return
            }
            lastValueSetByTyping = nil
            updateTextFromValue()
            #else
            if !isFocused {
                updateTextFromValue()
            }
            #endif
        }
    }

    #if os(macOS)
    private func stepValue(direction: Int, shiftPressed: Bool) {
        let span = max(1e-6, range.upperBound - range.lowerBound)
        let currentDisplay = NumericFieldInput.parse(text, range: range)
            ?? (value * span + range.lowerBound).rounded()
        let next = NumericFieldInput.steppedValue(
            currentValue: currentDisplay,
            step: 1,
            direction: direction,
            shiftPressed: shiftPressed,
            range: range
        )
        let normalized = (next - range.lowerBound) / span
        lastValueSetByTyping = abs(value - normalized) >= 1e-9 ? normalized : nil
        value = normalized
        text = NumericFieldInput.format(next, step: 1)
        onCommit?()
    }
    #endif
    
    private func updateTextFromValue() {
        let displayVal = (value * (range.upperBound - range.lowerBound) + range.lowerBound).rounded()
        text = String(format: "%.0f", displayVal)
    }
    
    private func handleTextChange(_ newText: String) {
        guard isFocused else { return }
        let filtered = newText.filter { "0123456789".contains($0) }
        if filtered != newText {
            text = filtered
        }
        if let num = Double(filtered) {
            if num >= range.lowerBound && num <= range.upperBound {
                let normalized = (num - range.lowerBound) / (range.upperBound - range.lowerBound)
                #if os(macOS)
                lastValueSetByTyping = abs(value - normalized) >= 1e-9 ? normalized : nil
                #endif
                value = normalized
                onCommit?()
            }
        }
    }
    
    private func commitText() {
        if let num = Double(text) {
            let clamped = min(max(num, range.lowerBound), range.upperBound)
            value = (clamped - range.lowerBound) / (range.upperBound - range.lowerBound)
            updateTextFromValue()
            onCommit?()
        } else {
            updateTextFromValue()
        }
    }
}
