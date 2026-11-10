import Foundation
import SwiftData

/// 歷史輸出作品記錄模型 (SwiftData)
@Model
public final class ArtworkRecord {
    public var id: UUID
    public var title: String
    /// 儲存策略：保留輸出圖片 (fullImage) 或 僅保留設定 (settingsOnly)
    public var storagePolicyRaw: String
    /// 相片庫 PHAsset identifier 或檔案 Security-Scoped Bookmark
    public var assetLocalIdentifier: String?
    public var bookmarkData: Data?
    
    /// 預覽用小縮圖（方便列表秒開）
    @Attribute(.externalStorage)
    public var thumbnailData: Data?

    /// 螢幕預覽用圖（方便全螢幕放大預覽，長邊約 1800~2048px，保留高清細節同時節省空間）
    @Attribute(.externalStorage)
    public var previewImageData: Data?
    
    /// 完整渲染完成圖檔（當 policy == .fullImage 時存在）
    @Attribute(.externalStorage)
    public var exportedImageData: Data?

    /// 未加框、未加底欄之原始照片影像資料（供再編輯時還原，徹底防止二次邊框疊加）
    @Attribute(.externalStorage)
    public var sourceImageData: Data?
    
    /// 當時套用之完整設定 JSON
    public var settingsJSON: String
    
    /// 新增 v3 文件與裁切，以及批次 ID（Optional 以利 SwiftData 輕量遷移）
    public var documentJSON: String?
    public var cropJSON: String?
    public var batchID: UUID?
    
    /// 拍攝 EXIF 資訊 JSON
    public var exifJSON: String?

    /// 完整原始照片中繼資料封包 (Optional 以利 SwiftData 輕量遷移)
    public var originalMetadataData: Data?

    /// 原始相片檔名（含副檔名，供 macOS 覆蓋原檔或同名後綴命名使用；Optional 以利輕量遷移）
    public var sourceFilename: String?
    
    /// 佔用硬碟空間大約位元組數 (Bytes)
    public var diskSizeBytes: Int64
    
    /// 愛心 / 收藏狀態
    public var isFavorite: Bool = false
    
    public var createdAt: Date
    
    public init(
        id: UUID = UUID(),
        title: String = "Untitled",
        storagePolicy: StoragePolicy = .settingsOnly,
        assetLocalIdentifier: String? = nil,
        bookmarkData: Data? = nil,
        thumbnailData: Data? = nil,
        previewImageData: Data? = nil,
        exportedImageData: Data? = nil,
        sourceImageData: Data? = nil,
        settingsJSON: String = "{}",
        documentJSON: String? = nil,
        cropJSON: String? = nil,
        batchID: UUID? = nil,
        exifJSON: String? = nil,
        originalMetadataData: Data? = nil,
        sourceFilename: String? = nil,
        diskSizeBytes: Int64 = 0,
        isFavorite: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.storagePolicyRaw = storagePolicy.rawValue
        self.assetLocalIdentifier = assetLocalIdentifier
        self.bookmarkData = bookmarkData
        self.thumbnailData = thumbnailData
        self.previewImageData = previewImageData
        self.exportedImageData = exportedImageData
        self.sourceImageData = sourceImageData
        self.settingsJSON = settingsJSON
        self.documentJSON = documentJSON
        self.cropJSON = cropJSON
        self.batchID = batchID
        self.exifJSON = exifJSON
        self.originalMetadataData = originalMetadataData
        self.sourceFilename = sourceFilename
        self.diskSizeBytes = diskSizeBytes
        self.isFavorite = isFavorite
        self.createdAt = createdAt
    }
    
    public var storagePolicy: StoragePolicy {
        StoragePolicy(rawValue: storagePolicyRaw) ?? .settingsOnly
    }

    /// 依優先順序回傳最適合作為放大的預覽圖（previewImageData -> exportedImageData -> thumbnailData）
    public var displayPreviewData: Data? {
        previewImageData ?? exportedImageData ?? thumbnailData
    }

    public var exif: ExifMetadata {
        if let json = exifJSON, let data = json.data(using: .utf8),
           let meta = try? JSONDecoder().decode(ExifMetadata.self, from: data) {
            return meta
        }
        return ExifMetadata()
    }

    public var originalMetadata: OriginalImageMetadata? {
        OriginalImageMetadata.decode(from: originalMetadataData)
    }

    public var document: FrameDocument {
        if let json = documentJSON, let data = json.data(using: .utf8),
           let doc = try? JSONDecoder().decode(FrameDocument.self, from: data) {
            return doc
        }
        if let data = settingsJSON.data(using: .utf8),
           let migrated = try? LegacyV1.migrate(data) {
            return migrated.document
        }
        return FrameDocument()
    }

    public var crops: [UUID: CropTransform] {
        if let json = cropJSON, let data = json.data(using: .utf8),
           let map = try? JSONDecoder().decode([UUID: CropTransform].self, from: data) {
            return map
        }
        if let data = settingsJSON.data(using: .utf8),
           let migrated = try? LegacyV1.migrate(data) {
            return [id: migrated.crop]
        }
        return [id: .identity]
    }

    public func setSnapshot(document: FrameDocument, crops: [UUID: CropTransform]) {
        if let data = try? JSONEncoder().encode(document) {
            self.documentJSON = String(decoding: data, as: UTF8.self)
        }
        if let data = try? JSONEncoder().encode(crops) {
            self.cropJSON = String(decoding: data, as: UTF8.self)
        }
    }
}
