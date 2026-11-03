import Testing
import Foundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif
@testable import PureAspectFrame

struct ShareExtensionWorkflowTests {
    @Test func testQuickImportDeepLinkValidation() {
        let validURL = URL(string: "pureaspectframe://quick-import")!
        let validURLWithParams = URL(string: "pureaspectframe://quick-import?source=photos")!
        let invalidScheme = URL(string: "myapp://quick-import")!
        let invalidHost = URL(string: "pureaspectframe://settings")!
        let webURL = URL(string: "https://wangtc.org/pureaspectframe")!

        #expect(ShareHandoffStore.isQuickImportDeepLink(validURL) == true)
        #expect(ShareHandoffStore.isQuickImportDeepLink(validURLWithParams) == true)
        #expect(ShareHandoffStore.isQuickImportDeepLink(invalidScheme) == false)
        #expect(ShareHandoffStore.isQuickImportDeepLink(invalidHost) == false)
        #expect(ShareHandoffStore.isQuickImportDeepLink(webURL) == false)
    }

    @Test func testShareHandoffStoreSaveAndConsume() throws {
        let store = ShareHandoffStore.shared
        _ = store.consumePendingPayload() // 清空可能殘留的狀態
        #expect(store.hasPendingPayload == false)

        // 建立測試假圖與 EXIF
        let testImage = DemoImageProvider.makeDemoImage(width: 200, height: 200)
        #if canImport(UIKit)
        let uiImg = UIImage(cgImage: testImage)
        let data = try #require(uiImg.jpegData(compressionQuality: 0.9))
        #else
        let data = Data([0xFF, 0xD8, 0xFF, 0xE0])
        #endif

        let testExif = ExifMetadata(
            make: "Leica",
            model: "M11",
            lensModel: "Summilux-M 35mm f/1.4 ASPH.",
            focalLength: 35.0,
            fNumber: 1.4,
            shutterSpeed: "1/500s",
            iso: 64
        )

        let payload = ShareHandoffPayload(imageData: data, exif: testExif)
        try store.save(payload: payload)

        #expect(store.hasPendingPayload == true)

        let consumed = try #require(store.consumePendingPayload())
        #expect(consumed.imageData == data)
        #expect(consumed.exif?.make == "Leica")
        #expect(consumed.exif?.model == "M11")
        #expect(consumed.exif?.fNumber == 1.4)

        // 消費後狀態應重置
        #expect(store.hasPendingPayload == false)
        #expect(store.consumePendingPayload() == nil)
    }
}
