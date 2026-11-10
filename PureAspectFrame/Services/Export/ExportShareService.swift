import Foundation
import CoreGraphics

public nonisolated final class ExportShareService: Sendable {
    /// 建立分享用暫存 JPEG 檔案 (包含完整原始照片元資料，並使用全新檔名)
    public static func writeShareJPEG(
        image: CGImage,
        exif: ExifMetadata?,
        originalMetadata: OriginalImageMetadata? = nil
    ) throws -> URL {
        try ColorSpaceService.writeShareJPEG(
            image: image,
            exif: exif,
            originalMetadata: originalMetadata
        )
    }
}
