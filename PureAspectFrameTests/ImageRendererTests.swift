import Testing
import Foundation
import CoreGraphics
import ImageIO
#if canImport(UIKit)
import UIKit
#endif
@testable import PureAspectFrame

struct ImageRendererTests {
    private func makeTestImage(width: Int = 800, height: Int = 600) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 4 * width,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1.0))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    // MARK: - E25 Acceptance Criteria

    /// Acceptance criterion: W1 SNS 1920×1433
    @Test func testW1SNSDimensions() throws {
        var stack = LayerStack()
        _ = try stack.addBorder(color: .white, sizing: .equal(Percent(5)))
        _ = try stack.addBorder(color: .black, sizing: .equal(Percent(12)))
        let doc = FrameDocument(layers: stack)
        let landscape = CGSize(width: 6000, height: 4000)
        
        let scene = FrameScene(document: doc, photoPixelSize: landscape, format: .sns)
        #expect(scene.canvasSize == PixelRect(x: 0, y: 0, width: 1920, height: 1433))
        
        let testImage = makeTestImage(width: 600, height: 400)
        let rendered = ImageRendererService.render(scene: scene, photo: testImage)
        #expect(rendered != nil)
        #expect(rendered?.width == 1920)
        #expect(rendered?.height == 1433)
    }

    /// Acceptance criterion: W2 SNS 1080×1080
    @Test func testW2SNSDimensions() throws {
        var stack = LayerStack()
        let edge = Percent(5)
        _ = try stack.addBorder(
            color: RGBColor(red: 0, green: 0, blue: 1),
            sizing: .ratio(RatioSizing(
                aspect: .r1x1,
                minimum: EdgeValues(top: edge, bottom: edge, left: edge, right: edge),
                role: .drives
            ))
        )
        let doc = FrameDocument(layers: stack)
        let landscape = CGSize(width: 6000, height: 4000)
        
        let scene = FrameScene(document: doc, photoPixelSize: landscape, format: .sns)
        #expect(scene.canvasSize == PixelRect(x: 0, y: 0, width: 1080, height: 1080))
        
        let testImage = makeTestImage(width: 600, height: 400)
        let rendered = ImageRendererService.render(scene: scene, photo: testImage)
        #expect(rendered != nil)
        #expect(rendered?.width == 1080)
        #expect(rendered?.height == 1080)
    }

    /// Acceptance criterion: 3-slice split each width 1080
    @Test func testThreeSliceSplitDimensions() throws {
        var stack = LayerStack()
        stack.setSplit(SplitLayer(count: 3, gap: .platform(.instagram)))
        let doc = FrameDocument(layers: stack)
        let landscape = CGSize(width: 6000, height: 4000)
        
        let scene = FrameScene(document: doc, photoPixelSize: landscape, format: .sns)
        #expect(scene.slices.count == 3)
        for slice in scene.slices {
            #expect(slice.width == 1080)
        }
        
        let testImage = makeTestImage(width: 1200, height: 600)
        let slices = ImageRendererService.renderSlices(scene: scene, photo: testImage)
        #expect(slices.count == 3)
        for slice in slices {
            #expect(slice.width == 1080)
        }
    }

    /// Acceptance criterion: 6000×4000 equal 5% original size display box width 6000
    @Test func testOriginalSizeDisplayBoxWidth() throws {
        var stack = LayerStack()
        _ = try stack.addBorder(color: .white, sizing: .equal(Percent(5)))
        let doc = FrameDocument(layers: stack)
        let photoSize = CGSize(width: 6000, height: 4000)
        
        let scene = FrameScene(document: doc, photoPixelSize: photoSize, format: .original)
        #expect(scene.display.width == 6000)
    }

    // MARK: - X2: Off-Main-Thread Export Rendering

    @Test func testExportRendererRunsOffMainThread() async throws {
        let testImage = makeTestImage(width: 800, height: 600)
        let scene = FrameScene(
            document: FrameDocument(),
            photoPixelSize: CGSize(width: 800, height: 600),
            format: .sns
        )
        
        let slices = try await ExportRenderer.render(scene: scene, assets: [testImage], format: .sns)
        #expect(!slices.isEmpty)
        #expect(slices[0].width > 0)
        #expect(ExportRenderer.lastExecutionWasOffMainThread == true)
    }

    // MARK: - X3: Share JPEG & Complete EXIF Readback

    @Test func testShareJPEGWithCompleteExifReadback() throws {
        let testImage = makeTestImage(width: 800, height: 600)
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = 2026
        components.month = 10
        components.day = 23
        components.hour = 12
        components.minute = 30
        components.second = 45
        let date = calendar.date(from: components)!
        
        let exif = ExifMetadata(
            make: "SONY",
            model: "ILCE-7RM5",
            lensModel: "FE 50mm F1.2 GM",
            focalLength: 50.0,
            focalLengthIn35mm: 50.0,
            fNumber: 1.2,
            shutterSpeed: "1/500",
            iso: 100,
            dateTimeOriginal: date
        )
        
        let fileURL = try ColorSpaceService.writeShareJPEG(image: testImage, exif: exif)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))
        defer { try? FileManager.default.removeItem(at: fileURL) }
        
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else {
            Issue.record("Failed to create image source from URL")
            return
        }
        
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        #expect(properties != nil)
        
        let tiff = properties?[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let exifDict = properties?[kCGImagePropertyExifDictionary as String] as? [String: Any]
        
        #expect(tiff?[kCGImagePropertyTIFFMake as String] as? String == "SONY")
        #expect(tiff?[kCGImagePropertyTIFFModel as String] as? String == "ILCE-7RM5")
        #expect(exifDict?[kCGImagePropertyExifLensModel as String] as? String == "FE 50mm F1.2 GM")
        #expect((exifDict?[kCGImagePropertyExifFocalLength as String] as? NSNumber)?.doubleValue == 50.0)
        #expect((exifDict?[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue == 1.2)
        #expect((exifDict?[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber])?.first?.intValue == 100)
        
        // Shutter speed / exposure time: 1/500 -> 0.002
        if let expTime = (exifDict?[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue {
            #expect(abs(expTime - 0.002) < 1e-5)
        } else {
            Issue.record("Missing exposure time in EXIF")
        }
        
        // Date: "2026:10:23 12:30:45"
        let dateStr = exifDict?[kCGImagePropertyExifDateTimeOriginal as String] as? String
        #expect(dateStr == "2026:10:23 12:30:45")
        
        // Verify readback through ExifParserService
        let parsed = ExifParserService.parse(properties: properties ?? [:])
        #expect(parsed.make == "SONY")
        #expect(parsed.model == "ILCE-7RM5")
        #expect(parsed.lensModel == "FE 50mm F1.2 GM")
        #expect(parsed.focalLength == 50.0)
        #expect(parsed.fNumber == 1.2)
        #expect(parsed.iso == 100)
        #expect(parsed.shutterSpeed == "1/500")
        #expect(parsed.dateTimeOriginal != nil)
    }

    // MARK: - Legacy Compatibility

    @Test func testLegacyAPICompatibility() {
        let testImage = makeTestImage(width: 800, height: 600)
        let rendered = ImageRendererService.render(
            image: testImage,
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            isZeroCrop: false,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            footerSettings: FooterSettings(),
            exif: ExifMetadata(),
            baseWidth: 1080
        )
        #expect(rendered != nil)
        #expect(rendered?.width == 1080)
        #expect(rendered?.height == 1350)
    }
}
