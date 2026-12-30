import CoreGraphics
import Foundation
import Observation
import SwiftData

@MainActor
@Observable
public final class EditSession {
    public let batchID: UUID
    public private(set) var entries: [PhotoEntry]
    public var selectedPhotoID: PhotoEntry.ID?
    public private(set) var committed: EditSnapshot
    public private(set) var activeDraft: ToolDraft?
    public private(set) var undoStack: [EditSnapshot] = []
    public private(set) var redoStack: [EditSnapshot] = []

    public init(
        entries: [PhotoEntry] = [],
        document: FrameDocument = FrameDocument(),
        batchID: UUID = UUID()
    ) {
        self.batchID = batchID
        self.entries = entries
        self.selectedPhotoID = entries.first?.id
        var initialCrops: [PhotoEntry.ID: CropTransform] = [:]
        for entry in entries {
            initialCrops[entry.id] = .identity
        }
        self.committed = EditSnapshot(document: document, crops: initialCrops)
    }

    public var hasActiveToolDraft: Bool {
        activeDraft != nil
    }

    public var canUndo: Bool {
        !hasActiveToolDraft && !undoStack.isEmpty
    }

    public var canRedo: Bool {
        !hasActiveToolDraft && !redoStack.isEmpty
    }

    public var displayedDocument: FrameDocument {
        activeDraft?.snapshot.document ?? committed.document
    }

    public var currentEntry: PhotoEntry? {
        entries.first(where: { $0.id == selectedPhotoID }) ?? entries.first
    }

    public var displayedScene: FrameScene {
        let entry = entries.first(where: { $0.id == selectedPhotoID }) ?? entries.first
        let size = entry?.pixelSize ?? CGSize(width: 1920, height: 1080)
        let crop = entry.map { crop(for: $0.id) } ?? .identity
        return FrameScene(
            document: displayedDocument,
            photoPixelSize: size,
            crop: crop,
            pixels: .sns,
            exif: entry?.exif
        )
    }

    public func crop(for id: PhotoEntry.ID) -> CropTransform {
        activeDraft?.snapshot.crops[id] ?? committed.crops[id] ?? .identity
    }

    public func editCrop(for id: PhotoEntry.ID, _ update: (inout CropTransform) -> Void) {
        if activeDraft != nil {
            var c = crop(for: id)
            update(&c)
            activeDraft!.snapshot.crops[id] = c
        } else {
            var c = crop(for: id)
            update(&c)
            committed.crops[id] = c
        }
    }

    public func receive(exif: ExifMetadata, for id: PhotoEntry.ID) {
        if let idx = entries.firstIndex(where: { $0.id == id }) {
            entries[idx].exif = exif
        }
    }

    /// 裁切用：只轉相片內容（quarterTurns），顯示窗／圖片比例直橫不變，保留縮放。
    public func rotateSelectedPhoto() {
        guard let id = selectedPhotoID else { return }
        let entry = entries.first(where: { $0.id == id })
        let nativeAspect: Double = {
            guard let size = entry?.pixelSize, size.height > 0 else { return 1 }
            return Double(size.width) / Double(size.height)
        }()
        let before = crop(for: id)
        let remapped = before.remappedAfterPhotoRotate90Clockwise()
        let orientedAspect = remapped.orientedPixelAspect(nativeAspect: nativeAspect)
        let shown = scene(for: id)
        let adjustment = authoringCropAdjustment(
            display: shown.display,
            panInScenePixels: .zero,
            compositionQuarterTurns: shown.compositionQuarterTurns
        )
        let clamped = invertCropTransform(
            currentCrop: remapped,
            display: adjustment.display,
            pixelAspect: orientedAspect,
            panTranslation: .zero,
            pinchFactor: 1.0
        )
        editCrop(for: id) { $0 = clamped }
    }

    /// 基礎控制「旋轉」：整張構圖（邊框＋資訊＋相片）一起轉 90°，相對位置不變。
    public func rotateComposition90Clockwise() {
        edit { snapshot in
            snapshot.document.compositionQuarterTurns =
                (snapshot.document.compositionQuarterTurns + 1) % 4
        }
    }

    public func scene(for id: PhotoEntry.ID, format: SceneFormat = .sns) -> FrameScene {
        guard let entry = entries.first(where: { $0.id == id }) else {
            return displayedScene
        }
        let pixels: ScenePixels
        switch format {
        case .original:
            pixels = .longEdge(Int(max(entry.pixelSize.width, entry.pixelSize.height)))
        case .sns:
            pixels = .sns
        }
        return FrameScene(
            document: displayedDocument,
            photoPixelSize: entry.pixelSize,
            crop: crop(for: id),
            pixels: pixels,
            exif: entry.exif
        )
    }

    public func enter(_ target: ToolTarget) {
        var draftSnapshot = committed
        switch target {
        case .new(let kind):
            switch kind {
            case .border:
                _ = try? draftSnapshot.document.layers.addBorder(
                    color: .white,
                    sizing: .equal(Percent(5))
                )
            case .info(let slot):
                let targetSlot = slot ?? InfoSlot.allCases.first(where: { draftSnapshot.document.layers.infos[$0] == nil }) ?? .frameBottom
                draftSnapshot.document.layers.setInfo(
                    InfoBar(spacing: Percent(0), regions: []),
                    at: targetSlot
                )
            case .split:
                draftSnapshot.document.layers.setSplit(
                    SplitLayer(count: 2, gap: .custom(Percent(1)))
                )
            }
        case .existing:
            break
        case .photo:
            break
        }
        activeDraft = ToolDraft(target: target, snapshot: draftSnapshot)
    }

    public func beginOption() {
        guard activeDraft != nil else { return }
        activeDraft!.optionCheckpoint = activeDraft!.snapshot
    }

    public func setOutput(_ output: OutputSettings) {
        committed.document.output = output
        activeDraft?.snapshot.document.output = output
    }

    public func edit(_ update: (inout EditSnapshot) -> Void) {
        if activeDraft == nil {
            activeDraft = ToolDraft(target: .photo, snapshot: committed)
        }
        update(&activeDraft!.snapshot)
    }

    /// 把正在編的資訊列換到另一個位置，並讓草稿目標跟著新位置，才能連續改。
    @discardableResult
    public func moveInfo(from source: InfoSlot, to destination: InfoSlot) -> ToolTarget? {
        guard source != destination else { return activeDraft?.target }
        var moved = false
        edit { snapshot in
            guard let bar = snapshot.document.layers.infos[source] else { return }
            if let other = snapshot.document.layers.infos[destination] {
                snapshot.document.layers.setInfo(other, at: source)
            } else {
                snapshot.document.layers.removeInfo(source)
            }
            snapshot.document.layers.setInfo(bar, at: destination)
            moved = true
        }
        guard moved else { return activeDraft?.target }
        let updated: ToolTarget
        switch activeDraft?.target {
        case .new:
            updated = .new(.info(destination))
        case .photo, .existing, .none:
            updated = .existing(.info(destination))
        }
        activeDraft?.target = updated
        return updated
    }

    public func confirmOption() {
        guard activeDraft != nil else { return }
        activeDraft!.optionCheckpoint = nil
    }

    public func cancelOption() {
        guard let checkpoint = activeDraft?.optionCheckpoint else { return }
        activeDraft!.snapshot = checkpoint
        activeDraft!.optionCheckpoint = nil
    }

    public func commit() {
        guard let draft = activeDraft else { return }
        if draft.snapshot != committed {
            undoStack.append(committed)
            committed = draft.snapshot
            redoStack.removeAll()
        }
        activeDraft = nil
    }

    public func cancel() {
        activeDraft = nil
    }

    public func undo() {
        guard canUndo, let previous = undoStack.popLast() else { return }
        redoStack.append(committed)
        committed = previous
    }

    public func redo() {
        guard canRedo, let next = redoStack.popLast() else { return }
        undoStack.append(committed)
        committed = next
    }

    public func leave() {
        activeDraft = nil
    }

    private struct RenderedEntryResult {
        let entry: PhotoEntry
        let slices: [CGImage]
        let thumbnailData: Data?
        let previewImageData: Data?
    }

    private func renderEntries(
        format: ExportFormat,
        renderSliceHandler: ((FrameScene, CGImage?) async throws -> [CGImage])?
    ) async throws -> [RenderedEntryResult] {
        var results: [RenderedEntryResult] = []
        for entry in entries {
            let pixels = entry.cgImage.map {
                PhotoFinish.pixels(
                    document: displayedDocument,
                    photoPixelSize: CGSize(width: $0.width, height: $0.height)
                )
            } ?? ExportFormat.sns.pixels(for: displayedDocument, photoPixelSize: entry.pixelSize)
            let scene = FrameScene(
                document: displayedDocument,
                photoPixelSize: entry.pixelSize,
                crop: crop(for: entry.id),
                pixels: pixels,
                exif: entry.exif
            )
            let slices: [CGImage]
            if let customHandler = renderSliceHandler {
                slices = try await customHandler(scene, entry.cgImage)
            } else if let photo = entry.cgImage {
                slices = PhotoFinish.slices(
                    document: displayedDocument,
                    photo: photo,
                    crop: crop(for: entry.id),
                    exif: entry.exif
                )
            } else {
                slices = try await ExportRenderer.render(
                    scene: scene,
                    assets: [entry.cgImage],
                    format: format
                )
            }
            guard let firstSlice = slices.first else {
                throw ExportError.imageGenerationFailed
            }

            let thumb = ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 512, compressionQuality: 0.75)
            let preview = ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 2048, compressionQuality: 0.82)
            results.append(RenderedEntryResult(
                entry: entry,
                slices: slices,
                thumbnailData: thumb,
                previewImageData: preview
            ))
        }
        return results
    }

    private func upsertRecords(
        from results: [RenderedEntryResult],
        in context: ModelContext,
        storagePolicy: StoragePolicy
    ) throws {
        for item in results {
            let entryID = item.entry.id
            let descriptor = FetchDescriptor<ArtworkRecord>(
                predicate: #Predicate<ArtworkRecord> { $0.id == entryID }
            )
            let existing = try context.fetch(descriptor).first
            let record: ArtworkRecord
            let cameraTitle = item.entry.exif?.cameraDisplayString
            let defaultTitle = (cameraTitle?.isEmpty == false) ? cameraTitle! : "已儲存作品"

            if let found = existing {
                record = found
                if record.title == "Untitled" {
                    record.title = defaultTitle
                }
            } else {
                record = ArtworkRecord(
                    id: entryID,
                    title: defaultTitle,
                    storagePolicy: storagePolicy,
                    assetLocalIdentifier: item.entry.assetLocalIdentifier,
                    thumbnailData: item.thumbnailData,
                    previewImageData: item.previewImageData,
                    batchID: batchID
                )
                context.insert(record)
            }

            if let localId = item.entry.assetLocalIdentifier {
                record.assetLocalIdentifier = localId
            }
            if let sourceFilename = item.entry.sourceFilename, !sourceFilename.isEmpty {
                record.sourceFilename = sourceFilename
            }
            if let originalMetadataData = item.entry.originalMetadata?.encodedJSONData() {
                record.originalMetadataData = originalMetadataData
            }
            if record.sourceImageData == nil, let sourceCG = item.entry.cgImage {
                let sourceData = ArtworkImageCacheService.makeJPEG(from: sourceCG, maxDimension: 2560, compressionQuality: 0.85)
                record.sourceImageData = sourceData
            }

            let exportedData: Data? = (storagePolicy == .fullImage)
                ? item.slices.first.flatMap { ArtworkImageCacheService.makeJPEG(from: $0, maxDimension: 3840, compressionQuality: 0.9) }
                : nil

            record.storagePolicyRaw = storagePolicy.rawValue
            record.batchID = batchID
            record.thumbnailData = item.thumbnailData
            record.previewImageData = item.previewImageData
            record.exportedImageData = exportedData
            record.diskSizeBytes = Int64(
                (exportedData?.count ?? 0)
                + (item.thumbnailData?.count ?? 0)
                + (item.previewImageData?.count ?? 0)
                + (record.sourceImageData?.count ?? 0)
            )
            if let exif = item.entry.exif, let data = try? JSONEncoder().encode(exif) {
                record.exifJSON = String(data: data, encoding: .utf8)
            }
            record.setSnapshot(
                document: displayedDocument,
                crops: [entryID: crop(for: entryID)]
            )
        }
        try context.save()
    }

    /// 儲存目前編輯至 SwiftData (包含列表縮圖與放大預覽圖)，但不導出分享
    public func save(
        recordingIn context: ModelContext,
        storagePolicy: StoragePolicy? = nil,
        userDefaults: UserDefaults = .standard,
        renderSliceHandler: ((FrameScene, CGImage?) async throws -> [CGImage])? = nil
    ) async throws {
        guard !entries.isEmpty else { return }
        let resolvedPolicy = storagePolicy ?? StoragePolicy.currentDefault(userDefaults: userDefaults)
        let results = try await renderEntries(format: .sns, renderSliceHandler: renderSliceHandler)
        try upsertRecords(from: results, in: context, storagePolicy: resolvedPolicy)
    }

    /// 批次匯出所有照片，全部成功才在同一個交易中 upsert 寫入 SwiftData
    @discardableResult
    public func export(
        _ format: ExportFormat = .sns,
        recordingIn context: ModelContext,
        storagePolicy: StoragePolicy? = nil,
        userDefaults: UserDefaults = .standard,
        renderSliceHandler: ((FrameScene, CGImage?) async throws -> [CGImage])? = nil
    ) async throws -> [URL] {
        guard !entries.isEmpty else { return [] }
        let resolvedPolicy = storagePolicy ?? StoragePolicy.currentDefault(userDefaults: userDefaults)

        // 1. 全部相片預先渲染
        let results = try await renderEntries(format: format, renderSliceHandler: renderSliceHandler)

        // 2. 寫入暫存檔（包含完整原始照片中繼資料）
        var renderedFileURLs: [URL] = []
        for item in results {
            for slice in item.slices {
                let url = try ExportShareService.writeShareJPEG(
                    image: slice,
                    exif: item.entry.exif,
                    originalMetadata: item.entry.originalMetadata
                )
                renderedFileURLs.append(url)
            }
        }

        // 3. 全部成功，在同一個交易中執行 upsert
        try upsertRecords(from: results, in: context, storagePolicy: resolvedPolicy)
        return renderedFileURLs
    }

    /// 批次渲染並寫入作品庫紀錄後，直接回傳供 macOS 依原檔名/後綴設定寫出之 ExportItem 清單
    public func exportDirectoryItems(
        _ format: ExportFormat = .sns,
        recordingIn context: ModelContext,
        storagePolicy: StoragePolicy? = nil,
        userDefaults: UserDefaults = .standard,
        renderSliceHandler: ((FrameScene, CGImage?) async throws -> [CGImage])? = nil
    ) async throws -> [ExportDirectoryService.ExportItem] {
        guard !entries.isEmpty else { return [] }
        let resolvedPolicy = storagePolicy ?? StoragePolicy.currentDefault(userDefaults: userDefaults)
        let results = try await renderEntries(format: format, renderSliceHandler: renderSliceHandler)
        try upsertRecords(from: results, in: context, storagePolicy: resolvedPolicy)
        return results.map { item in
            let fallback = item.entry.exif?.cameraDisplayString
            return ExportDirectoryService.ExportItem(
                slices: item.slices,
                exif: item.entry.exif,
                originalMetadata: item.entry.originalMetadata,
                sourceFilename: item.entry.sourceFilename,
                fallbackBaseFilename: (fallback?.isEmpty == false) ? fallback! : "PureAspectFrame"
            )
        }
    }
}

extension EditSession: Identifiable {
    public var id: UUID { batchID }
}

