import Foundation

public nonisolated enum InfoSlot: String, Codable, CaseIterable, Hashable, Sendable {
    case photoTop
    case photoBottom
    case photoLeft
    case photoRight
    case frameTop
    case frameBottom
    case frameLeft
    case frameRight

    public var placementAnchor: InfoPlacementAnchor {
        switch self {
        case .photoTop, .photoBottom, .photoLeft, .photoRight:
            return .photo
        case .frameTop, .frameBottom, .frameLeft, .frameRight:
            return .frame
        }
    }

    public var placementEdge: InfoPlacementEdge {
        switch self {
        case .photoTop, .frameTop: return .top
        case .photoBottom, .frameBottom: return .bottom
        case .photoLeft, .frameLeft: return .left
        case .photoRight, .frameRight: return .right
        }
    }

    public static func placed(_ anchor: InfoPlacementAnchor, _ edge: InfoPlacementEdge) -> InfoSlot {
        switch (anchor, edge) {
        case (.photo, .top): return .photoTop
        case (.photo, .bottom): return .photoBottom
        case (.photo, .left): return .photoLeft
        case (.photo, .right): return .photoRight
        case (.frame, .top): return .frameTop
        case (.frame, .bottom): return .frameBottom
        case (.frame, .left): return .frameLeft
        case (.frame, .right): return .frameRight
        }
    }

    /// 全體構圖順時針 90° 時，資訊欄位置跟著轉。
    public var rotated90Clockwise: InfoSlot {
        switch self {
        case .photoTop: return .photoRight
        case .photoRight: return .photoBottom
        case .photoBottom: return .photoLeft
        case .photoLeft: return .photoTop
        case .frameTop: return .frameRight
        case .frameRight: return .frameBottom
        case .frameBottom: return .frameLeft
        case .frameLeft: return .frameTop
        }
    }
}

public nonisolated enum InfoPlacementAnchor: String, Equatable, Hashable, Sendable {
    case photo
    case frame
}

public nonisolated enum InfoPlacementEdge: String, Equatable, Hashable, Sendable {
    case top
    case bottom
    case left
    case right
}

public nonisolated enum InfoAlignment: String, Codable, Equatable, Sendable {
    case leading
    case center
    case trailing
}

public nonisolated enum InfoBrick: Codable, Equatable, Hashable, Sendable {
    case fixedText(String)
    case signature
    case watermark
    case logo
    case camera
    case lens
    case focalLength
    case aperture
    case shutter
    case iso
    case parameters
    case date
    case spacer

    public var title: String {
        switch self {
        case .logo: return "品牌標誌"
        case .camera: return "相機機身"
        case .lens: return "鏡頭型號"
        case .focalLength: return "焦距"
        case .aperture: return "光圈"
        case .shutter: return "快門"
        case .iso: return "ISO"
        case .parameters: return "拍攝參數"
        case .date: return "拍攝日期"
        case .signature: return "自訂簽名"
        case .spacer: return "間隔"
        case .watermark: return "水印"
        case .fixedText(let text): return text
        }
    }

    public var isSpacer: Bool {
        if case .spacer = self { return true }
        return false
    }

    public func resolvedText(exif: ExifMetadata?, document: FrameDocument) -> String {
        switch self {
        case .fixedText(let text):
            return text
        case .signature:
            if document.signatureImagePNG != nil {
                return ""
            }
            return document.signatureText.isEmpty ? "PureAspect" : document.signatureText
        case .watermark:
            return "PureAspect"
        case .logo:
            let brand = exif?.detectedBrand ?? .unknown
            if brand != .unknown {
                return brand.rawValue
            }
            let cleanMake = exif?.make?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return cleanMake.isEmpty ? "CAMERA" : cleanMake
        case .camera:
            let cam = exif?.cameraDisplayString ?? ""
            return cam.isEmpty ? "Camera" : cam
        case .lens:
            if let overrideName = document.lensOverride?.lensName, !overrideName.isEmpty {
                return overrideName
            }
            let lens = exif?.lensDisplayString ?? ""
            return lens.isEmpty ? "Lens" : lens
        case .focalLength:
            if let overrideFocal = document.lensOverride?.focalLengthMillimeters, overrideFocal > 0 {
                return "\(Int(overrideFocal.rounded()))mm"
            }
            if let fl = exif?.focalLength {
                return "\(Int(fl.rounded()))mm"
            }
            return "50mm"
        case .aperture:
            if let fn = exif?.fNumber {
                if fn.truncatingRemainder(dividingBy: 1) == 0 {
                    return "f/\(Int(fn))"
                } else {
                    return String(format: "f/%.1f", fn)
                }
            }
            return "f/1.4"
        case .shutter:
            if let ss = exif?.shutterSpeed, !ss.isEmpty {
                return ss.hasSuffix("s") ? ss : "\(ss)s"
            }
            return "1/500s"
        case .iso:
            if let iso = exif?.iso {
                return "ISO \(iso)"
            }
            return "ISO 100"
        case .parameters:
            var parts: [String] = []
            if let overrideFocal = document.lensOverride?.focalLengthMillimeters, overrideFocal > 0 {
                parts.append("\(Int(overrideFocal.rounded()))mm")
            } else if let fl = exif?.focalLength {
                parts.append("\(Int(fl.rounded()))mm")
            }
            if let fn = exif?.fNumber {
                if fn.truncatingRemainder(dividingBy: 1) == 0 {
                    parts.append("f/\(Int(fn))")
                } else {
                    parts.append(String(format: "f/%.1f", fn))
                }
            }
            if let ss = exif?.shutterSpeed, !ss.isEmpty {
                parts.append(ss.hasSuffix("s") ? ss : "\(ss)s")
            }
            if let iso = exif?.iso {
                parts.append("ISO \(iso)")
            }
            if parts.isEmpty {
                return "50mm  f/1.4  1/500s  ISO 100"
            }
            return parts.joined(separator: "  ")
        case .date:
            if let date = exif?.dateTimeOriginal {
                let df = DateFormatter()
                df.dateFormat = "yyyy.MM.dd"
                return df.string(from: date)
            }
            return "2026.10.18"
        case .spacer:
            return ""
        }
    }
}

public nonisolated struct InfoRegion: Codable, Equatable, Sendable {
    public var alignment: InfoAlignment
    public var bricks: [InfoBrick]

    public init(alignment: InfoAlignment, bricks: [InfoBrick]) {
        self.alignment = alignment
        self.bricks = bricks
    }
}

public nonisolated struct InfoBar: Codable, Equatable, Sendable {
    public var spacing: Percent
    public var regions: [InfoRegion]
    /// 字高佔畫布短邊的比例。
    public var fontScale: Double

    public init(spacing: Percent, regions: [InfoRegion], fontScale: Double = 0.03) {
        self.spacing = spacing
        self.regions = Array(regions.prefix(3))
        self.fontScale = min(1, max(0, fontScale))
    }

    private enum CodingKeys: String, CodingKey {
        case spacing
        case regions
        case fontScale
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        spacing = try container.decode(Percent.self, forKey: .spacing)
        regions = Array((try container.decode([InfoRegion].self, forKey: .regions)).prefix(3))
        fontScale = min(1, max(0, try container.decodeIfPresent(Double.self, forKey: .fontScale) ?? 0.03))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(spacing, forKey: .spacing)
        try container.encode(regions, forKey: .regions)
        try container.encode(fontScale, forKey: .fontScale)
    }
}

public extension InfoBar {
    /// 從線性積木清單（含 .spacer）構建 InfoRegion 陣列（最多支援 3 個區塊）
    static func makeRegions(from linearBricks: [InfoBrick]) -> [InfoRegion] {
        var sections: [[InfoBrick]] = [[]]
        for brick in linearBricks {
            if case .spacer = brick {
                sections.append([])
            } else {
                sections[sections.count - 1].append(brick)
            }
        }
        let capped = Array(sections.prefix(3))
        if capped.count <= 1 {
            return [InfoRegion(alignment: .center, bricks: capped.first ?? [])]
        } else if capped.count == 2 {
            return [
                InfoRegion(alignment: .leading, bricks: capped[0]),
                InfoRegion(alignment: .trailing, bricks: capped[1])
            ]
        } else {
            return [
                InfoRegion(alignment: .leading, bricks: capped[0]),
                InfoRegion(alignment: .center, bricks: capped[1]),
                InfoRegion(alignment: .trailing, bricks: capped[2])
            ]
        }
    }

    /// 將 InfoRegion 還原為線性積木清單（包含 .spacer）
    var linearBricks: [InfoBrick] {
        if regions.isEmpty { return [] }
        if regions.count == 1 {
            return regions[0].bricks
        }
        var result: [InfoBrick] = []
        for (index, region) in regions.enumerated() {
            if index > 0 {
                result.append(.spacer)
            }
            result.append(contentsOf: region.bricks)
        }
        return result
    }
}
