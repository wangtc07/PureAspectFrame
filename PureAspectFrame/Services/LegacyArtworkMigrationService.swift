import Foundation
import SwiftData

/// 一次性清理舊版歷史作品資料（保留使用者既有畫布模板與手動老鏡庫）
public final class LegacyArtworkMigrationService: Sendable {
    public static let purgeKey = "has_purged_legacy_artworks_v1"

    @MainActor
    @discardableResult
    public static func purgeLegacyArtworksIfNeeded(
        in context: ModelContext,
        userDefaults: UserDefaults = .standard,
        processArguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Int {
        // UI 測試專用啟動容器會自行注入範例作品，不應被啟動遷移清掉
        if processArguments.contains(where: { $0.hasPrefix("-UITestScreen") }) {
            return 0
        }

        if userDefaults.bool(forKey: purgeKey) {
            return 0
        }

        let descriptor = FetchDescriptor<ArtworkRecord>()
        do {
            let existing = try context.fetch(descriptor)
            let deletedCount = existing.count
            for record in existing {
                context.delete(record)
            }
            if !existing.isEmpty {
                try context.save()
                ArtworkPreviewImageCache.clear()
            }
            userDefaults.set(true, forKey: purgeKey)
            return deletedCount
        } catch {
            return 0
        }
    }
}
