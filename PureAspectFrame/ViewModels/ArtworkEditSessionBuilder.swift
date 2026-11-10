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
        // 優先順序 1：未加框原圖備份 (sourceImageData)
        if baseCG == nil, let sourceData = record.sourceImageData, let uiImg = UIImage(data: sourceData) {
            baseCG = uiImg.normalizedCGImage()
        }
        // 優先順序 2：預覽渲染圖 (displayPreviewData - 僅作極端防禦降級)
        if baseCG == nil, let data = record.displayPreviewData, let uiImg = UIImage(data: data) {
            baseCG = uiImg.normalizedCGImage()
        }
        #else
        if baseCG == nil, let sourceData = record.sourceImageData {
            baseCG = ImageDecodingService.createOrientedCGImage(from: sourceData)
        }
        if baseCG == nil, let data = record.displayPreviewData {
            baseCG = ImageDecodingService.createOrientedCGImage(from: data)
        }
        #endif
        let cg = baseCG ?? DemoImageProvider.makeDemoImage()

        let entry = PhotoEntry(
            id: record.id,
            pixelSize: CGSize(width: cg.width, height: cg.height),
            exif: record.exif,
            assetLocalIdentifier: record.assetLocalIdentifier,
            cgImage: cg,
            originalMetadata: record.originalMetadata,
            sourceFilename: record.sourceFilename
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

    /// 異步構建 EditSession（優先從系統相簿載入無邊框原圖，若無法取得則降級使用 sourceImageData）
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

                // 優先使用 requestImageDataAndOrientation 保證只回調一次並取得未加工原圖
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    var hasResumed = false
                    PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                        guard !hasResumed else { return }
                        hasResumed = true
                        if let data {
                            if record.originalMetadataData == nil,
                               let metaData = ExifParserService.extractOriginalMetadata(from: data)?.encodedJSONData() {
                                record.originalMetadataData = metaData
                            }
                            if let uiImg = UIImage(data: data) {
                                loadedCG = uiImg.normalizedCGImage()
                            }
                        }
                        continuation.resume()
                    }
                }

                // 備用：若 Data 未取得，使用 requestImage
                if loadedCG == nil {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        var hasResumed = false
                        PHImageManager.default().requestImage(
                            for: asset,
                            targetSize: PHImageManagerMaximumSize,
                            contentMode: .default,
                            options: options
                        ) { uiImg, info in
                            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                            if let uiImg, !isDegraded {
                                loadedCG = uiImg.normalizedCGImage()
                                if !hasResumed {
                                    hasResumed = true
                                    continuation.resume()
                                }
                            } else if isDegraded {
                                if loadedCG == nil, let uiImg {
                                    loadedCG = uiImg.normalizedCGImage()
                                }
                            } else {
                                if !hasResumed {
                                    hasResumed = true
                                    continuation.resume()
                                }
                            }
                        }
                    }
                }
            }
        }
        #endif

        return makeSession(for: record, fallbackImage: loadedCG)
    }
}
