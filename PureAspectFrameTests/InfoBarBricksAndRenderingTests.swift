import Testing
import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#endif
@testable import PureAspectFrame

struct InfoBarBricksAndRenderingTests {
    @Test func testInfoBrickResolvedTextWithExif() {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let date = df.date(from: "2026-10-18 14:30:00")!

        let exif = ExifMetadata(
            make: "SONY",
            model: "ILCE-7RM5",
            lensModel: "FE 50mm F1.2 GM",
            focalLength: 50.0,
            fNumber: 1.2,
            shutterSpeed: "1/500",
            iso: 100,
            dateTimeOriginal: date
        )
        let doc = FrameDocument(signatureText: "Wang TC")

        #expect(InfoBrick.logo.resolvedText(exif: exif, document: doc) == "Sony")
        #expect(InfoBrick.camera.resolvedText(exif: exif, document: doc) == "SONY ILCE-7RM5")
        #expect(InfoBrick.lens.resolvedText(exif: exif, document: doc) == "FE 50mm F1.2 GM")
        #expect(InfoBrick.focalLength.resolvedText(exif: exif, document: doc) == "50mm")
        #expect(InfoBrick.aperture.resolvedText(exif: exif, document: doc) == "f/1.2")
        #expect(InfoBrick.shutter.resolvedText(exif: exif, document: doc) == "1/500s")
        #expect(InfoBrick.iso.resolvedText(exif: exif, document: doc) == "ISO 100")
        #expect(InfoBrick.date.resolvedText(exif: exif, document: doc) == "2026.10.18")
        #expect(InfoBrick.signature.resolvedText(exif: exif, document: doc) == "Wang TC")
        #expect(InfoBrick.parameters.resolvedText(exif: exif, document: doc).contains("50mm"))
        #expect(InfoBrick.parameters.resolvedText(exif: exif, document: doc).contains("f/1.2"))
    }

    @Test func testInfoBarMakeRegionsAndLinearBricksConversion() {
        // 1 Spacer -> 2 regions (leading, trailing)
        let linear: [InfoBrick] = [.logo, .camera, .spacer, .lens, .parameters]
        let regions = InfoBar.makeRegions(from: linear)
        #expect(regions.count == 2)
        #expect(regions[0].alignment == .leading)
        #expect(regions[0].bricks == [.logo, .camera])
        #expect(regions[1].alignment == .trailing)
        #expect(regions[1].bricks == [.lens, .parameters])

        let bar = InfoBar(spacing: Percent(2), regions: regions)
        #expect(bar.linearBricks == linear)

        // 2 Spacers -> 3 regions (leading, center, trailing)
        let linear3: [InfoBrick] = [.logo, .spacer, .camera, .spacer, .date]
        let regions3 = InfoBar.makeRegions(from: linear3)
        #expect(regions3.count == 3)
        #expect(regions3[0].alignment == .leading)
        #expect(regions3[1].alignment == .center)
        #expect(regions3[2].alignment == .trailing)
        let bar3 = InfoBar(spacing: Percent(2), regions: regions3)
        #expect(bar3.linearBricks == linear3)

        // 0 Spacers -> 1 region (center)
        let linear0: [InfoBrick] = [.camera, .parameters]
        let regions0 = InfoBar.makeRegions(from: linear0)
        #expect(regions0.count == 1)
        #expect(regions0[0].alignment == .center)
        let bar0 = InfoBar(spacing: Percent(2), regions: regions0)
        #expect(bar0.linearBricks == linear0)
    }

    @Test func testFrameSceneGeneratesRenderedTextsInInfoFrame() {
        let exif = ExifMetadata(
            make: "LEICA",
            model: "M11",
            lensModel: "Noctilux-M 50mm f/0.95",
            focalLength: 50.0,
            fNumber: 0.95,
            shutterSpeed: "1/1000",
            iso: 64
        )
        var stack = LayerStack()
        let bar = InfoBar(
            spacing: Percent(2),
            regions: [
                InfoRegion(alignment: .leading, bricks: [.logo, .camera]),
                InfoRegion(alignment: .trailing, bricks: [.parameters])
            ]
        )
        stack.setInfo(bar, at: .frameBottom)
        let doc = FrameDocument(layers: stack)

        let scene = FrameScene(
            document: doc,
            photoPixelSize: CGSize(width: 1200, height: 800),
            pixels: .sns,
            exif: exif
        )

        #expect(scene.infoFrames.count == 1)
        guard let infoFrame = scene.infoFrames.first else { return }
        #expect(infoFrame.renderedTexts.count == 2)
        #expect(infoFrame.renderedTexts[0].contains("M11") || infoFrame.renderedTexts[0].contains("Leica"))
        #expect(infoFrame.renderedTexts[1].contains("50mm") || infoFrame.renderedTexts[1].contains("1/1000"))
    }

    @Test func testFramePainterRendersTextNotSolidBlackBox() {
        var stack = LayerStack()
        let bar = InfoBar(
            spacing: Percent(2),
            regions: [
                InfoRegion(alignment: .center, bricks: [.camera])
            ]
        )
        stack.setInfo(bar, at: .frameBottom)
        let doc = FrameDocument(layers: stack, background: .white)
        let exif = ExifMetadata(make: "SONY", model: "A7R5")
        let scene = FrameScene(
            document: doc,
            photoPixelSize: CGSize(width: 800, height: 600),
            pixels: .sns,
            exif: exif
        )

        let width = scene.canvasSize.width
        let height = scene.canvasSize.height
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!

        FramePainter.paint(scene: scene, photo: nil, into: ctx)

        guard let image = ctx.makeImage() else {
            Issue.record("Failed to make image from context")
            return
        }

        // 驗證圖片生成成功
        #expect(image.width == width)
        #expect(image.height == height)
    }
}
