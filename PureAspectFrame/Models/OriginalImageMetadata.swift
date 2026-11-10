import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

/// 無損封存原始相片之完整 ImageIO 屬性字典（TIFF / EXIF / GPS / IPTC / Maker 等）與 XMP 中繼資料封包
public nonisolated struct OriginalImageMetadata: Codable, Equatable, Sendable {
    /// 二進位 PropertyList 格式序列化之 ImageIO 屬性字典
    public var imagePropertiesData: Data?
    /// 原始相片 XMP RDF/XML 資料（透過 CGImageMetadataCreateXMPData 取得）
    public var xmpData: Data?

    public init(imagePropertiesData: Data? = nil, xmpData: Data? = nil) {
        self.imagePropertiesData = imagePropertiesData
        self.xmpData = xmpData
    }

    /// 還原為 `[String: Any]` 屬性字典（每次呼叫皆回傳獨立副本）
    public var imageProperties: [String: Any]? {
        guard let data = imagePropertiesData, !data.isEmpty else { return nil }
        guard let decoded = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = decoded as? [String: Any] else {
            return nil
        }
        return dict
    }

    public func encodedJSONData() -> Data? {
        try? JSONEncoder().encode(self)
    }

    public static func decode(from data: Data?) -> OriginalImageMetadata? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(OriginalImageMetadata.self, from: data)
    }

    /// 將原始 ImageIO 屬性字典清理為可安全序列化且不含大型縮圖 / 過時像素容器資訊的格式
    public static func makeStorageArchive(from rawProperties: [String: Any]) -> Data? {
        var cleaned = rawProperties

        let transientTopKeys: [String] = [
            "ThumbnailImages",
            "JPEGInterchangeFormat",
            "JPEGInterchangeFormatLength",
            "PixelWidth",
            "PixelHeight",
            "Depth",
            "HasAlpha",
            "ColorModel",
            "ProfileName",
            "{JFIF}",
            "{PNG}",
            "{HEIF}"
        ]
        for key in transientTopKeys {
            cleaned.removeValue(forKey: key)
        }

        if var tiff = cleaned["{TIFF}"] as? [String: Any] {
            tiff.removeValue(forKey: "HasAlpha")
            tiff.removeValue(forKey: "ThumbnailImages")
            cleaned["{TIFF}"] = tiff
        }

        guard let sanitized = sanitizePropertyListDictionary(cleaned), !sanitized.isEmpty else {
            return nil
        }
        return try? PropertyListSerialization.data(fromPropertyList: sanitized, format: .binary, options: 0)
    }

    private static func sanitizePropertyListDictionary(_ dict: [String: Any]) -> [String: Any]? {
        var result: [String: Any] = [:]
        for (key, value) in dict {
            if let clean = sanitizePropertyListValue(value) {
                result[key] = clean
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func sanitizePropertyListValue(_ value: Any) -> Any? {
        switch value {
        case let str as String:
            return str
        case let num as NSNumber:
            return num
        case let date as Date:
            return date
        case let data as Data:
            return data
        case let dict as [String: Any]:
            return sanitizePropertyListDictionary(dict)
        case let array as [Any]:
            let cleaned = array.compactMap { sanitizePropertyListValue($0) }
            return cleaned
        default:
            return nil
        }
    }
}
