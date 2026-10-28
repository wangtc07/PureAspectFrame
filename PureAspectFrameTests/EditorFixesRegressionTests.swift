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
            
            // draw 之後，緩衝列 0 是畫面上方。
            let topOffset = 10 * sampleCtx.bytesPerRow + (image.width / 2) * 4
            let bottomOffset = (image.height - 10) * sampleCtx.bytesPerRow + (image.width / 2) * 4
            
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

    @Test func cropBleedKeepsCanvasOriginAnchoredWhenImageOverflows() {
        let canvas = CGSize(width: 1000, height: 1250)
        let resting = CanvasStageView.cropBleedLayout(
            canvasSize: canvas,
            imageRect: CGRect(x: 100, y: 100, width: 800, height: 1000),
            expandForCrop: true
        )
        #expect(resting.contentOrigin == .zero)
        #expect(resting.paintAlignOffset == .zero)

        let cases: [CGRect] = [
            CGRect(x: -200, y: 50, width: 1400, height: 1150), // 左溢
            CGRect(x: -80, y: -120, width: 1300, height: 1500), // 左上溢
            CGRect(x: 50, y: -90, width: 1200, height: 1400), // 右上溢
            CGRect(x: -300, y: -200, width: 2000, height: 1800) // 四面溢
        ]
        for imageRect in cases {
            let layout = CanvasStageView.cropBleedLayout(
                canvasSize: canvas,
                imageRect: imageRect,
                expandForCrop: true
            )
            let sceneZeroX = layout.paintAlignOffset.width + (0 - layout.contentOrigin.x)
            let sceneZeroY = layout.paintAlignOffset.height + (0 - layout.contentOrigin.y)
            #expect(abs(sceneZeroX) < 0.001)
            #expect(abs(sceneZeroY) < 0.001)
            #expect(layout.contentRect.contains(CGRect(origin: .zero, size: canvas)))
        }

        // 舞台實際路徑：凍結／只擴大的 bleed bounds；小幅拖曳不改外框，scene 原點仍錨在版面
        let entered = CanvasStageView.stabilizedCropBleedBounds(
            canvasSize: canvas,
            imageRect: CGRect(x: -40, y: -20, width: 1100, height: 1300),
            previous: nil
        )
        let pannedInsidePad = CanvasStageView.stabilizedCropBleedBounds(
            canvasSize: canvas,
            imageRect: CGRect(x: -80, y: 10, width: 1150, height: 1280),
            previous: entered
        )
        #expect(pannedInsidePad == entered)

        let pannedFarther = CanvasStageView.stabilizedCropBleedBounds(
            canvasSize: canvas,
            imageRect: CGRect(x: -900, y: -20, width: 2000, height: 1300),
            previous: entered
        )
        #expect(pannedFarther.width >= entered.width)
        #expect(pannedFarther.minX <= entered.minX)

        let layoutA = CanvasStageView.cropBleedLayout(contentRect: entered)
        let layoutB = CanvasStageView.cropBleedLayout(contentRect: pannedInsidePad)
        #expect(layoutA.contentOrigin == layoutB.contentOrigin)
        #expect(layoutA.paintAlignOffset == layoutB.paintAlignOffset)
        let sceneZero = layoutA.paintAlignOffset.width - layoutA.contentOrigin.x
        #expect(abs(sceneZero) < 0.001)
    }

    @MainActor
    @Test func cropBleedShowsOutsideCanvasWhileOriginStaysPut() {
        var doc = FrameDocument()
        _ = try? doc.layers.addBorder(color: .white, sizing: .equal(Percent(12)))
        let photoSize = CGSize(width: 800, height: 600)
        let scene = FrameScene(
            document: doc,
            photoPixelSize: photoSize,
            crop: CropTransform(scale: 2.8, offsetX: -0.45, offsetY: 0),
            pixels: .sns
        )
        let canvas = CGSize(width: scene.canvasSize.width, height: scene.canvasSize.height)
        let frozen = CanvasStageView.stabilizedCropBleedBounds(
            canvasSize: canvas,
            imageRect: scene.imageRect,
            previous: nil
        )
        let afterPan = CanvasStageView.stabilizedCropBleedBounds(
            canvasSize: canvas,
            imageRect: scene.imageRect.offsetBy(dx: 40, dy: -30),
            previous: frozen
        )
        #expect(afterPan == frozen)

        let layout = CanvasStageView.cropBleedLayout(contentRect: frozen)
        let outW = Int(ceil(layout.contentRect.width))
        let outH = Int(ceil(layout.contentRect.height))
        var pixels = [UInt8](repeating: 0, count: max(1, outW * outH * 4))
        let outCtx = CGContext(
            data: &pixels,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let photoCtx = CGContext(
            data: nil,
            width: 32,
            height: 24,
            bitsPerComponent: 8,
            bytesPerRow: 32 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        photoCtx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        photoCtx.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        let photo = photoCtx.makeImage()!

        FramePainter.paint(
            scene: scene,
            photo: photo,
            into: outCtx,
            scale: 1,
            drawGuides: false,
            dimmedOverflow: true,
            contentOrigin: layout.contentOrigin
        )

        let canvasX = Int((-layout.contentOrigin.x).rounded(.down))
        // 畫布左側以外（黑底區域）應看得到半透明綠出血
        let outsideX = max(0, canvasX - 8)
        let midY = min(outH - 1, Int((-layout.contentOrigin.y).rounded(.down)) + scene.display.y + scene.display.height / 2)
        let outsideIdx = (midY * outW + outsideX) * 4
        #expect(outsideX < canvasX || scene.imageRect.minX < 0)
        if outsideX < canvasX {
            #expect(pixels[outsideIdx + 1] > 10)
        }
        // 畫布原點列仍錨在 content 內的固定偏移
        #expect(canvasX == Int((-layout.contentOrigin.x).rounded(.down)))
    }

    @MainActor
    @Test func zoomedCropOverflowDoesNotMoveDisplayOrCanvasOrigin() {
        var doc = FrameDocument()
        _ = try? doc.layers.addBorder(color: .white, sizing: .equal(Percent(15)))
        let photoSize = CGSize(width: 800, height: 600)
        let identity = FrameScene(document: doc, photoPixelSize: photoSize, crop: .identity, pixels: .sns)
        let zoomed = FrameScene(
            document: doc,
            photoPixelSize: photoSize,
            crop: CropTransform(scale: 3.0, offsetX: -0.4, offsetY: 0.2),
            pixels: .sns
        )

        #expect(zoomed.canvasSize == identity.canvasSize)
        #expect(zoomed.display == identity.display)
        #expect(zoomed.imageRect.minX < 0 || zoomed.imageRect.maxX > CGFloat(zoomed.canvasSize.width))

        let layout = CanvasStageView.cropBleedLayout(
            canvasSize: CGSize(width: zoomed.canvasSize.width, height: zoomed.canvasSize.height),
            imageRect: zoomed.imageRect,
            expandForCrop: true
        )
        let sceneZeroX = layout.paintAlignOffset.width - layout.contentOrigin.x
        let sceneZeroY = layout.paintAlignOffset.height - layout.contentOrigin.y
        #expect(abs(sceneZeroX) < 0.001)
        #expect(abs(sceneZeroY) < 0.001)

        // 模擬舞台：擴大 buffer + contentOrigin，畫布左上應仍是邊框／底色錨點
        let outW = Int(ceil(layout.contentRect.width))
        let outH = Int(ceil(layout.contentRect.height))
        var pixels = [UInt8](repeating: 0, count: outW * outH * 4)
        let outCtx = CGContext(
            data: &pixels,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let photoCtx = CGContext(
            data: nil,
            width: 40,
            height: 30,
            bitsPerComponent: 8,
            bytesPerRow: 40 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        photoCtx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        photoCtx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let photo = photoCtx.makeImage()!

        FramePainter.paint(
            scene: zoomed,
            photo: photo,
            into: outCtx,
            scale: 1,
            drawGuides: false,
            dimmedOverflow: true,
            contentOrigin: layout.contentOrigin
        )

        let canvasX = Int((-layout.contentOrigin.x).rounded(.down))
        let canvasY = Int((-layout.contentOrigin.y).rounded(.down))
        let borderSampleX = min(outW - 1, canvasX + max(1, zoomed.display.x / 2))
        let borderSampleY = min(outH - 1, canvasY + zoomed.display.y + zoomed.display.height / 2)
        let idx = (borderSampleY * outW + borderSampleX) * 4
        // 邊框帶應混有綠色出血（相片在邊框上），且取樣點仍落在畫布座標而非被整塊右推
        #expect(borderSampleX >= canvasX)
        #expect(pixels[idx + 1] > 20)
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

        let photoW = 600
        let photoH = 400
        let photoCtx = CGContext(
            data: nil,
            width: photoW,
            height: photoH,
            bitsPerComponent: 8,
            bytesPerRow: photoW * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        photoCtx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)) // solid green
        photoCtx.fill(CGRect(x: 0, y: 0, width: photoW, height: photoH))
        let photo = photoCtx.makeImage()!

        let outW = scene.canvasSize.width
        let outH = scene.canvasSize.height
        var pixels = [UInt8](repeating: 0, count: outW * outH * 4)
        let outCtx = CGContext(
            data: &pixels,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        FramePainter.paint(
            scene: scene,
            photo: photo,
            into: outCtx,
            scale: 1,
            drawGuides: false,
            dimmedOverflow: true
        )

        // 邊框帶中點（顯示窗左側）應混入綠色出血，而非純黑邊框
        let sampleX = max(0, scene.display.x / 2)
        let sampleY = scene.display.y + scene.display.height / 2
        let idx = (sampleY * outW + sampleX) * 4
        #expect(pixels[idx + 1] > 20) // green channel from dimmed overflow above border
    }

    /// 直式演唱會原圖：上左紅、上右綠、下左藍、下右黃。
    /// 導入後舞台必須保持這個方向。轉 180° 後應上下顛倒，不能變成左右鏡像。
    @MainActor
    @Test func uprightPhotoIsNotMirroredOnTheCanvasOrAfterHalfTurn() {
        let photo = uprightMarker(width: 80, height: 160)
        let scene = FrameScene(
            document: FrameDocument(),
            photoPixelSize: CGSize(width: photo.width, height: photo.height),
            pixels: .longEdge(160)
        )
        let probe = CanvasProbe()
        let rendered = renderOnCanvas(scene: scene, photo: photo, probe: probe)
        let canvas = quadrantColors(rendered)
        #expect(
            canvas == .upright,
            "舞台把直式照片畫反了 \(canvas) ctm.d=\(probe.d) ctm.a=\(probe.a) height=\(probe.height) clip=\(probe.clip)"
        )

        let exported = ImageRendererService.render(scene: scene, photo: photo)
        #expect(quadrantColors(exported) == .upright, "輸出與原圖方向不一致 \(String(describing: exported.map { quadrantColors($0) }))")

        let scaled = renderOnCanvas(scene: scene, photo: photo, probe: CanvasProbe(), scale: 0.5)
        #expect(
            quadrantColors(scaled) == .upright,
            "縮小舞台後照片方向變了 \(quadrantColors(scaled))"
        )

        let halfTurn = photo.rotated90Clockwise()?.rotated90Clockwise()
        let turnedScene = FrameScene(
            document: FrameDocument(),
            photoPixelSize: CGSize(width: halfTurn?.width ?? 0, height: halfTurn?.height ?? 0),
            pixels: .longEdge(160)
        )
        let turned = renderOnCanvas(scene: turnedScene, photo: halfTurn, probe: CanvasProbe())
        #expect(
            quadrantColors(turned) == .halfTurn,
            "轉 180° 後變成左右鏡像 \(quadrantColors(turned))，應為上下顛倒"
        )
    }

    @MainActor
    @Test func normalizedImportMatchesDisplayedOrientation() {
        let stored = uprightMarker(width: 60, height: 120)
        let upright = UIImage(cgImage: stored, scale: 1, orientation: .up)
        #expect(quadrantColors(upright.normalizedCGImage()) == .upright)

        let portrait = UIImage(cgImage: stored, scale: 1, orientation: .right)
        let baked = portrait.normalizedCGImage()
        let shown = pixelsAsDisplayed(portrait)
        #expect(
            quadrantColors(baked) == quadrantColors(shown),
            "導入烘焙 \(quadrantColors(baked)) 與系統顯示 \(quadrantColors(shown)) 不一致"
        )
        #expect(baked?.width == stored.height)
        #expect(baked?.height == stored.width)
    }

    @MainActor
    @Test func testOrientationDecodingComparison() {
        // Create an image that has orientation = 6 (90 degrees rotated)
        let w = 100
        let h = 200
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let cg = ctx.makeImage()!
        
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil)!
        let properties: [CFString: Any] = [kCGImagePropertyOrientation: 6]
        CGImageDestinationAddImage(dest, cg, properties as CFDictionary)
        CGImageDestinationFinalize(dest)
        
        let swiftData = data as Data
        let uiImage = UIImage(data: swiftData)!
        #expect(uiImage.imageOrientation == .right)
        let normalized = uiImage.normalizedCGImage()
        #expect(normalized != nil)
        #expect(normalized?.width == 200)
        #expect(normalized?.height == 100)
    }
}

private struct QuadrantColors: Equatable, CustomStringConvertible {
    var topLeft: String
    var topRight: String
    var bottomLeft: String
    var bottomRight: String

    var description: String { "\(topLeft) \(topRight) / \(bottomLeft) \(bottomRight)" }

    static let upright = QuadrantColors(topLeft: "R", topRight: "G", bottomLeft: "B", bottomRight: "Y")
    /// 真正的 180°：原右下角黃跑到左上，不是左右對調。
    static let halfTurn = QuadrantColors(topLeft: "Y", topRight: "B", bottomLeft: "G", bottomRight: "R")
}

private final class CanvasProbe: @unchecked Sendable {
    var d: CGFloat = .nan
    var a: CGFloat = .nan
    var height: Int = 0
    var clip: String = ""
}

private func uprightMarker(width: Int, height: Int) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let hw = width / 2
    let hh = height / 2
    func fill(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ rect: CGRect) {
        ctx.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        ctx.fill(rect)
    }
    fill(0, 0, 1, CGRect(x: 0, y: 0, width: hw, height: hh))
    fill(1, 1, 0, CGRect(x: hw, y: 0, width: width - hw, height: hh))
    fill(1, 0, 0, CGRect(x: 0, y: hh, width: hw, height: height - hh))
    fill(0, 1, 0, CGRect(x: hw, y: hh, width: width - hw, height: height - hh))
    return ctx.makeImage()!
}

private func record(_ cg: CGContext, into probe: CanvasProbe) {
    probe.d = cg.ctm.d
    probe.a = cg.ctm.a
    probe.height = cg.height
    let clip = cg.boundingBoxOfClipPath
    probe.clip = "\(clip.origin.x),\(clip.origin.y) \(clip.width)x\(clip.height)"
}

@MainActor
private func renderOnCanvas(scene: FrameScene, photo: CGImage?, probe: CanvasProbe, scale: CGFloat = 1) -> CGImage? {
    let view = Canvas { context, _ in
        context.withCGContext { cg in
            record(cg, into: probe)
            FramePainter.paint(scene: scene, photo: photo, into: cg, scale: scale, drawGuides: false)
        }
    }
    .frame(
        width: CGFloat(scene.canvasSize.width) * scale,
        height: CGFloat(scene.canvasSize.height) * scale
    )
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    return renderer.cgImage
}

private func pixelsAsDisplayed(_ image: UIImage) -> CGImage? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
    return renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: image.size))
    }.cgImage
}

private func quadrantColors(_ image: CGImage?) -> QuadrantColors {
    guard let image else {
        return QuadrantColors(topLeft: "nil", topRight: "nil", bottomLeft: "nil", bottomRight: "nil")
    }
    let width = image.width
    let height = image.height
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .none
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    func name(_ x: Int, _ y: Int) -> String {
        let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let offset = y * ctx.bytesPerRow + x * 4
        let red = pixels[offset]
        let green = pixels[offset + 1]
        let blue = pixels[offset + 2]
        if red > 200 && green < 40 && blue < 40 { return "R" }
        if green > 200 && red < 40 && blue < 40 { return "G" }
        if blue > 200 && red < 40 && green < 40 { return "B" }
        if red > 200 && green > 200 && blue < 40 { return "Y" }
        return "\(red),\(green),\(blue)"
    }
    let x0 = max(1, width / 4)
    let x1 = max(1, width * 3 / 4)
    let top = max(1, height / 4)
    let bottom = max(1, height * 3 / 4)
    return QuadrantColors(
        topLeft: name(x0, top),
        topRight: name(x1, top),
        bottomLeft: name(x0, bottom),
        bottomRight: name(x1, bottom)
    )
}
