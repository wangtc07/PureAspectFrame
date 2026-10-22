import Foundation
import CoreGraphics

public nonisolated enum LegacyV1 {
    public enum PaddingEdge: String, CaseIterable, Decodable, Sendable {
        case top = "上"
        case bottom = "下"
        case left = "左"
        case right = "右"
    }

    public enum MeasurementUnit: String, CaseIterable, Decodable, Sendable {
        case percent = "%"
        case pixel = "px"
    }

    public enum CanvasRatio: String, CaseIterable, Decodable, Sendable {
        case original = "原圖比例"
        case ig4x5 = "4:5 (IG)"
        case square1x1 = "1:1"
        case xhs3x4 = "3:4 (小紅書)"
        case story9x16 = "9:16 (Story)"
        case landscape16x9 = "16:9"
        case polaroidMini = "Mini (54×86)"
        case polaroidSquare = "Square (72×86)"
        case polaroidWide = "Wide (108×86)"

        public init?(rawValue: String) {
            switch rawValue {
            case "原圖比例", "original": self = .original
            case "4:5 (IG)", "5:4 (IG)", "4:5": self = .ig4x5
            case "1:1": self = .square1x1
            case "3:4 (小紅書)", "4:3 (小紅書)", "3:4": self = .xhs3x4
            case "9:16 (Story)", "16:9 (Story)", "9:16": self = .story9x16
            case "16:9": self = .landscape16x9
            case "Mini (54×86)", "Mini (86×54)", "polaroid-mini": self = .polaroidMini
            case "Square (72×86)", "Square (86×72)", "polaroid-square": self = .polaroidSquare
            case "Wide (108×86)", "Wide (86×108)", "polaroid-wide": self = .polaroidWide
            default: return nil
            }
        }
    }

    public enum InternalCropRatio: String, CaseIterable, Decodable, Sendable {
        case square1x1 = "1:1"
        case r4x5 = "4:5"
        case r3x2 = "3:2"
        case r16x9 = "16:9"
        case free = "自由"

        public init?(rawValue: String) {
            switch rawValue {
            case "1:1": self = .square1x1
            case "4:5": self = .r4x5
            case "3:2": self = .r3x2
            case "16:9": self = .r16x9
            case "自由", "free", "原圖比例", "original": self = .free
            default: return nil
            }
        }
    }

    public enum FooterItemType: String, CaseIterable, Decodable, Sendable {
        case logo = "品牌標誌"
        case camera = "相機機身"
        case lens = "鏡頭型號"
        case parameters = "拍攝參數"
        case date = "拍攝日期"
        case customText = "自訂簽名"
        case spacer = "間距調整"
    }

    public enum SplitPlatformPreset: String, CaseIterable, Decodable, Sendable {
        case custom = "自訂"
        case igCarousel = "IG 輪播 (無縫 0px)"
        case threads = "Threads (4px)"
        case xTwitter = "X / Twitter (8px)"

        public init?(rawValue: String) {
            switch rawValue {
            case "自訂", "custom": self = .custom
            case "IG 輪播 (無縫 0px)", "igCarousel", "instagram": self = .igCarousel
            case "Threads (4px)", "threads": self = .threads
            case "X / Twitter (8px)", "xTwitter", "x": self = .xTwitter
            default: return nil
            }
        }
    }

    public struct BorderSettings: Decodable, Sendable {
        public var unit: MeasurementUnit = .percent
        public var paddingTop: Double = 20
        public var paddingBottom: Double = 20
        public var paddingLeft: Double = 20
        public var paddingRight: Double = 20
        public var isLinkedActive: Bool = false
        public var linkGroups: [Set<PaddingEdge>] = []
        public var cornerRadius: Double = 0
        public var cornerRadiusUnit: MeasurementUnit = .percent

        public init() {}

        private enum CodingKeys: String, CodingKey {
            case unit, paddingTop, paddingBottom, paddingLeft, paddingRight
            case isLinkedActive, linkGroups, cornerRadius, cornerRadiusUnit
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            unit = try c.decodeIfPresent(MeasurementUnit.self, forKey: .unit) ?? .percent
            paddingTop = try c.decodeIfPresent(Double.self, forKey: .paddingTop) ?? 20
            paddingBottom = try c.decodeIfPresent(Double.self, forKey: .paddingBottom) ?? 20
            paddingLeft = try c.decodeIfPresent(Double.self, forKey: .paddingLeft) ?? 20
            paddingRight = try c.decodeIfPresent(Double.self, forKey: .paddingRight) ?? 20
            isLinkedActive = try c.decodeIfPresent(Bool.self, forKey: .isLinkedActive) ?? false
            linkGroups = try c.decodeIfPresent([Set<PaddingEdge>].self, forKey: .linkGroups) ?? []
            cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0
            cornerRadiusUnit = try c.decodeIfPresent(MeasurementUnit.self, forKey: .cornerRadiusUnit) ?? .percent
        }
    }

    public enum BackgroundMode: Decodable, Sendable {
        case white
        case black
        case customHSB(hue: Double, saturation: Double, brightness: Double)
        case frostedGlass(blurRadius: Double)

        private enum CodingKeys: String, CodingKey {
            case white
            case black
            case customHSB
            case frostedGlass
        }

        private struct CustomHSBPayload: Decodable {
            var hue: Double
            var saturation: Double
            var brightness: Double
        }

        private struct FrostedGlassPayload: Decodable {
            var blurRadius: Double
        }

        public init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer(), let str = try? single.decode(String.self) {
                switch str {
                case "white": self = .white
                case "black": self = .black
                default: self = .white
                }
                return
            }

            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.white) {
                self = .white
            } else if container.contains(.black) {
                self = .black
            } else if let hsb = try? container.decode(CustomHSBPayload.self, forKey: .customHSB) {
                self = .customHSB(hue: hsb.hue, saturation: hsb.saturation, brightness: hsb.brightness)
            } else if let frost = try? container.decode(FrostedGlassPayload.self, forKey: .frostedGlass) {
                self = .frostedGlass(blurRadius: frost.blurRadius)
            } else {
                self = .white
            }
        }
    }

    public struct FooterSettings: Decodable, Sendable {
        public var isEnabled: Bool = true
        public var activeItems: [FooterItemType] = [.logo, .camera, .spacer, .lens, .parameters]
        public var customText: String = "Shot on PureAspect"
        public var fontSizeScale: Double = 0.018
        public var textColorHex: String = "#8E8E93"

        public init() {}

        private enum CodingKeys: String, CodingKey {
            case isEnabled, activeItems, customText, fontSizeScale, textColorHex
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
            activeItems = try c.decodeIfPresent([FooterItemType].self, forKey: .activeItems) ?? [.logo, .camera, .spacer, .lens, .parameters]
            customText = try c.decodeIfPresent(String.self, forKey: .customText) ?? "Shot on PureAspect"
            fontSizeScale = try c.decodeIfPresent(Double.self, forKey: .fontSizeScale) ?? 0.018
            textColorHex = try c.decodeIfPresent(String.self, forKey: .textColorHex) ?? "#8E8E93"
        }

        public var layoutSections: [[FooterItemType]] {
            var sections: [[FooterItemType]] = [[]]
            for item in activeItems {
                if item == .spacer {
                    sections.append([])
                } else {
                    sections[sections.count - 1].append(item)
                }
            }
            return sections
        }
    }

    public struct SplitSettings: Decodable, Sendable {
        public var isEnabled: Bool = false
        public var splitCount: Int = 2
        public var gapPx: Double = 0
        public var preset: SplitPlatformPreset = .custom

        public init() {}

        private enum CodingKeys: String, CodingKey {
            case isEnabled, splitCount, gapPx, preset
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
            splitCount = try c.decodeIfPresent(Int.self, forKey: .splitCount) ?? 2
            gapPx = try c.decodeIfPresent(Double.self, forKey: .gapPx) ?? 0
            preset = try c.decodeIfPresent(SplitPlatformPreset.self, forKey: .preset) ?? .custom
        }
    }

    private struct LegacyPayload: Decodable {
        var canvasRatio: CanvasRatio?
        var canvasRatioRaw: String?
        var internalRatio: InternalCropRatio?
        var internalRatioRaw: String?
        var isZeroCrop: Bool?
        var borderSettings: BorderSettings?
        var borderSettingsJSON: String?
        var backgroundMode: BackgroundMode?
        var backgroundModeJSON: String?
        var footerSettings: FooterSettings?
        var footerSettingsJSON: String?
        var splitSettings: SplitSettings?
        var splitSettingsJSON: String?

        // Flat fallback fields
        var unit: MeasurementUnit?
        var paddingTop: Double?
        var paddingBottom: Double?
        var paddingLeft: Double?
        var paddingRight: Double?
        var cornerRadius: Double?
        var cornerRadiusUnit: MeasurementUnit?
        var gapPx: Double?

        func resolvedCanvasRatio() -> CanvasRatio {
            if let canvasRatio { return canvasRatio }
            if let canvasRatioRaw, let ratio = CanvasRatio(rawValue: canvasRatioRaw) { return ratio }
            return .original
        }

        func resolvedInternalRatio() -> InternalCropRatio {
            if let internalRatio { return internalRatio }
            if let internalRatioRaw, let ratio = InternalCropRatio(rawValue: internalRatioRaw) { return ratio }
            return .free
        }

        func resolvedBorderSettings() -> BorderSettings {
            if let borderSettings { return borderSettings }
            if let json = borderSettingsJSON, let data = json.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(BorderSettings.self, from: data) {
                return decoded
            }
            var b = BorderSettings()
            if let unit { b.unit = unit }
            if let paddingTop { b.paddingTop = paddingTop }
            if let paddingBottom { b.paddingBottom = paddingBottom }
            if let paddingLeft { b.paddingLeft = paddingLeft }
            if let paddingRight { b.paddingRight = paddingRight }
            if let cornerRadius { b.cornerRadius = cornerRadius }
            if let cornerRadiusUnit { b.cornerRadiusUnit = cornerRadiusUnit }
            return b
        }

        func resolvedBackgroundMode() -> BackgroundMode {
            if let backgroundMode { return backgroundMode }
            if let json = backgroundModeJSON, let data = json.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(BackgroundMode.self, from: data) {
                return decoded
            }
            return .white
        }

        func resolvedFooterSettings() -> FooterSettings {
            if let footerSettings { return footerSettings }
            if let json = footerSettingsJSON, let data = json.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(FooterSettings.self, from: data) {
                return decoded
            }
            return FooterSettings()
        }

        func resolvedSplitSettings() -> SplitSettings {
            if let splitSettings { return splitSettings }
            if let json = splitSettingsJSON, let data = json.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(SplitSettings.self, from: data) {
                return decoded
            }
            var s = SplitSettings()
            if let gapPx { s.gapPx = gapPx }
            return s
        }
    }

    public static func migrate(_ data: Data, imagePixelSize: CGSize? = nil) throws -> (document: FrameDocument, crop: CropTransform) {
        let payload: LegacyPayload
        if data.isEmpty || (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] == nil {
            payload = LegacyPayload()
        } else {
            payload = try JSONDecoder().decode(LegacyPayload.self, from: data)
        }

        let border = payload.resolvedBorderSettings()
        let background = payload.resolvedBackgroundMode()
        let footer = payload.resolvedFooterSettings()
        let split = payload.resolvedSplitSettings()
        let canvasRatio = payload.resolvedCanvasRatio()
        let internalRatio = payload.resolvedInternalRatio()
        let isZeroCrop = payload.isZeroCrop ?? false

        let longEdge: Double = {
            if let size = imagePixelSize, size.width > 0, size.height > 0 {
                return max(Double(size.width), Double(size.height))
            }
            return 1080.0
        }()

        let topPct: Percent
        let bottomPct: Percent
        let leftPct: Percent
        let rightPct: Percent

        if border.unit == .pixel {
            topPct = Percent(border.paddingTop / longEdge * 100.0)
            bottomPct = Percent(border.paddingBottom / longEdge * 100.0)
            leftPct = Percent(border.paddingLeft / longEdge * 100.0)
            rightPct = Percent(border.paddingRight / longEdge * 100.0)
        } else {
            topPct = Percent(border.paddingTop)
            bottomPct = Percent(border.paddingBottom)
            leftPct = Percent(border.paddingLeft)
            rightPct = Percent(border.paddingRight)
        }

        let isFourEqual = (topPct == bottomPct && topPct == leftPct && topPct == rightPct)

        let ringColor: RGBColor
        let backgroundSpec: BackgroundSpec

        switch background {
        case .white:
            ringColor = .white
            backgroundSpec = .white
        case .black:
            ringColor = .black
            backgroundSpec = BackgroundSpec(color: .black)
        case let .customHSB(h, s, b):
            let rgb = hsbToRGB(h: h, s: s, b: b)
            ringColor = rgb
            backgroundSpec = BackgroundSpec(color: rgb)
        case let .frostedGlass(radius):
            ringColor = .white
            backgroundSpec = BackgroundSpec(color: .white, frostRadius: Percent(radius))
        }

        let sizing: BorderSizing
        if canvasRatio != .original, let aspect = canvasAspect(from: canvasRatio) {
            let minimum = EdgeValues(top: topPct, bottom: bottomPct, left: leftPct, right: rightPct)
            sizing = .ratio(RatioSizing(aspect: aspect, minimum: minimum, role: .drives))
        } else {
            if isFourEqual {
                sizing = .equal(topPct)
            } else {
                sizing = .perSide(EdgeValues(top: topPct, bottom: bottomPct, left: leftPct, right: rightPct))
            }
        }

        var stack = LayerStack()
        try stack.addBorder(color: ringColor, opacity: 1.0, sizing: sizing)

        let photoRadius: Percent = {
            if border.cornerRadiusUnit == .pixel {
                return Percent(border.cornerRadius / longEdge * 100.0)
            } else {
                return Percent(border.cornerRadius)
            }
        }()

        let (imageRatio, crop): (ImageRatio, CropTransform) = {
            if isZeroCrop {
                return (.original, .identity)
            }
            switch internalRatio {
            case .square1x1:
                return (.r1x1, .identity)
            case .r4x5:
                return (.r4x5, .identity)
            case .r3x2:
                return (.r3x2, .identity)
            case .r16x9:
                return (.r16x9, .identity)
            case .free:
                return (.original, .identity)
            }
        }()

        stack.photo = PhotoLayer(imageRatio: imageRatio, cornerRadius: photoRadius)

        var signatureText = ""
        if footer.isEnabled {
            signatureText = footer.customText
            let rawSections = footer.layoutSections
            let sections: [[FooterItemType]]
            if rawSections.count > 3 {
                var firstThree = Array(rawSections.prefix(2))
                let mergedTail = rawSections.dropFirst(2).flatMap { $0 }
                firstThree.append(mergedTail)
                sections = firstThree
            } else {
                sections = rawSections
            }

            var regions: [InfoRegion] = []
            if sections.count == 1 {
                regions.append(InfoRegion(alignment: .center, bricks: makeBricks(sections[0])))
            } else if sections.count == 2 {
                regions.append(InfoRegion(alignment: .leading, bricks: makeBricks(sections[0])))
                regions.append(InfoRegion(alignment: .trailing, bricks: makeBricks(sections[1])))
            } else if sections.count >= 3 {
                regions.append(InfoRegion(alignment: .leading, bricks: makeBricks(sections[0])))
                regions.append(InfoRegion(alignment: .center, bricks: makeBricks(sections[1])))
                regions.append(InfoRegion(alignment: .trailing, bricks: makeBricks(sections[2])))
            }

            let infoBar = InfoBar(spacing: Percent(0), regions: regions, fontScale: footer.fontSizeScale)
            stack.setInfo(infoBar, at: .frameBottom)
        }

        if split.isEnabled {
            let gap: SplitGap
            switch split.preset {
            case .igCarousel:
                gap = .platform(.instagram)
            case .threads:
                gap = .platform(.threads)
            case .xTwitter:
                gap = .platform(.x)
            case .custom:
                let gapPct = Percent(split.gapPx / longEdge * 100.0)
                gap = .custom(gapPct)
            }
            stack.setSplit(SplitLayer(count: split.splitCount, gap: gap))
        }

        let document = FrameDocument(
            layers: stack,
            background: backgroundSpec,
            signatureText: signatureText
        )
        return (document: document, crop: crop)
    }

    private static func canvasAspect(from ratio: CanvasRatio) -> CanvasAspect? {
        switch ratio {
        case .original: return nil
        case .ig4x5: return .r4x5
        case .square1x1: return .r1x1
        case .xhs3x4: return .r3x4
        case .story9x16, .landscape16x9: return .r9x16
        case .polaroidMini: return .polaroidMini
        case .polaroidSquare: return .polaroidSquare
        case .polaroidWide: return .polaroidWide
        }
    }

    private static func makeBricks(_ items: [FooterItemType]) -> [InfoBrick] {
        items.map { item in
            switch item {
            case .logo: return .watermark
            case .customText: return .signature
            case .camera, .lens, .parameters, .date, .spacer:
                return .fixedText(item.rawValue)
            }
        }
    }

    private static func hsbToRGB(h: Double, s: Double, b: Double) -> RGBColor {
        let c = b * s
        let x = c * (1.0 - abs((h * 6.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = b - c
        let sector = Int((h * 6.0).truncatingRemainder(dividingBy: 6.0))
        let (r1, g1, b1): (Double, Double, Double) = {
            switch sector {
            case 0: return (c, x, 0)
            case 1: return (x, c, 0)
            case 2: return (0, c, x)
            case 3: return (0, x, c)
            case 4: return (x, 0, c)
            default: return (c, 0, x)
            }
        }()
        return RGBColor(red: r1 + m, green: g1 + m, blue: b1 + m)
    }
}
