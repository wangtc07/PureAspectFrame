import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 針對歷史作品放大預覽的高性能解碼圖片快取 (Decoded Image Cache for Smooth 120fps Interaction)
/// 避免在手勢拖曳、縮放與滑動換頁期間重複在主線程解碼高解析度 JPEG
public enum ArtworkPreviewImageCache: @unchecked Sendable {
    private static let cache: NSCache<NSUUID, PlatformImage> = {
        let c = NSCache<NSUUID, PlatformImage>()
        c.countLimit = 48
        return c
    }()

    private static let dataCache: NSCache<NSNumber, PlatformImage> = {
        let c = NSCache<NSNumber, PlatformImage>()
        c.countLimit = 48
        return c
    }()

    public static func image(for id: UUID) -> PlatformImage? {
        cache.object(forKey: id as NSUUID)
    }

    public static func store(_ image: PlatformImage, for id: UUID) {
        cache.setObject(image, forKey: id as NSUUID)
    }

    public static func image(for data: Data) -> PlatformImage? {
        var hasher = Hasher()
        hasher.combine(data.count)
        if data.count <= 256 {
            hasher.combine(data)
        } else {
            hasher.combine(data.prefix(128))
            hasher.combine(data.suffix(128))
        }
        let key = NSNumber(value: hasher.finalize())
        if let cached = dataCache.object(forKey: key) {
            return cached
        }
        guard let decoded = PlatformImage(data: data) else { return nil }
        dataCache.setObject(decoded, forKey: key)
        return decoded
    }

    public static func clear() {
        cache.removeAllObjects()
        dataCache.removeAllObjects()
    }
}
