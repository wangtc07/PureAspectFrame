import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
public final class EditSession {
    public private(set) var entries: [PhotoEntry]
    public var selectedPhotoID: PhotoEntry.ID?
    public private(set) var committed: EditSnapshot
    public private(set) var activeDraft: ToolDraft?
    public private(set) var undoStack: [EditSnapshot] = []
    public private(set) var redoStack: [EditSnapshot] = []

    public init(
        entries: [PhotoEntry] = [],
        document: FrameDocument = FrameDocument()
    ) {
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

    public var displayedScene: FrameScene {
        let entry = entries.first(where: { $0.id == selectedPhotoID }) ?? entries.first
        let size = entry?.pixelSize ?? CGSize(width: 1920, height: 1080)
        let crop = entry.map { crop(for: $0.id) } ?? .identity
        return FrameScene(
            document: displayedDocument,
            photoPixelSize: size,
            crop: crop,
            pixels: .sns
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
            pixels: pixels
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

    public func edit(_ update: (inout EditSnapshot) -> Void) {
        guard activeDraft != nil else { return }
        update(&activeDraft!.snapshot)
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
}
