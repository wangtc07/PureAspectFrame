import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PureAspectFrame

@MainActor
struct EditSessionExportTests {
    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func makeEntry(id: UUID = UUID()) -> PhotoEntry {
        let entry = PhotoEntry(
            id: id,
            pixelSize: CGSize(width: 1000, height: 800),
            assetLocalIdentifier: "test-\(id.uuidString)"
        )
        return entry
    }

    private enum MockExportError: Error {
        case simulatedFailure
    }

    @Test
    func testExportFailureDoesNotRecordAnyArtwork() async throws {
        let container = try makeContainer()
        let context = container.mainContext

        let entry1 = makeEntry()
        let entry2 = makeEntry()
        let session = EditSession(entries: [entry1, entry2])

        var renderedCount = 0
        do {
            try await session.export(
                .sns,
                recordingIn: context,
                renderSliceHandler: { _, _ in
                    renderedCount += 1
                    if renderedCount == 2 {
                        throw MockExportError.simulatedFailure
                    }
                    return [DemoImageProvider.makeDemoImage(width: 100, height: 100)]
                }
            )
            Issue.record("Export should have failed on second image")
        } catch {
            // Expected
        }

        let records = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(records.isEmpty, "當第二張渲染失敗時，全部相片皆不應寫入資料庫")
    }

    @Test
    func testExportSuccessCreatesRecordsAndUpsertsOnSubsequentExport() async throws {
        let container = try makeContainer()
        let context = container.mainContext

        let entry1 = makeEntry()
        let entry2 = makeEntry()
        let session = EditSession(entries: [entry1, entry2])

        // 第一次成功導出
        let urls = try await session.export(
            .sns,
            recordingIn: context,
            renderSliceHandler: { _, _ in
                [DemoImageProvider.makeDemoImage(width: 100, height: 100)]
            }
        )
        #expect(urls.count == 2)

        let initialRecords = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(initialRecords.count == 2, "全部成功時作品數應增加 2 筆")

        let batchID = session.batchID
        for record in initialRecords {
            #expect(record.batchID == batchID, "批次內所有作品應共用 batchID")
            #expect(record.id == entry1.id || record.id == entry2.id, "作品 id 應等於 entry id")
            #expect(record.thumbnailData != nil, "導出作品應自動生成列表縮圖 thumbnailData")
            #expect(record.previewImageData != nil, "導出作品應自動生成螢幕放大預覽 previewImageData")
        }

        // 第二次在同一個 session 再次導出 -> upsert，筆數仍為 2
        let secondURLs = try await session.export(
            .sns,
            recordingIn: context,
            renderSliceHandler: { _, _ in
                [DemoImageProvider.makeDemoImage(width: 100, height: 100)]
            }
        )
        #expect(secondURLs.count == 2)

        let subsequentRecords = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(subsequentRecords.count == 2, "同一個工作階段再次導出，作品筆數不變")

        // 離開不應保存或新增紀錄
        session.leave()
        let recordsAfterLeave = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(recordsAfterLeave.count == 2)
    }

    @Test
    func testSaveWithoutExportCreatesRecordWithThumbnailAndPreview() async throws {
        let container = try makeContainer()
        let context = container.mainContext

        let entry = makeEntry()
        let session = EditSession(entries: [entry])

        // 呼叫 save：儲存目前編輯但不導出（不生成分享 URL，直接寫入 SwiftData）
        try await session.save(
            recordingIn: context,
            renderSliceHandler: { _, _ in
                [DemoImageProvider.makeDemoImage(width: 400, height: 300)]
            }
        )

        let records = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(records.count == 1, "save 應在資料庫建立一筆作品紀錄")
        let saved = try #require(records.first)
        #expect(saved.id == entry.id)
        #expect(saved.thumbnailData != nil, "save 應生成 thumbnailData")
        #expect(saved.previewImageData != nil, "save 應生成 previewImageData")
    }

    @Test
    func testSaveAndExportRespectSettingsOnlyAndFullImagePoliciesFromDefaults() async throws {
        let container = try makeContainer()
        let context = container.mainContext

        let suiteName = "testEditSessionStoragePolicy_\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let entry = makeEntry()
        let session = EditSession(entries: [entry])

        // 1. UserDefaults 未設定（預設「僅保留設定」）時：save 不得寫入 exportedImageData
        try await session.save(
            recordingIn: context,
            userDefaults: isolatedDefaults,
            renderSliceHandler: { _, _ in
                [DemoImageProvider.makeDemoImage(width: 400, height: 300)]
            }
        )

        var records = try context.fetch(FetchDescriptor<ArtworkRecord>())
        var record = try #require(records.first)
        #expect(record.storagePolicy == .settingsOnly)
        #expect(record.exportedImageData == nil)

        // 2. 將使用者預設改為「保留輸出圖片」後再次導出：同筆紀錄須更新為 .fullImage 並寫入 exportedImageData
        isolatedDefaults.set(StoragePolicy.fullImage.rawValue, forKey: StoragePolicy.defaultStoragePolicyKey)
        _ = try await session.export(
            .sns,
            recordingIn: context,
            userDefaults: isolatedDefaults,
            renderSliceHandler: { _, _ in
                [DemoImageProvider.makeDemoImage(width: 400, height: 300)]
            }
        )

        records = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(records.count == 1)
        record = try #require(records.first)
        #expect(record.storagePolicy == .fullImage)
        let fullSizeBytes = try #require(record.exportedImageData?.count)
        #expect(fullSizeBytes > 0)
        #expect(record.diskSizeBytes >= Int64(fullSizeBytes))

        // 3. 切回「僅保留設定」後再儲存：同一筆紀錄應切回 .settingsOnly 並清除舊的 exportedImageData
        isolatedDefaults.set(StoragePolicy.settingsOnly.rawValue, forKey: StoragePolicy.defaultStoragePolicyKey)
        try await session.save(
            recordingIn: context,
            userDefaults: isolatedDefaults,
            renderSliceHandler: { _, _ in
                [DemoImageProvider.makeDemoImage(width: 400, height: 300)]
            }
        )

        records = try context.fetch(FetchDescriptor<ArtworkRecord>())
        record = try #require(records.first)
        #expect(record.storagePolicy == .settingsOnly)
        #expect(record.exportedImageData == nil)
    }
}
