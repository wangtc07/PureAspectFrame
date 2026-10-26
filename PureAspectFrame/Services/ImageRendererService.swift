import Foundation
import CoreGraphics

/// 畫布與相片渲染輸出引擎 (nonisolated thin wrapper around FrameScene + FramePainter)
public nonisolated final class ImageRendererService: Sendable {
    
    /// 渲染單張畫布 (CGImage)
    public static func render(
        scene: FrameScene,
        photo: CGImage? = nil,
        scale: CGFloat = 1.0,
        drawGuides: Bool = false,
        finishedPhoto: CGImage? = nil
    ) -> CGImage? {
        let width = scene.canvasSize.width
        let height = scene.canvasSize.height
        guard width > 0, height > 0 else { return nil }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 4 * width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        
        FramePainter.paint(
            scene: scene,
            photo: photo,
            into: context,
            scale: scale,
            drawGuides: drawGuides,
            finishedPhoto: finishedPhoto
        )
        return context.makeImage()
    }
    
    /// 切割為多張圖片切片 (Slices)
    public static func renderSlices(
        scene: FrameScene,
        photo: CGImage? = nil,
        scale: CGFloat = 1.0,
        drawGuides: Bool = false,
        finishedPhoto: CGImage? = nil
    ) -> [CGImage] {
        guard let fullCanvas = render(
            scene: scene,
            photo: photo,
            scale: scale,
            drawGuides: drawGuides,
            finishedPhoto: finishedPhoto
        ) else {
            return []
        }
        if scene.slices.count <= 1 {
            return [fullCanvas]
        }
        var sliceImages: [CGImage] = []
        for slice in scene.slices {
            if let cropped = fullCanvas.cropping(to: slice.cgRect) {
                sliceImages.append(cropped)
            }
        }
        return sliceImages
    }
    
    /// 渲染便利方法：依 FrameDocument, photo 與 ExportFormat 渲染
    public static func render(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform = .identity,
        format: ExportFormat = .sns,
        exif: ExifMetadata? = nil
    ) -> CGImage? {
        let photoSize = CGSize(width: photo.width, height: photo.height)
        let scene = FrameScene(document: document, photoPixelSize: photoSize, crop: crop, format: format, exif: exif)
        return render(scene: scene, photo: photo)
    }

    /// 切割便利方法：依 FrameDocument, photo 與 ExportFormat 渲染切片
    public static func renderSlices(
        document: FrameDocument,
        photo: CGImage,
        crop: CropTransform = .identity,
        format: ExportFormat = .sns,
        exif: ExifMetadata? = nil
    ) -> [CGImage] {
        let photoSize = CGSize(width: photo.width, height: photo.height)
        let scene = FrameScene(document: document, photoPixelSize: photoSize, crop: crop, format: format, exif: exif)
        return renderSlices(scene: scene, photo: photo)
    }
}
