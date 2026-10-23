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
}
