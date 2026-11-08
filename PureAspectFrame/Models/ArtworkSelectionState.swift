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
}
