import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 首頁多選狀態模型
public struct ArtworkSelectionState: Sendable, Equatable {
    public var selectedIDs: Set<UUID> = []
    
    public init(selectedIDs: Set<UUID> = []) {
        self.selectedIDs = selectedIDs
    }
    
    public mutating func toggle(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    public mutating func select(_ id: UUID) {
        selectedIDs.insert(id)
    }

    public mutating func deselect(_ id: UUID) {
        selectedIDs.remove(id)
    }
    
    public mutating func selectAll(from allIDs: [UUID]) {
        selectedIDs = Set(allIDs)
    }
    
    public mutating func deselectAll() {
        selectedIDs.removeAll()
    }
    
    public func isAllSelected(of allIDs: [UUID]) -> Bool {
        !allIDs.isEmpty && selectedIDs.count == allIDs.count
    }

    public mutating func toggleSelectAll(from allIDs: [UUID]) {
        if isAllSelected(of: allIDs) {
            deselectAll()
        } else {
            selectAll(from: allIDs)
        }
    }
    
    public func isSelected(_ id: UUID) -> Bool {
        selectedIDs.contains(id)
    }
}

/// 作品導出輔助工具
public enum ArtworkExportHelper {
    public static func exportImage(for record: ArtworkRecord) -> PlatformImage? {
        if let data = record.exportedImageData, let img = PlatformImage(data: data) {
            return img
        }
        if let preview = record.previewImageData, let img = PlatformImage(data: preview) {
            return img
        }
        if let thumb = record.thumbnailData, let img = PlatformImage(data: thumb) {
            return img
        }
        return nil
    }
    
    public static func exportImages(for records: [ArtworkRecord]) -> [PlatformImage] {
        records.compactMap { exportImage(for: $0) }
    }

    /// 取得單件作品最高畫質渲染切片（優先使用完整儲存圖或依 sourceImageData 重繪設定與切割切片）
    public static func renderedSlices(for record: ArtworkRecord) -> [CGImage] {
        let doc = record.document
        let isSplit = (doc.layers.split?.count ?? 1) > 1
        if (record.storagePolicy == .settingsOnly || isSplit || record.exportedImageData == nil),
           let sourceData = record.sourceImageData,
           let sourceCG = ImageDecodingService.createOrientedCGImage(from: sourceData) {
            let crop = record.crops[record.id] ?? .identity
            let slices = PhotoFinish.slices(document: doc, photo: sourceCG, crop: crop, exif: record.exif)
            if !slices.isEmpty {
                return slices
            }
        }

        let fallbackData = record.exportedImageData ?? record.previewImageData ?? record.thumbnailData
        if let data = fallbackData,
           let cg = ImageDecodingService.createOrientedCGImage(from: data) {
            return [cg]
        }
        if let img = exportImage(for: record), let cg = cgImage(from: img) {
            return [cg]
        }
        return []
    }

    /// 建立保留完整原始照片資訊且使用全新檔名的暫存 JPEG 檔案清單（供 iOS 分享/存檔使用）
    public static func exportShareFileURLs(for records: [ArtworkRecord]) -> [URL] {
        var urls: [URL] = []
        for record in records {
            let slices = renderedSlices(for: record)
            for slice in slices {
                if let url = try? ExportShareService.writeShareJPEG(
                    image: slice,
                    exif: record.exif,
                    originalMetadata: record.originalMetadata
                ) {
                    urls.append(url)
                }
            }
        }
        return urls
    }

    /// 建立 macOS 依原檔名/後綴規則導出用項目清單
    public static func exportDirectoryItems(for records: [ArtworkRecord]) -> [ExportDirectoryService.ExportItem] {
        records.compactMap { record in
            let slices = renderedSlices(for: record)
            guard !slices.isEmpty else { return nil }
            let fallback = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return ExportDirectoryService.ExportItem(
                slices: slices,
                exif: record.exif,
                originalMetadata: record.originalMetadata,
                sourceFilename: record.sourceFilename,
                fallbackBaseFilename: (fallback.isEmpty || fallback == "Untitled") ? "PureAspectFrame" : fallback
            )
        }
    }

    private static func cgImage(from image: PlatformImage) -> CGImage? {
        #if canImport(UIKit)
        return image.cgImage
        #elseif canImport(AppKit)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }
}
