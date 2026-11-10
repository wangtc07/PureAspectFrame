import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import PureAspectFrame

@MainActor
struct MetadataAndExportNamingTests {
    private func makeTestImage(
        width: Int = 120,
        height: Int = 90,
        colorSpaceName: CFString = CGColorSpace.displayP3
    ) -> CGImage {
        let colorSpace = CGColorSpace(name: colorSpaceName) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 4 * width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.85, green: 0.25, blue: 0.15, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func makeRichSamplePhotoData(
        width: Int = 120,
        height: Int = 90,
        orientation: Int = 6
    ) -> Data {
        let cg = makeTestImage(width: width, height: height, colorSpaceName: CGColorSpace.displayP3)
        let mutableData = NSMutableData()
        let dest = CGImageDestinationCreateWithData(mutableData, "public.jpeg" as CFString, 1, nil)!

        let xmp = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(
            xmp,
            "http://ns.adobe.com/xap/1.0/" as CFString,
            "xmp" as CFString,
            nil
        )
        CGImageMetadataSetValueWithPath(xmp, nil, "xmp:Rating" as CFString, "5" as CFTypeRef)

        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.92,
            kCGImageDestinationMergeMetadata: true,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "FUJIFILM",
                kCGImagePropertyTIFFModel: "X100VI",
                kCGImagePropertyTIFFSoftware: "Digital Camera X100VI Ver1.10",
                kCGImagePropertyTIFFArtist: "Taro Sato",
                kCGImagePropertyTIFFCopyright: "© 2026 Studio",
                kCGImagePropertyTIFFOrientation: orientation
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifLensMake: "FUJIFILM",
                kCGImagePropertyExifLensModel: "Fujinon 23mm f/2",
                kCGImagePropertyExifFocalLength: 23.0,
                kCGImagePropertyExifFocalLenIn35mmFilm: 35.0,
                kCGImagePropertyExifFNumber: 2.8,
                kCGImagePropertyExifExposureTime: 0.002,
                kCGImagePropertyExifISOSpeedRatings: [320],
                kCGImagePropertyExifExposureBiasValue: -0.67,
                kCGImagePropertyExifMeteringMode: 5,
                kCGImagePropertyExifWhiteBalance: 0,
                kCGImagePropertyExifFlash: 16,
                kCGImagePropertyExifBodySerialNumber: "4B009988",
                kCGImagePropertyExifLensSerialNumber: "LN230011",
                kCGImagePropertyExifSubsecTimeOriginal: "456",
                kCGImagePropertyExifOffsetTimeOriginal: "+09:00",
                kCGImagePropertyExifDateTimeOriginal: "2026:11:09 17:45:12"
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.6762,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 139.6503,
                kCGImagePropertyGPSLongitudeRef: "E",
                kCGImagePropertyGPSAltitude: 42.5
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCCaptionAbstract: "Shibuya Twilight",
                kCGImagePropertyIPTCKeywords: ["street", "tokyo"]
            ],
            kCGImagePropertyMakerAppleDictionary: [
                "1": 14,
                "33": 2
            ]
        ]

        CGImageDestinationAddImageAndMetadata(dest, cg, xmp, props as CFDictionary)
        CGImageDestinationFinalize(dest)
        return mutableData as Data
    }

    // MARK: - 1. 完整原始照片資訊保留 + sRGB 輸出

    @Test func testColorSpaceServicePreservesCompleteMetadataInSRGB() throws {
        let rawPhotoData = makeRichSamplePhotoData(orientation: 6)
        let parsed = ExifParserService.parseComplete(imageData: rawPhotoData)

        #expect(parsed.exif.make == "FUJIFILM")
        #expect(parsed.exif.model == "X100VI")
        let originalMetadata = try #require(parsed.originalMetadata)

        let framedCanvas = makeTestImage(width: 240, height: 300, colorSpaceName: CGColorSpace.displayP3)
        let exportedData = try #require(
            ColorSpaceService.exportImageWithMetadata(
                image: framedCanvas,
                metadata: parsed.exif,
                originalMetadata: originalMetadata,
                compressionQuality: 0.95
            )
        )

        let outSource = try #require(CGImageSourceCreateWithData(exportedData as CFData, nil))
        let outProps = try #require(CGImageSourceCopyPropertiesAtIndex(outSource, 0, nil) as? [String: Any])
        let outMeta = try #require(CGImageSourceCopyMetadataAtIndex(outSource, 0, nil))
        let decodedCG = try #require(CGImageSourceCreateImageAtIndex(outSource, 0, nil))

        // 1. 輸出必須為 sRGB，尺寸與方向必須對齊轉正後畫布 (Orientation = 1)
        #expect(decodedCG.colorSpace?.name == CGColorSpace.sRGB)
        #expect(decodedCG.width == 240)
        #expect(decodedCG.height == 300)
        #expect((outProps[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue == 1)

        // 2. 保留完整 EXIF + 延伸欄位
        let outExif = try #require(outProps[kCGImagePropertyExifDictionary as String] as? [String: Any])
        #expect((outExif[kCGImagePropertyExifColorSpace as String] as? NSNumber)?.intValue == 1)
        #expect(outExif[kCGImagePropertyExifLensMake as String] as? String == "FUJIFILM")
        #expect(outExif[kCGImagePropertyExifLensModel as String] as? String == "Fujinon 23mm f/2")
        #expect(outExif[kCGImagePropertyExifBodySerialNumber as String] as? String == "4B009988")
        #expect(outExif[kCGImagePropertyExifLensSerialNumber as String] as? String == "LN230011")
        #expect(outExif[kCGImagePropertyExifSubsecTimeOriginal as String] as? String == "456")
        #expect(outExif[kCGImagePropertyExifOffsetTimeOriginal as String] as? String == "+09:00")
        let bias = try #require((outExif[kCGImagePropertyExifExposureBiasValue as String] as? NSNumber)?.doubleValue)
        #expect(abs(bias - (-0.67)) < 0.02)

        // 3. 保留完整 TIFF
        let outTiff = try #require(outProps[kCGImagePropertyTIFFDictionary as String] as? [String: Any])
        #expect(outTiff[kCGImagePropertyTIFFMake as String] as? String == "FUJIFILM")
        #expect(outTiff[kCGImagePropertyTIFFArtist as String] as? String == "Taro Sato")
        #expect(outTiff[kCGImagePropertyTIFFCopyright as String] as? String == "© 2026 Studio")
        #expect(outTiff[kCGImagePropertyTIFFSoftware as String] as? String == "Digital Camera X100VI Ver1.10")

        // 4. 保留 GPS 位置
        let outGPS = try #require(outProps[kCGImagePropertyGPSDictionary as String] as? [String: Any])
        let lat = try #require((outGPS[kCGImagePropertyGPSLatitude as String] as? NSNumber)?.doubleValue)
        let lon = try #require((outGPS[kCGImagePropertyGPSLongitude as String] as? NSNumber)?.doubleValue)
        #expect(abs(lat - 35.6762) < 0.001)
        #expect(abs(lon - 139.6503) < 0.001)
        #expect(outGPS[kCGImagePropertyGPSLatitudeRef as String] as? String == "N")
        #expect(outGPS[kCGImagePropertyGPSLongitudeRef as String] as? String == "E")

        // 5. 保留 IPTC / Maker / XMP
        let outIPTC = try #require(outProps[kCGImagePropertyIPTCDictionary as String] as? [String: Any])
        #expect(outIPTC[kCGImagePropertyIPTCCaptionAbstract as String] as? String == "Shibuya Twilight")
        let outKeywords = try #require(outIPTC[kCGImagePropertyIPTCKeywords as String] as? [String])
        #expect(Set(outKeywords) == Set(["street", "tokyo"]))

        let outMakerApple = outProps[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any]
        let makerAppleVal = (outMakerApple?["1"] as? NSNumber)?.intValue
        #expect(makerAppleVal == 14)

        let outRating = CGImageMetadataCopyStringValueWithPath(outMeta, nil, "xmp:Rating" as CFString) as String?
        #expect(outRating == "5")
    }

    // MARK: - 2. SwiftData 儲存與重編導出保留原圖資訊與檔名

    @Test func testEditSessionAndArtworkRecordPreserveOriginalMetadataAndFilename() async throws {
        let rawData = makeRichSamplePhotoData()
        let parsed = ExifParserService.parseComplete(imageData: rawData)
        let cg = try #require(ImageDecodingService.createOrientedCGImage(from: rawData))

        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let entry = PhotoEntry(
            pixelSize: CGSize(width: cg.width, height: cg.height),
            exif: parsed.exif,
            cgImage: cg,
            originalMetadata: parsed.originalMetadata,
            sourceFilename: "DSCF0123.JPG"
        )
        let session = EditSession(entries: [entry])
        let urls = try await session.export(
            .sns,
            recordingIn: context,
            renderSliceHandler: { _, _ in
                [makeTestImage(width: 180, height: 225)]
            }
        )
        let exportedURL = try #require(urls.first)
        defer { try? FileManager.default.removeItem(at: exportedURL) }

        // iOS 分享/暫存檔名必須是新檔名，不可直接使用原始檔名；且內含完整原圖資訊
        #expect(exportedURL.lastPathComponent != "DSCF0123.JPG")
        let exportedData = try Data(contentsOf: exportedURL)
        let outSrc = try #require(CGImageSourceCreateWithData(exportedData as CFData, nil))
        let outProps = try #require(CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as? [String: Any])
        #expect(outProps[kCGImagePropertyGPSDictionary as String] != nil)
        #expect(outProps[kCGImagePropertyIPTCDictionary as String] != nil)

        // ArtworkRecord 保存原始檔名與完整中繼資料，重建 EditSession 時能完整還原
        let fetched = try context.fetch(FetchDescriptor<ArtworkRecord>())
        let record = try #require(fetched.first)
        #expect(record.sourceFilename == "DSCF0123.JPG")
        #expect(record.originalMetadata != nil)

        let rebuilt = ArtworkEditSessionBuilder.makeSession(for: record)
        let rebuiltEntry = try #require(rebuilt.entries.first)
        #expect(rebuiltEntry.sourceFilename == "DSCF0123.JPG")
        #expect(rebuiltEntry.originalMetadata == parsed.originalMetadata)
    }

    @Test func testArtworkExportHelperProducesShareFilesWithCompleteMetadataAndNewFilename() throws {
        let rawData = makeRichSamplePhotoData()
        let parsed = ExifParserService.parseComplete(imageData: rawData)
        let framedCG = makeTestImage(width: 200, height: 250)
        let jpegData = try #require(
            ColorSpaceService.exportImageWithMetadata(
                image: framedCG,
                metadata: parsed.exif,
                originalMetadata: parsed.originalMetadata,
                compressionQuality: 0.95
            )
        )

        let record = ArtworkRecord(
            title: "DSCF0123",
            storagePolicy: .fullImage,
            exportedImageData: jpegData,
            exifJSON: try String(data: JSONEncoder().encode(parsed.exif), encoding: .utf8),
            originalMetadataData: parsed.originalMetadata?.encodedJSONData(),
            sourceFilename: "DSCF0123.JPG"
        )

        let shareURLs = ArtworkExportHelper.exportShareFileURLs(for: [record])
        #expect(shareURLs.count == 1)
        let fileURL = try #require(shareURLs.first)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        #expect(fileURL.lastPathComponent != "DSCF0123.JPG")
        let data = try Data(contentsOf: fileURL)
        let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any])
        #expect(props[kCGImagePropertyGPSDictionary as String] != nil)
        #expect(props[kCGImagePropertyIPTCDictionary as String] != nil)
    }

    // MARK: - 3. macOS 導出檔名模式設定（保留原始檔名 / 同名加後綴 _2）

    @Test func testExportFilenameModeDefaultsToAppendSuffixAndPersists() {
        let suiteName = "testExportFilenameMode_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ExportDirectoryService.filenameMode(userDefaults: defaults) == .appendSuffix)

        ExportDirectoryService.setFilenameMode(.preserveOriginal, userDefaults: defaults)
        #expect(ExportDirectoryService.filenameMode(userDefaults: defaults) == .preserveOriginal)

        ExportDirectoryService.setFilenameMode(.appendSuffix, userDefaults: defaults)
        #expect(ExportDirectoryService.filenameMode(userDefaults: defaults) == .appendSuffix)
    }

    @Test func testResolveSliceURLsPreserveOriginalAndAppendSuffixWithCollisionIncrement() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var reserved = Set<String>()

        // 1. 保留原始檔名：單張保持原檔名，HEIC 轉為 .jpg 並保留主檔名
        let singleOriginal = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 1,
            mode: .preserveOriginal,
            reservedLowercasedPaths: &reserved
        )
        #expect(singleOriginal.map(\.lastPathComponent) == ["DSC00456.JPG"])

        reserved.removeAll()
        let heicOriginal = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "IMG_9999.HEIC",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 1,
            mode: .preserveOriginal,
            reservedLowercasedPaths: &reserved
        )
        #expect(heicOriginal.map(\.lastPathComponent) == ["IMG_9999.jpg"])

        // 2. 保留原始檔名（多張切割）：DSC00456_1.JPG, DSC00456_2.JPG, DSC00456_3.JPG
        reserved.removeAll()
        let splitOriginal = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 3,
            mode: .preserveOriginal,
            reservedLowercasedPaths: &reserved
        )
        #expect(splitOriginal.map(\.lastPathComponent) == ["DSC00456_1.JPG", "DSC00456_2.JPG", "DSC00456_3.JPG"])

        // 3. 同名加後綴（不覆蓋原檔）：首次自動加 _2，已存在 _2 時自動遞增為 _3
        reserved.removeAll()
        try Data("orig".utf8).write(to: tempDir.appendingPathComponent("DSC00456.JPG"))
        let firstSuffix = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 1,
            mode: .appendSuffix,
            reservedLowercasedPaths: &reserved
        )
        #expect(firstSuffix.map(\.lastPathComponent) == ["DSC00456_2.JPG"])

        try Data("v2".utf8).write(to: firstSuffix[0])
        reserved.removeAll()
        let secondSuffix = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 1,
            mode: .appendSuffix,
            reservedLowercasedPaths: &reserved
        )
        #expect(secondSuffix.map(\.lastPathComponent) == ["DSC00456_3.JPG"])

        // 4. 同名加後綴 + 多張切割：_2_1, _2_2 -> 若已存在則整組跳至 _3_1, _3_2
        reserved.removeAll()
        let splitSuffix1 = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 2,
            mode: .appendSuffix,
            reservedLowercasedPaths: &reserved
        )
        #expect(splitSuffix1.map(\.lastPathComponent) == ["DSC00456_2_1.JPG", "DSC00456_2_2.JPG"])

        try Data("s1".utf8).write(to: splitSuffix1[0])
        reserved.removeAll()
        let splitSuffix2 = ExportDirectoryService.resolveSliceURLs(
            in: tempDir,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            sliceCount: 2,
            mode: .appendSuffix,
            reservedLowercasedPaths: &reserved
        )
        #expect(splitSuffix2.map(\.lastPathComponent) == ["DSC00456_3_1.JPG", "DSC00456_3_2.JPG"])
    }

    @Test func testWriteExportedItemsToDiskAppendSuffixAndPreserveOriginalOverwrite() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rawData = makeRichSamplePhotoData(orientation: 6)
        let originalFileURL = tempDir.appendingPathComponent("DSC00456.JPG")
        try rawData.write(to: originalFileURL)

        let parsed = ExifParserService.parseComplete(imageData: rawData)
        let framedSlice = makeTestImage(width: 260, height: 320, colorSpaceName: CGColorSpace.displayP3)
        let item = ExportDirectoryService.ExportItem(
            slices: [framedSlice],
            exif: parsed.exif,
            originalMetadata: parsed.originalMetadata,
            sourceFilename: "DSC00456.JPG",
            fallbackBaseFilename: "PureAspectFrame"
        )

        // 1. 同名加後綴（不覆蓋原檔）：首次輸出寫為 DSC00456_2.JPG，第二次為 DSC00456_3.JPG，原檔完全保留
        let suffixURLs1 = ExportDirectoryService.writeExportedItems([item], to: tempDir, mode: .appendSuffix)
        #expect(suffixURLs1.map(\.lastPathComponent) == ["DSC00456_2.JPG"])
        #expect(try Data(contentsOf: originalFileURL) == rawData)

        let suffixURLs2 = ExportDirectoryService.writeExportedItems([item], to: tempDir, mode: .appendSuffix)
        #expect(suffixURLs2.map(\.lastPathComponent) == ["DSC00456_3.JPG"])

        let outDataSuffix = try Data(contentsOf: suffixURLs1[0])
        let outSrcSuffix = try #require(CGImageSourceCreateWithData(outDataSuffix as CFData, nil))
        let outPropsSuffix = try #require(CGImageSourceCopyPropertiesAtIndex(outSrcSuffix, 0, nil) as? [String: Any])
        let outCG = try #require(CGImageSourceCreateImageAtIndex(outSrcSuffix, 0, nil))
        #expect(outCG.colorSpace?.name == CGColorSpace.sRGB)
        #expect(outCG.width == 260)
        #expect(outCG.height == 320)
        #expect((outPropsSuffix[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue == 1)
        #expect(outPropsSuffix[kCGImagePropertyGPSDictionary as String] != nil)
        #expect(outPropsSuffix[kCGImagePropertyIPTCDictionary as String] != nil)
        #expect(outPropsSuffix[kCGImagePropertyMakerAppleDictionary as String] != nil)
        let outMetaSuffix = try #require(CGImageSourceCopyMetadataAtIndex(outSrcSuffix, 0, nil))
        #expect((CGImageMetadataCopyStringValueWithPath(outMetaSuffix, nil, "xmp:Rating" as CFString) as String?) == "5")

        // 2. 保留原始檔名（覆蓋原檔）：直接覆寫 DSC00456.JPG 並保有 sRGB 與完整元資料
        let overwriteURLs = ExportDirectoryService.writeExportedItems([item], to: tempDir, mode: .preserveOriginal)
        #expect(overwriteURLs.map(\.lastPathComponent) == ["DSC00456.JPG"])

        let overwrittenData = try Data(contentsOf: originalFileURL)
        #expect(overwrittenData != rawData)
        let overSrc = try #require(CGImageSourceCreateWithData(overwrittenData as CFData, nil))
        let overProps = try #require(CGImageSourceCopyPropertiesAtIndex(overSrc, 0, nil) as? [String: Any])
        let overCG = try #require(CGImageSourceCreateImageAtIndex(overSrc, 0, nil))
        #expect(overCG.colorSpace?.name == CGColorSpace.sRGB)
        #expect(overCG.width == 260)
        #expect(overCG.height == 320)
        #expect(overProps[kCGImagePropertyGPSDictionary as String] != nil)
        #expect(overProps[kCGImagePropertyIPTCDictionary as String] != nil)
    }

    @Test func testSettingsOnlyArtworkRecordReExportPreservesCompleteMetadataAndFilename() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rawData = makeRichSamplePhotoData(orientation: 6)
        let parsed = ExifParserService.parseComplete(imageData: rawData)
        let doc = FrameDocument()
        let record = QuickImportView.makeExportedArtworkRecord(
            title: parsed.exif.cameraDisplayString,
            storagePolicy: .settingsOnly,
            assetLocalIdentifier: nil,
            thumbnailData: nil,
            previewImageData: nil,
            exportedImageData: nil,
            sourceImageData: rawData,
            document: doc,
            exif: parsed.exif,
            originalMetadata: parsed.originalMetadata,
            sourceFilename: "R0001234.JPG"
        )

        #expect(record.storagePolicy == .settingsOnly)
        #expect(record.exportedImageData == nil)
        #expect(record.sourceFilename == "R0001234.JPG")
        #expect(record.originalMetadata != nil)

        let items = ArtworkExportHelper.exportDirectoryItems(for: [record])
        #expect(items.count == 1)
        let written = ExportDirectoryService.writeExportedItems(items, to: tempDir, mode: .appendSuffix)
        #expect(written.map(\.lastPathComponent) == ["R0001234_2.JPG"])

        let outData = try Data(contentsOf: written[0])
        let src = try #require(CGImageSourceCreateWithData(outData as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any])
        let outCG = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        let gps = try #require(props[kCGImagePropertyGPSDictionary as String] as? [String: Any])
        let exif = try #require(props[kCGImagePropertyExifDictionary as String] as? [String: Any])
        #expect(outCG.colorSpace?.name == CGColorSpace.sRGB)
        #expect((exif[kCGImagePropertyExifColorSpace as String] as? NSNumber)?.intValue == 1)
        #expect(exif[kCGImagePropertyExifBodySerialNumber as String] as? String == "4B009988")
        #expect((gps[kCGImagePropertyGPSLatitudeRef as String] as? String) == "N")
    }
}
