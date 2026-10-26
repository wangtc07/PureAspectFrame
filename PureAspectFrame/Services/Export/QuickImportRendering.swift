import CoreGraphics
import Foundation

/// 快速導入跟編輯器共用同一套成品畫法，不再另外鋪一層舊畫布。
enum QuickImportRendering {
    private static var cachedDefault: FrameDocument?

    static func document(for template: FrameTemplate?) -> FrameDocument {
        if let template {
            return template.document
        }
        if let cachedDefault {
            return cachedDefault
        }
        let made = FrameTemplate(
            name: "預設",
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            footerSettings: FooterSettings(),
            splitSettings: SplitSettings()
        ).document
        cachedDefault = made
        return made
    }

    static func slices(document: FrameDocument, photo: CGImage, exif: ExifMetadata?) -> [CGImage] {
        PhotoFinish.slices(document: document, photo: photo, crop: .identity, exif: exif)
    }
}
