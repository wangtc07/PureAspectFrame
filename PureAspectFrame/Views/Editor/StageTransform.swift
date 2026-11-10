import SwiftUI

/// 編輯器預覽區（畫布舞台與成品預覽）共用的縮放與位置。
/// 兩個畫面共用同一份，切換成品預覽時位置與縮放不會重置。
@Observable
public final class StageTransform {
    public init() {}
    public var scale: CGFloat = 1
    var baseScale: CGFloat = 1
    var offset: CGSize = .zero
    var baseOffset: CGSize = .zero
    /// 單指按住拖動中（用來把滑鼠換成抓取中的手）。
    var isPanning = false
    /// 最近一次算好的成品預覽（共用，重新打開成品預覽時先顯示它）。
    var outputImages: [CGImage] = []

    var isZoomed: Bool {
        scale > 1.02
    }

    func reset() {
        scale = 1
        baseScale = 1
        offset = .zero
        baseOffset = .zero
        isPanning = false
    }

    /// 兩指點按：目前是適合畫面就放大到 100%，已經放大就恢復。
    static func smartZoomTarget(current: CGFloat, actual: CGFloat) -> CGFloat {
        if current > 1.05 { return 1 }
        return actual > 1.05 ? actual : 2
    }

    /// 以游標位置（相對畫面中心）為錨點縮放時，游標下的內容點維持不動。
    static func offsetKeepingAnchor(
        anchor: CGSize,
        oldScale: CGFloat,
        newScale: CGFloat,
        offset: CGSize
    ) -> CGSize {
        let ratio = newScale / max(oldScale, 0.0001)
        return CGSize(
            width: anchor.width - ratio * (anchor.width - offset.width),
            height: anchor.height - ratio * (anchor.height - offset.height)
        )
    }
}

/// 觸控板雙指左右快速滑動 → 上一張／下一張。每次手勢只觸發一次，慣性滾動與縱向滑動不算。
struct TrackpadSwipeInterpreter {
    enum Direction: Equatable {
        case previous
        case next
    }

    static let triggerDistance: CGFloat = 40

    private var accumulatedX: CGFloat = 0
    private var accumulatedY: CGFloat = 0
    private var hasTriggered = false

    mutating func feed(
        deltaX: CGFloat,
        deltaY: CGFloat,
        began: Bool,
        ended: Bool,
        isMomentum: Bool
    ) -> Direction? {
        if began {
            accumulatedX = 0
            accumulatedY = 0
            hasTriggered = false
        }
        defer {
            if ended {
                accumulatedX = 0
                accumulatedY = 0
                hasTriggered = false
            }
        }
        guard !isMomentum, !hasTriggered else { return nil }
        accumulatedX += deltaX
        accumulatedY += deltaY
        guard abs(accumulatedX) >= Self.triggerDistance,
              abs(accumulatedX) > abs(accumulatedY) * 1.5 else { return nil }
        hasTriggered = true
        return accumulatedX > 0 ? .previous : .next
    }
}

/// 編輯選項數字欄位的解析：容許帶單位（%、張）、超出範圍自動夾回。
enum NumericFieldInput {
    private static let numberCharacters = Set("0123456789.-")

    static func parse(_ text: String, range: ClosedRange<Double>) -> Double? {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        let digits = String(normalized.filter { numberCharacters.contains($0) })
        guard !digits.isEmpty, let value = Double(digits) else { return nil }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    static func snap(_ value: Double, step: Double, range: ClosedRange<Double>) -> Double {
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        guard step > 0 else { return clamped }
        let stepped = (clamped / step).rounded() * step
        let stabilized = cleanFloat(stepped, step: step)
        return min(range.upperBound, max(range.lowerBound, stabilized))
    }

    static func steppedValue(
        currentValue: Double,
        step: Double,
        direction: Int,
        shiftPressed: Bool,
        range: ClosedRange<Double>
    ) -> Double {
        let safeStep = step > 0 ? step : 1
        let multiplier = shiftPressed ? 10.0 : 1.0
        let delta = Double(direction >= 0 ? 1 : -1) * safeStep * multiplier
        let next = currentValue + delta
        let clamped = min(range.upperBound, max(range.lowerBound, next))
        return cleanFloat(clamped, step: safeStep)
    }

    static func format(_ value: Double, step: Double) -> String {
        if step < 1 {
            let halfRounded = (value * 10).rounded() / 10
            if abs(halfRounded - halfRounded.rounded()) < 0.001 {
                return "\(Int(halfRounded.rounded()))"
            }
            return String(format: "%.1f", halfRounded)
        }
        return "\(Int(value.rounded()))"
    }

    static func numberPart(of valueText: String) -> String {
        String(valueText.filter { numberCharacters.contains($0) })
    }

    static func suffix(of valueText: String) -> String {
        String(valueText.filter { !numberCharacters.contains($0) })
            .trimmingCharacters(in: .whitespaces)
    }

    private static func cleanFloat(_ value: Double, step: Double) -> Double {
        if step >= 1, step.truncatingRemainder(dividingBy: 1) == 0 {
            return value.rounded()
        }
        return (value * 1000).rounded() / 1000
    }
}

/// 數值輸入框編輯狀態機：確保點開輸入框時可同時拖曳拉桿並即時同步，且結束時不會倒退為舊文字。
struct MacNumericEditState: Equatable {
    var text: String
    var hasPendingTypedEdit: Bool = false

    init(initialValueText: String) {
        self.text = NumericFieldInput.numberPart(of: initialValueText)
    }

    mutating func userEditedText(_ newText: String) {
        text = newText
        hasPendingTypedEdit = true
    }

    mutating func syncFromModel(_ valueText: String) {
        text = NumericFieldInput.numberPart(of: valueText)
        hasPendingTypedEdit = false
    }

    mutating func commitTypedValue(range: ClosedRange<Double>) -> Double? {
        guard hasPendingTypedEdit else { return nil }
        hasPendingTypedEdit = false
        return NumericFieldInput.parse(text, range: range)
    }

    mutating func cancelTypedEdit(modelValueText: String) {
        text = NumericFieldInput.numberPart(of: modelValueText)
        hasPendingTypedEdit = false
    }

    mutating func applyArrowStep(
        direction: Int,
        shiftPressed: Bool,
        step: Double,
        range: ClosedRange<Double>,
        fallbackValueText: String
    ) -> Double {
        let base = NumericFieldInput.parse(text, range: range)
            ?? NumericFieldInput.parse(fallbackValueText, range: range)
            ?? range.lowerBound
        let next = NumericFieldInput.steppedValue(
            currentValue: base,
            step: step,
            direction: direction,
            shiftPressed: shiftPressed,
            range: range
        )
        text = NumericFieldInput.format(next, step: step)
        hasPendingTypedEdit = false
        return next
    }
}

/// macOS 右側工具軌與按鈕樣式常數（滿寬無縫隙、實心不透明底色、未選取按鈕與背景同色）。
enum MacToolStripStyle {
    static let stripWidth: CGFloat = 48
    static let buttonSize: CGFloat = 36
    static let usesTranslucentBackground = false
    static let backgroundOpacity: Double = 1.0
    static let unselectedButtonBackgroundOpacity: Double = 0
    static let unselectedButtonStrokeOpacity: Double = 0
    static let hoveredButtonBackgroundOpacity: Double = 0.10
    static let hoveredButtonStrokeOpacity: Double = 0.14
    static let selectedButtonBackgroundOpacity: Double = 0.16
    static let selectedHoveredButtonBackgroundOpacity: Double = 0.24
    static let selectedButtonStrokeOpacity: Double = 0.65
    static let clipsCanvasPane = true
    static let appliesBackgroundToFullStripWidth = true

    static func buttonBackgroundOpacity(isSelected: Bool, isHovered: Bool) -> Double {
        if isSelected {
            return isHovered ? selectedHoveredButtonBackgroundOpacity : selectedButtonBackgroundOpacity
        }
        return isHovered ? hoveredButtonBackgroundOpacity : unselectedButtonBackgroundOpacity
    }

    static func buttonStrokeOpacity(isSelected: Bool, isHovered: Bool) -> Double {
        if isSelected {
            return selectedButtonStrokeOpacity
        }
        return isHovered ? hoveredButtonStrokeOpacity : unselectedButtonStrokeOpacity
    }
}

extension EditSession {
    /// 多張一起編輯時切到上一張／下一張（到頭就停住，不循環）。
    func selectAdjacentPhoto(_ delta: Int) {
        guard entries.count > 1 else { return }
        let current = entries.firstIndex { $0.id == selectedPhotoID } ?? 0
        let next = current + delta
        guard entries.indices.contains(next) else { return }
        selectedPhotoID = entries[next].id
    }
}
