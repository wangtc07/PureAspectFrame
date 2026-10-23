import Foundation
import CoreGraphics

public nonisolated final class ExportShareService: Sendable {
    /// 建立分享用暫存 JPEG 檔案 (包含完整 EXIF 元資料)
    public static func writeShareJPEG(
        image: CGImage,
        exif: ExifMetadata?
    ) throws -> URL {
        try ColorSpaceService.writeShareJPEG(image: image, exif: exif)
    }
}
