import CoreGraphics
import Foundation

public struct PhotoEntry: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var pixelSize: CGSize
    public var exif: ExifMetadata?
    public var assetLocalIdentifier: String?
    public var cgImage: CGImage?

    public init(
        id: UUID = UUID(),
        pixelSize: CGSize,
        exif: ExifMetadata? = nil,
        assetLocalIdentifier: String? = nil,
        cgImage: CGImage? = nil
    ) {
        self.id = id
        self.pixelSize = pixelSize
        self.exif = exif
        self.assetLocalIdentifier = assetLocalIdentifier
        self.cgImage = cgImage
    }

    public static func == (lhs: PhotoEntry, rhs: PhotoEntry) -> Bool {
        lhs.id == rhs.id
            && lhs.pixelSize == rhs.pixelSize
            && lhs.exif == rhs.exif
            && lhs.assetLocalIdentifier == rhs.assetLocalIdentifier
            && lhs.cgImage === rhs.cgImage
    }
}
