import Foundation

public nonisolated enum ImageRatio: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case original
    case r1x1
    case r4x5
    case r3x2
    case r16x9
    case r9x16

    public var canRotate: Bool {
        self != .r1x1
    }

    public func displayName(rotated: Bool = false) -> String {
        switch self {
        case .original: return "原圖"
        case .r1x1: return "1:1"
        case .r4x5: return rotated ? "5:4" : "4:5"
        case .r3x2: return rotated ? "2:3" : "3:2"
        case .r16x9: return rotated ? "9:16" : "16:9"
        case .r9x16: return rotated ? "16:9" : "9:16"
        }
    }

    public func widthOverHeight(photoAspect: Double, rotated: Bool = false) -> Double {
        let base: Double
        switch self {
        case .original:
            base = photoAspect
        case .r1x1:
            base = 1
        case .r4x5:
            base = 4.0 / 5.0
        case .r3x2:
            base = 3.0 / 2.0
        case .r16x9:
            base = 16.0 / 9.0
        case .r9x16:
            base = 9.0 / 16.0
        }
        guard rotated, base > 0 else { return base }
        return 1.0 / base
    }
}

public nonisolated struct PhotoLayer: Codable, Equatable, Sendable {
    public var imageRatio: ImageRatio
    /// 圖片比例直橫對調（與裁切旋轉相片不同）。
    public var ratioRotated: Bool
    public var cornerRadius: Percent

    public init(
        imageRatio: ImageRatio = .original,
        ratioRotated: Bool = false,
        cornerRadius: Percent = Percent(0)
    ) {
        self.imageRatio = imageRatio
        self.ratioRotated = ratioRotated
        self.cornerRadius = cornerRadius
    }

    enum CodingKeys: String, CodingKey {
        case imageRatio
        case ratioRotated
        case cornerRadius
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imageRatio = try container.decodeIfPresent(ImageRatio.self, forKey: .imageRatio) ?? .original
        ratioRotated = try container.decodeIfPresent(Bool.self, forKey: .ratioRotated) ?? false
        cornerRadius = try container.decodeIfPresent(Percent.self, forKey: .cornerRadius) ?? Percent(0)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(imageRatio, forKey: .imageRatio)
        try container.encode(ratioRotated, forKey: .ratioRotated)
        try container.encode(cornerRadius, forKey: .cornerRadius)
    }
}

public nonisolated struct CropTransform: Codable, Equatable, Sendable {
    public var scale: Double
    public var offsetX: Double
    public var offsetY: Double
    /// 裁切內相片內容順時針 90° 次數（0...3）。不改顯示窗／圖片比例直橫。
    public var quarterTurns: Int

    public init(scale: Double = 1, offsetX: Double = 0, offsetY: Double = 0, quarterTurns: Int = 0) {
        self.scale = min(5, max(1, scale))
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
    }

    public static let identity = CropTransform()

    private enum CodingKeys: String, CodingKey {
        case scale, offsetX, offsetY, quarterTurns
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scale = try container.decodeIfPresent(Double.self, forKey: .scale) ?? 1
        offsetX = try container.decodeIfPresent(Double.self, forKey: .offsetX) ?? 0
        offsetY = try container.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0
        quarterTurns = try container.decodeIfPresent(Int.self, forKey: .quarterTurns) ?? 0
        scale = min(5, max(1, scale))
        quarterTurns = ((quarterTurns % 4) + 4) % 4
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(scale, forKey: .scale)
        try container.encode(offsetX, forKey: .offsetX)
        try container.encode(offsetY, forKey: .offsetY)
        try container.encode(quarterTurns, forKey: .quarterTurns)
    }

    /// 裁切旋轉：內容再轉 90°，保留縮放並對應平移；顯示窗幾何不變。
    public func remappedAfterPhotoRotate90Clockwise() -> CropTransform {
        CropTransform(
            scale: scale,
            offsetX: -offsetY,
            offsetY: offsetX,
            quarterTurns: quarterTurns + 1
        )
    }

    /// 覆蓋用像素長寬比（奇數次旋轉時長寬對調）。
    public func orientedPixelAspect(nativeAspect: Double) -> Double {
        let aspect = nativeAspect > 0 ? nativeAspect : 1
        return quarterTurns % 2 == 1 ? 1.0 / aspect : aspect
    }
}

public nonisolated struct EditSnapshot: Equatable, Sendable {
    public var document: FrameDocument
    public var crops: [UUID: CropTransform]

    public init(document: FrameDocument = FrameDocument(), crops: [UUID: CropTransform] = [:]) {
        self.document = document
        self.crops = crops
    }

    public mutating func apply(template: FrameDocument) {
        document = template
    }
}
