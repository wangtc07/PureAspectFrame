import Foundation
import CoreGraphics

public nonisolated enum ExportError: Error, LocalizedError, Sendable {
    case invalidDimensions
    case contextCreationFailed
    case imageGenerationFailed
    case jpegEncodingFailed
    case fileWriteFailed

    public var errorDescription: String? {
        switch self {
        case .invalidDimensions:
            return "Invalid canvas dimensions"
        case .contextCreationFailed:
            return "Failed to create CoreGraphics bitmap context"
        case .imageGenerationFailed:
            return "Failed to generate image from bitmap context"
        case .jpegEncodingFailed:
            return "Failed to encode JPEG data"
        case .fileWriteFailed:
            return "Failed to write share file"
        }
    }
}

public nonisolated struct ExportAssets: Sendable {
    public var photo: CGImage?
    public var watermark: CGImage?

    public init(photo: CGImage? = nil, watermark: CGImage? = nil) {
        self.photo = photo
        self.watermark = watermark
    }

    public init(_ photo: CGImage?) {
        self.photo = photo
        self.watermark = nil
    }
}

public nonisolated final class ExportRenderer: Sendable {
    
    public private(set) static nonisolated(unsafe) var lastExecutionWasOffMainThread: Bool = false
    
    /// Export rendering guaranteed off the main thread
    public static func render(
        scene: FrameScene,
        assets: [CGImage?] = [],
        format: ExportFormat = .sns
    ) async throws -> [CGImage] {
        try await Task.detached(priority: .userInitiated) {
            let isBackground = (pthread_main_np() == 0)
            lastExecutionWasOffMainThread = isBackground
            #if DEBUG
            assert(isBackground, "Export rendering must be performed off the main thread")
            #endif
            
            let photo = assets.first ?? nil
            let slices = ImageRendererService.renderSlices(scene: scene, photo: photo)
            guard !slices.isEmpty else {
                throw ExportError.imageGenerationFailed
            }
            return slices
        }.value
    }
    
    public static func render(
        scene: FrameScene,
        assets: [CGImage],
        format: ExportFormat = .sns
    ) async throws -> [CGImage] {
        let optionalAssets: [CGImage?] = assets.map { $0 }
        return try await render(scene: scene, assets: optionalAssets, format: format)
    }

    public static func render(
        scene: FrameScene,
        assets: ExportAssets,
        format: ExportFormat = .sns
    ) async throws -> [CGImage] {
        return try await render(scene: scene, assets: [assets.photo], format: format)
    }

    public static func render(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform = .identity,
        format: ExportFormat = .sns
    ) async throws -> [CGImage] {
        let photoSize = CGSize(width: photo.width, height: photo.height)
        let scene = FrameScene(document: document, photoPixelSize: photoSize, crop: crop, format: format)
        return try await render(scene: scene, assets: [photo], format: format)
    }
}
