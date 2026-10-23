import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 簽名圖保留透明圖層，存成 PNG。
public nonisolated enum SignatureImage {
    public static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// 解碼後再存成 PNG，避免相簿轉檔把透明清掉。
    public static func normalizedPNG(_ data: Data) -> Data? {
        guard let image = image(from: data) else { return nil }
        return pngData(from: image)
    }
}
