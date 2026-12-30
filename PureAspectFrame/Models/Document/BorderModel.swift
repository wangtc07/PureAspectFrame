import CoreGraphics
import Foundation

public nonisolated struct Percent: Codable, Equatable, Sendable {
    public let value: Double

    public init(_ raw: Double) {
        value = min(50, max(0, raw))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(try container.decode(Double.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

public nonisolated struct EdgeValues<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var top: Value
    public var bottom: Value
    public var left: Value
    public var right: Value

    public init(top: Value, bottom: Value, left: Value, right: Value) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }

    public subscript(edge: PaddingEdge) -> Value {
        get {
            switch edge {
            case .top: return top
            case .bottom: return bottom
            case .left: return left
            case .right: return right
            }
        }
        set {
            switch edge {
            case .top: top = newValue
            case .bottom: bottom = newValue
            case .left: left = newValue
            case .right: right = newValue
            }
        }
    }

    /// 等距以最靠近相片的一邊為準，四邊都用這個厚度。
    public func equalizedToNearest() -> EdgeValues<Percent> where Value == Percent {
        let nearest = Percent(min(top.value, bottom.value, left.value, right.value))
        return EdgeValues(top: nearest, bottom: nearest, left: nearest, right: nearest)
    }

    /// 全體構圖順時針 90°：上←左、右←上、下←右、左←下。
    public var rotated90Clockwise: EdgeValues<Value> {
        EdgeValues(top: left, bottom: right, left: bottom, right: top)
    }
}

public nonisolated enum CanvasAspect: Equatable, Hashable, Sendable {
    case r1x1
    case r4x5
    case r3x2
    case r9x16
    case r3x4
    case polaroidMini
    case polaroidSquare
    case polaroidWide

    public var displayName: String {
        displayName(rotated: false)
    }

    public func displayName(rotated: Bool) -> String {
        switch self {
        case .r1x1: return "1:1"
        case .r4x5: return rotated ? "5:4" : "4:5"
        case .r3x2: return rotated ? "2:3" : "3:2"
        case .r9x16: return rotated ? "16:9" : "9:16"
        case .r3x4: return rotated ? "4:3" : "3:4"
        case .polaroidMini: return "Mini"
        case .polaroidSquare: return "Square"
        case .polaroidWide: return "Wide"
        }
    }

    /// 天然寬高比；`rotated` 時長寬對調。
    public func widthOverHeight(rotated: Bool = false) -> Double {
        let base: Double
        switch self {
        case .r1x1: base = 1
        case .r4x5: base = 4.0 / 5.0
        case .r3x2: base = 3.0 / 2.0
        case .r9x16: base = 9.0 / 16.0
        case .r3x4: base = 3.0 / 4.0
        case .polaroidMini: base = 54.0 / 86.0
        case .polaroidSquare: base = 72.0 / 86.0
        case .polaroidWide: base = 108.0 / 86.0
        }
        guard rotated, base > 0 else { return base }
        return 1 / base
    }

    public var canRotate: Bool {
        switch self {
        case .r1x1: return false
        default: return true
        }
    }

    public var isPolaroid: Bool {
        switch self {
        case .polaroidMini, .polaroidSquare, .polaroidWide: return true
        default: return false
        }
    }

    /// 實體片幅（mm）與相片窗位置。直式／橫式以片幅短邊為寬的常見擺法為準；旋轉後厚白邊跟著轉到右側。
    public var polaroidFilmMM: (width: Double, height: Double)? {
        switch self {
        case .polaroidMini: return (54, 86)
        case .polaroidSquare: return (72, 86)
        case .polaroidWide: return (108, 86)
        default: return nil
        }
    }

    /// 相片窗在片幅上的毫米矩形（原點左上）。
    public var polaroidImageMM: CGRect? {
        switch self {
        case .polaroidMini:
            // 46×62；左右各 4，上 6，下 18。左右比上方窄。
            return CGRect(x: 4, y: 6, width: 46, height: 62)
        case .polaroidSquare:
            // 62×62；左右各 5，上 6，下 18。三種片幅的畫面高都是 62、片幅高都是 86。
            return CGRect(x: 5, y: 6, width: 62, height: 62)
        case .polaroidWide:
            // 99×62；左右各 4.5，上 6，下 18。
            return CGRect(x: 4.5, y: 6, width: 99, height: 62)
        default:
            return nil
        }
    }

    /// 單位畫布（最長邊 = 1）上的固定相片窗。`rotated` 為順時針 90°。
    public func polaroidUnitDisplay(rotated: Bool = false) -> CGRect? {
        guard let film = polaroidFilmMM, let image = polaroidImageMM else { return nil }
        let filmW = rotated ? film.height : film.width
        let filmH = rotated ? film.width : film.height
        let imageMM: CGRect
        if rotated {
            // 順時針：(x, y, w, h) → (y, filmW_old - x - w, h, w)，此時舊片幅寬為 film.height
            imageMM = CGRect(
                x: image.minY,
                y: film.width - image.maxX,
                width: image.height,
                height: image.width
            )
        } else {
            imageMM = image
        }
        let scale = 1 / max(filmW, filmH)
        return CGRect(
            x: imageMM.minX * scale,
            y: imageMM.minY * scale,
            width: imageMM.width * scale,
            height: imageMM.height * scale
        )
    }
}

extension CanvasAspect: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "1:1":
            self = .r1x1
        case "4:5", "4:5 (IG)":
            self = .r4x5
        case "3:2":
            self = .r3x2
        case "9:16", "16:9", "9:16 (Story)":
            self = .r9x16
        case "3:4":
            self = .r3x4
        case "Mini (54×86)", "polaroid-mini":
            self = .polaroidMini
        case "Square (72×86)", "polaroid-square":
            self = .polaroidSquare
        case "Wide (108×86)", "polaroid-wide":
            self = .polaroidWide
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "未知的畫布比例 \(raw)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .r1x1: try container.encode("1:1")
        case .r4x5: try container.encode("4:5")
        case .r3x2: try container.encode("3:2")
        case .r9x16: try container.encode("9:16")
        case .r3x4: try container.encode("3:4")
        case .polaroidMini: try container.encode("polaroid-mini")
        case .polaroidSquare: try container.encode("polaroid-square")
        case .polaroidWide: try container.encode("polaroid-wide")
        }
    }
}

public nonisolated enum RatioRole: Codable, Equatable, Sendable {
    case drives
    case live(BorderRing.ID)
    case detached
}

public nonisolated struct RatioSizing: Codable, Equatable, Sendable {
    public var aspect: CanvasAspect
    public var minimum: EdgeValues<Percent>
    public var role: RatioRole
    /// 長寬對調（例如 3:2 → 2:3）。舊資料沒有此欄時視為 false。
    public var rotated: Bool
    /// 四邊使用同一厚度，並把相片在畫布內置中。厚度取四邊最小值。舊資料沒有此欄時視為逐邊。
    public var equalBorders: Bool

    public init(
        aspect: CanvasAspect,
        minimum: EdgeValues<Percent>,
        role: RatioRole,
        rotated: Bool = false,
        equalBorders: Bool = false
    ) {
        self.aspect = aspect
        self.minimum = minimum
        self.role = role
        self.rotated = rotated
        self.equalBorders = equalBorders
    }

    public var widthOverHeight: Double {
        aspect.widthOverHeight(rotated: rotated)
    }

    public func withEqualBorders(_ equal: Bool) -> RatioSizing {
        var copy = self
        copy.equalBorders = equal
        if equal {
            copy.minimum = minimum.equalizedToNearest()
        }
        return copy
    }

    public var polaroidUnitDisplay: CGRect? {
        aspect.polaroidUnitDisplay(rotated: rotated)
    }

    private enum CodingKeys: String, CodingKey {
        case aspect, minimum, role, rotated, equalBorders
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        aspect = try container.decode(CanvasAspect.self, forKey: .aspect)
        minimum = try container.decode(EdgeValues<Percent>.self, forKey: .minimum)
        role = try container.decode(RatioRole.self, forKey: .role)
        rotated = try container.decodeIfPresent(Bool.self, forKey: .rotated) ?? false
        equalBorders = try container.decodeIfPresent(Bool.self, forKey: .equalBorders) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(aspect, forKey: .aspect)
        try container.encode(minimum, forKey: .minimum)
        try container.encode(role, forKey: .role)
        try container.encode(rotated, forKey: .rotated)
        try container.encode(equalBorders, forKey: .equalBorders)
    }
}

public nonisolated enum BorderSizing: Codable, Equatable, Sendable {
    case equal(Percent)
    case perSide(EdgeValues<Percent>)
    case ratio(RatioSizing)

    public var isRatio: Bool {
        if case .ratio = self { return true }
        return false
    }

    /// 單一寬度滑桿：直接邊寬的四邊等距，或邊框比例裡的等距。
    public var usesEqualWidthSlider: Bool {
        switch self {
        case .equal:
            return true
        case .ratio(let sizing):
            return sizing.equalBorders
        case .perSide:
            return false
        }
    }

    /// 直接邊寬的等距沿用上邊。逐邊 (上 7、下 9、左 3、右 4) 因此得到 7。
    /// 邊框比例的等距改走 `equalizedToNearest()`，取最靠近相片的一邊。
    public func convertedToEqual() -> Percent {
        convertedToPerSide().top
    }

    public func convertedToPerSide() -> EdgeValues<Percent> {
        switch self {
        case .equal(let percent):
            return EdgeValues(top: percent, bottom: percent, left: percent, right: percent)
        case .perSide(let edges):
            return edges
        case .ratio(let sizing):
            return sizing.minimum
        }
    }

    public var ratioSizing: RatioSizing? {
        if case .ratio(let sizing) = self { return sizing }
        return nil
    }

    public var isDriving: Bool {
        ratioSizing?.role == .drives
    }

    func reach() -> Double {
        let edges = convertedToPerSide()
        return max(edges.top.value, edges.bottom.value, edges.left.value, edges.right.value)
    }
}

public nonisolated struct BorderRing: Codable, Equatable, Sendable, Identifiable {
    public nonisolated struct ID: Hashable, Codable, Sendable {
        public var rawValue: UUID

        public init(rawValue: UUID = UUID()) {
            self.rawValue = rawValue
        }
    }

    public var id: ID
    public var color: RGBColor
    public var opacity: Double
    public var sizing: BorderSizing

    public init(id: ID = ID(), color: RGBColor, opacity: Double = 1, sizing: BorderSizing) {
        self.id = id
        self.color = color
        self.opacity = min(1, max(0, opacity))
        self.sizing = sizing
    }
}
