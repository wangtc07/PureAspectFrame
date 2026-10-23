import Testing
import SwiftUI
@testable import PureAspectFrame

struct EditorFixesRegressionTests {
    @MainActor
    @Test func testCanvasStageRendersNonZeroPixels() {
        let doc = FrameDocument()
        let photoSize = CGSize(width: 600, height: 400)
        let scene = FrameScene(document: doc, photoPixelSize: photoSize, format: .sns)
        
        let width = 600
        let height = 400
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)) // Red top
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)) // Blue bottom
        ctx.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))
        let photo = ctx.makeImage()!
        
        let scale: CGFloat = 0.3
        let view = Canvas { ctx, size in
            ctx.withCGContext { cg in
                FramePainter.paint(scene: scene, photo: photo, into: cg, scale: scale, drawGuides: false)
            }
        }.frame(width: CGFloat(scene.canvasSize.width) * scale, height: CGFloat(scene.canvasSize.height) * scale)
        
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        let renderedImage = renderer.cgImage
        #expect(renderedImage != nil)
        
        if let image = renderedImage {
            let sampleCtx = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            sampleCtx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let pixels = sampleCtx.data!.assumingMemoryBound(to: UInt8.self)
            
            let topOffset = (image.height - 10) * sampleCtx.bytesPerRow + (image.width / 2) * 4
            let bottomOffset = 10 * sampleCtx.bytesPerRow + (image.width / 2) * 4
            
            // Both top and bottom pixels must have full alpha and not be transparent/black
            #expect(pixels[topOffset + 3] == 255)
            #expect(pixels[bottomOffset + 3] == 255)
            #expect(pixels[topOffset] == 255) // Red top
            #expect(pixels[bottomOffset + 2] == 255) // Blue bottom
        }
    }

    @MainActor
    @Test func testPhotoRatioOptionEditingWorkflow() {
        let entry = PhotoEntry(pixelSize: CGSize(width: 1920, height: 1080), cgImage: DemoImageProvider.makeDemoImage())
        let session = EditSession(entries: [entry])
        
        // 1. Enter photo draft (as EditorView does on appear)
        session.enter(.photo)
        #expect(session.hasActiveToolDraft)
        #expect(session.activeDraft?.target == .photo)
        #expect(session.displayedDocument.layers.photo.imageRatio == .original)
        
        // 2. Begin option adjustment
        session.beginOption()
        
        // 3. Edit ratio to 1:1
        session.edit { snapshot in
            snapshot.document.layers.photo.imageRatio = .r1x1
        }
        #expect(session.displayedDocument.layers.photo.imageRatio == .r1x1)
        
        // 4. Cancel option reverts to checkpoint (.original)
        session.cancelOption()
        #expect(session.displayedDocument.layers.photo.imageRatio == .original)
        
        // 5. Begin option again and confirm
        session.beginOption()
        session.edit { snapshot in
            snapshot.document.layers.photo.imageRatio = .r4x5
        }
        #expect(session.displayedDocument.layers.photo.imageRatio == .r4x5)
        session.confirmOption()
        #expect(session.displayedDocument.layers.photo.imageRatio == .r4x5)
        
        // 6. Commit level A basic controls
        session.commit()
        #expect(!session.hasActiveToolDraft)
        #expect(session.committed.document.layers.photo.imageRatio == .r4x5)
        #expect(session.canUndo)
    }

    @Test func testCropInversionPrecisionAndStability() {
        let display = PixelRect(x: 100, y: 100, width: 800, height: 600)
        let initialCrop = CropTransform(scale: 2.0, offsetX: 0, offsetY: 0)
        
        // Simulating gesture: dragging 80 pixels right from start
        let updated = invertCropTransform(
            currentCrop: initialCrop,
            display: display,
            pixelAspect: 800.0 / 600.0,
            panTranslation: CGPoint(x: 80, y: 0),
            pinchFactor: 1.0
        )
        // 80 / 800 = 0.1 offset
        #expect(abs(updated.offsetX - 0.1) < 0.001)
        #expect(updated.scale == 2.0)
        
        // Simulating pinch: 1.5x zoom from initial 2.0x -> 3.0x
        let pinched = invertCropTransform(
            currentCrop: initialCrop,
            display: display,
            pixelAspect: 800.0 / 600.0,
            panTranslation: .zero,
            pinchFactor: 1.5
        )
        #expect(abs(pinched.scale - 3.0) < 0.001)
    }

    @MainActor
    @Test func testCropOverflowDimmedRendering() {
        var doc = FrameDocument()
        // Add a 20% border to have space around photo display
        _ = try? doc.layers.addBorder(color: .black, sizing: .equal(Percent(20)))
        let photoSize = CGSize(width: 600, height: 400)
        // Zoomed-in crop so photo overflows the display box
        let crop = CropTransform(scale: 2.5, offsetX: 0, offsetY: 0)
        let scene = FrameScene(document: doc, photoPixelSize: photoSize, crop: crop, pixels: .sns)
        
        let width = 600
        let height = 400
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)) // solid green
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let photo = ctx.makeImage()!
        
        let scale: CGFloat = 0.3
        let view = Canvas { ctx, size in
            ctx.withCGContext { cg in
                FramePainter.paint(
                    scene: scene,
                    photo: photo,
                    into: cg,
                    scale: scale,
                    drawGuides: false,
                    dimmedOverflow: true
                )
            }
        }.frame(width: CGFloat(scene.canvasSize.width) * scale, height: CGFloat(scene.canvasSize.height) * scale)
        
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        let renderedImage = renderer.cgImage
        #expect(renderedImage != nil)
    }

    @Test func testPhotoOrientationUprightInFramePainter() {
        let doc = FrameDocument()
        let photoSize = CGSize(width: 10, height: 20)
        let scene = FrameScene(document: doc, photoPixelSize: photoSize, crop: .identity, pixels: .longEdge(20))
        
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let imgCtx = CGContext(
            data: nil,
            width: 10,
            height: 20,
            bitsPerComponent: 8,
            bytesPerRow: 10 * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // CGContext (unflipped): (0,0) is bottom.
        // bottom half is y: 0..<10 (BLUE)
        imgCtx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        imgCtx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        // top half is y: 10..<20 (RED)
        imgCtx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        imgCtx.fill(CGRect(x: 0, y: 10, width: 10, height: 10))
        let photo = imgCtx.makeImage()!
        
        let outW = scene.canvasSize.width
        let outH = scene.canvasSize.height
        let outCtx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        FramePainter.paint(scene: scene, photo: photo, into: outCtx, scale: 1.0, drawGuides: false)
        let rendered = outCtx.makeImage()!
        
        let data = rendered.dataProvider!.data!
        let ptr = CFDataGetBytePtr(data)!
        // Pixel at (x=5, y=2) (near top of output): should be RED
        let topOffset = (2 * outW + 5) * 4
        #expect(ptr[topOffset] > 200) // Red
        #expect(ptr[topOffset + 2] < 50) // Blue
        
        // Pixel at (x=5, y=outH - 3) (near bottom of output): should be BLUE
        let bottomOffset = ((outH - 3) * outW + 5) * 4
        #expect(ptr[bottomOffset] < 50) // Red
        #expect(ptr[bottomOffset + 2] > 200) // Blue
    }
}
