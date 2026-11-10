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
        let digits = String(text.filter { numberCharacters.contains($0) })
        guard !digits.isEmpty, let value = Double(digits) else { return nil }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    static func numberPart(of valueText: String) -> String {
        String(valueText.filter { numberCharacters.contains($0) })
    }

    static func suffix(of valueText: String) -> String {
        String(valueText.filter { !numberCharacters.contains($0) })
            .trimmingCharacters(in: .whitespaces)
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
