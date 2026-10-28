import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Photos)
import Photos
#endif

/// 負責將歷史儲存作品 (ArtworkRecord) 重建為即時可編輯之 EditSession
@MainActor
public enum ArtworkEditSessionBuilder {
    /// 同步構建 EditSession（使用給定的 CGImage，適合單元測試或已有解碼圖片時使用）
    public static func makeSession(
        for record: ArtworkRecord,
        fallbackImage: CGImage? = nil
    ) -> EditSession {
        var baseCG = fallbackImage
        #if canImport(UIKit)
        if baseCG == nil, let data = record.displayPreviewData, let uiImg = UIImage(data: data) {
            baseCG = uiImg.normalizedCGImage()
        }
        #endif
        let cg = baseCG ?? DemoImageProvider.makeDemoImage()

        let entry = PhotoEntry(
            id: record.id,
            pixelSize: CGSize(width: cg.width, height: cg.height),
            exif: record.exif,
            assetLocalIdentifier: record.assetLocalIdentifier,
            cgImage: cg
        )

        let session = EditSession(
            entries: [entry],
            document: record.document,
            batchID: record.batchID ?? UUID()
        )

        if let crop = record.crops[record.id] {
            session.editCrop(for: record.id) { $0 = crop }
        }

        return session
    }

    /// 異步構建 EditSession（優先從系統相簿載入無邊框原圖，若無法取得則降級使用預覽圖）
    public static func makeSessionAsync(
        for record: ArtworkRecord,
        fallbackImage: CGImage? = nil
    ) async -> EditSession {
        var loadedCG = fallbackImage

        #if canImport(Photos) && canImport(UIKit)
        if loadedCG == nil, let localId = record.assetLocalIdentifier {
            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
            if let asset = fetchResult.firstObject {
                let options = PHImageRequestOptions()
                options.version = .current
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .highQualityFormat
                options.isSynchronous = false

                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    PHImageManager.default().requestImage(
                        for: asset,
                        targetSize: PHImageManagerMaximumSize,
                        contentMode: .default,
                        options: options
                    ) { uiImg, _ in
                        if let uiImg {
                            loadedCG = uiImg.normalizedCGImage()
                        }
                        continuation.resume()
                    }
                }
            }
        }
        #endif

        return makeSession(for: record, fallbackImage: loadedCG)
    }
}
