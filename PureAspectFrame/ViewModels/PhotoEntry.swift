import CoreGraphics
import Foundation

public struct PhotoEntry: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var pixelSize: CGSize
    public var exif: ExifMetadata?
    public var assetLocalIdentifier: String?
    public var cgImage: CGImage?
    public var originalMetadata: OriginalImageMetadata?
    public var sourceFilename: String?

    public init(
        id: UUID = UUID(),
        pixelSize: CGSize,
        exif: ExifMetadata? = nil,
        assetLocalIdentifier: String? = nil,
        cgImage: CGImage? = nil,
        originalMetadata: OriginalImageMetadata? = nil,
        sourceFilename: String? = nil
    ) {
        self.id = id
        self.pixelSize = pixelSize
        self.exif = exif
        self.assetLocalIdentifier = assetLocalIdentifier
        self.cgImage = cgImage
        self.originalMetadata = originalMetadata
        self.sourceFilename = sourceFilename
    }

    public static func == (lhs: PhotoEntry, rhs: PhotoEntry) -> Bool {
        lhs.id == rhs.id
            && lhs.pixelSize == rhs.pixelSize
            && lhs.exif == rhs.exif
            && lhs.assetLocalIdentifier == rhs.assetLocalIdentifier
            && lhs.cgImage === rhs.cgImage
            && lhs.originalMetadata == rhs.originalMetadata
            && lhs.sourceFilename == rhs.sourceFilename
    }
}
