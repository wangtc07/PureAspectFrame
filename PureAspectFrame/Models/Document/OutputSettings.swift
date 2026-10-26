import CoreGraphics
import Foundation

public nonisolated enum OutputSizeChoice: Codable, Equatable, Sendable {
    case snsHigh
    case custom(width: Int)
    case originalPhoto
}

public nonisolated struct FilmGrainSettings: Codable, Equatable, Sendable {
    public var isOn: Bool
    public var strength: Double
    public var size: Double
    /// 暗部造點有多明顯。0...100。
    public var shadow: Double
    /// 高光造點有多明顯。0...100。
    public var highlight: Double

    public init(isOn: Bool, strength: Double, size: Double, shadow: Double = 100, highlight: Double = 15) {
        self.isOn = isOn
        self.strength = min(100, max(0, strength))
        self.size = min(100, max(0, size))
        self.shadow = min(100, max(0, shadow))
        self.highlight = min(100, max(0, highlight))
    }

    public static let off = FilmGrainSettings(isOn: false, strength: 25, size: 30)

    private enum CodingKeys: String, CodingKey {
        case isOn, strength, size, shadow, highlight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isOn: try container.decode(Bool.self, forKey: .isOn),
            strength: try container.decode(Double.self, forKey: .strength),
            size: try container.decode(Double.self, forKey: .size),
            shadow: try container.decodeIfPresent(Double.self, forKey: .shadow) ?? 100,
            highlight: try container.decodeIfPresent(Double.self, forKey: .highlight) ?? 15
        )
    }
}

public nonisolated struct OutputFrame: Equatable, Sendable {
    public var canvas: CGSize
    public var photo: CGSize
}

public nonisolated struct OutputSettings: Codable, Equatable, Sendable {
    public static let smoothGrain = 0.2

    public var isAdded: Bool
    public var size: OutputSizeChoice
    public var retainedGrain: Double
    public var filmGrain: FilmGrainSettings

    public init(
        isAdded: Bool,
        size: OutputSizeChoice = .snsHigh,
        retainedGrain: Double = OutputSettings.smoothGrain,
        filmGrain: FilmGrainSettings = .off
    ) {
        self.isAdded = isAdded
        self.size = size
        self.retainedGrain = min(1, max(0, retainedGrain))
        self.filmGrain = filmGrain
    }

    public static let unset = OutputSettings(isAdded: false)

    public var effectiveSize: OutputSizeChoice {
        isAdded ? size : .snsHigh
    }

    public var effectiveRetainedGrain: Double {
        isAdded ? retainedGrain : Self.smoothGrain
    }

    public var effectiveFilmGrain: FilmGrainSettings {
        isAdded ? filmGrain : .off
    }

    public static func canvasSize(choice: OutputSizeChoice, widthOverHeight: Double) -> CGSize {
        let aspect = widthOverHeight > 0 ? widthOverHeight : 1
        switch choice {
        case .snsHigh:
            if abs(aspect - 1) < 1e-9 {
                return CGSize(width: 1080, height: 1080)
            }
            if aspect > 1 {
                return CGSize(width: 1920, height: CGFloat((1920 / aspect).rounded()))
            }
            return CGSize(width: 1080, height: CGFloat((1080 / aspect).rounded()))
        case .custom(let width):
            let safeWidth = max(1, width)
            return CGSize(width: CGFloat(safeWidth), height: CGFloat(max(1, (Double(safeWidth) / aspect).rounded())))
        case .originalPhoto:
            return .zero
        }
    }

    public static func linkedCanvas(width: Int?, height: Int?, widthOverHeight: Double) -> CGSize {
        let aspect = widthOverHeight > 0 ? widthOverHeight : 1
        if let width {
            return canvasSize(choice: .custom(width: width), widthOverHeight: aspect)
        }
        let safeHeight = max(1, height ?? 1)
        let linkedWidth = max(1, Int((Double(safeHeight) * aspect).rounded()))
        return CGSize(width: linkedWidth, height: safeHeight)
    }

    public static func framedPixels(
        canvas: CGSize,
        photoFraction: CGSize,
        sourcePhoto: CGSize,
        useSourcePhoto: Bool = false
    ) -> OutputFrame {
        let fractionW = min(1, max(0.01, photoFraction.width))
        let fractionH = min(1, max(0.01, photoFraction.height))
        if useSourcePhoto {
            let photo = CGSize(
                width: max(1, sourcePhoto.width),
                height: max(1, sourcePhoto.height)
            )
            return OutputFrame(
                canvas: CGSize(
                    width: (photo.width / fractionW).rounded(),
                    height: (photo.height / fractionH).rounded()
                ),
                photo: photo
            )
        }
        var photo = CGSize(
            width: (canvas.width * fractionW).rounded(),
            height: (canvas.height * fractionH).rounded()
        )
        let limitW = max(1, sourcePhoto.width)
        let limitH = max(1, sourcePhoto.height)
        let scale = min(1, limitW / max(photo.width, 1), limitH / max(photo.height, 1))
        photo = CGSize(width: (photo.width * scale).rounded(), height: (photo.height * scale).rounded())
        return OutputFrame(
            canvas: CGSize(
                width: (photo.width / fractionW).rounded(),
                height: (photo.height / fractionH).rounded()
            ),
            photo: photo
        )
    }
}
