import Foundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// 提供高效率縮圖與預覽圖壓縮編碼服務
public enum ArtworkImageCacheService: Sendable {
    /// 依指定最大邊長與 JPEG 壓縮品質將 CGImage 縮放並編碼為 JPEG Data
    public static func makeJPEG(
        from image: CGImage,
        maxDimension: CGFloat,
        compressionQuality: CGFloat = 0.8
    ) -> Data? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        guard width > 0, height > 0 else { return nil }

        let scale = min(1.0, maxDimension / max(width, height))
        let targetWidth = max(1, Int((width * scale).rounded()))
        let targetHeight = max(1, Int((height * scale).rounded()))

        let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))

        guard let scaledCG = context.makeImage() else { return nil }

        #if canImport(UIKit)
        return UIImage(cgImage: scaledCG).jpegData(compressionQuality: compressionQuality)
        #else
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality
        ]
        CGImageDestinationAddImage(dest, scaledCG, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
        #endif
    }
}
