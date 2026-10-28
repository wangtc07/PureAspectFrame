import CoreGraphics
import Foundation
import Testing
@testable import PureAspectFrame

@MainActor
struct EditSessionUndoTests {
    private let landscape = CGSize(width: 6000, height: 4000)
    private let portrait = CGSize(width: 4000, height: 6000)

    @Test func optionAdjustment100DragsDoesNotAddToHistoryUntilToolCommit() throws {
        let photo = PhotoEntry(pixelSize: landscape)
        let session = EditSession(entries: [photo])
        session.enter(.new(.border))

        let borderID = try #require(session.displayedDocument.layers.borders.first?.id)

        session.beginOption()
        for i in 1...100 {
            session.edit { snapshot in
                try? snapshot.document.layers.setSizing(.equal(Percent(Double(i % 40 + 1))), on: borderID)
            }
        }
        session.confirmOption()

        #expect(session.undoStack.count == 0)
        #expect(!session.canUndo)

        session.commit()

        #expect(session.undoStack.count == 1)
        #expect(session.canUndo)
        #expect(!session.hasActiveToolDraft)
    }

    @Test func optionCancelRevertsToOptionCheckpointWhileKeepingPriorConfirmedOptions() throws {
        var stack = LayerStack()
        let initialBorderID = try stack.addBorder(color: .white, sizing: .equal(Percent(5)))
        let doc = FrameDocument(layers: stack)
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)], document: doc)

        session.enter(.existing(.border(initialBorderID)))

        // Option 1: change color to red and confirm
        session.beginOption()
        session.edit { snapshot in
            snapshot.document.layers.setAppearance(
                color: RGBColor(red: 1, green: 0, blue: 0),
                opacity: 1,
                on: initialBorderID
            )
        }
        session.confirmOption()

        // Option 2: change width to 20% then cancel
        session.beginOption()
        session.edit { snapshot in
            try? snapshot.document.layers.setSizing(.equal(Percent(20)), on: initialBorderID)
        }
        session.cancelOption()

        let draftBorder = try #require(session.displayedDocument.layers.border(initialBorderID))
        #expect(draftBorder.sizing == .equal(Percent(5)))
        #expect(draftBorder.color == RGBColor(red: 1, green: 0, blue: 0))

        session.commit()
        let committedBorder = try #require(session.committed.document.layers.border(initialBorderID))
        #expect(committedBorder.sizing == .equal(Percent(5)))
        #expect(committedBorder.color == RGBColor(red: 1, green: 0, blue: 0))
    }

    @Test func toolCancelRevertsCommittedAndNewBorderCountUnchanged() throws {
        var stack = LayerStack()
        _ = try stack.addBorder(color: .white, sizing: .equal(Percent(5)))
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)], document: FrameDocument(layers: stack))

        session.enter(.new(.border))
        #expect(session.displayedDocument.layers.borders.count == 2)
        #expect(session.committed.document.layers.borders.count == 1)

        session.cancel()
        #expect(!session.hasActiveToolDraft)
        #expect(session.committed.document.layers.borders.count == 1)
        #expect(session.displayedDocument.layers.borders.count == 1)
        #expect(session.undoStack.count == 0)
    }

    @Test func commitClearsRedoStack() throws {
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)])
        session.enter(.new(.border))
        session.commit()
        #expect(session.undoStack.count == 1)

        session.undo()
        #expect(session.canRedo)
        #expect(session.redoStack.count == 1)

        session.enter(.new(.border))
        session.commit()
        #expect(session.redoStack.isEmpty)
        #expect(!session.canRedo)
    }

    @Test func undoDisabledWhileInToolDraft() throws {
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)])
        session.enter(.new(.border))
        session.commit()
        #expect(session.canUndo)

        session.enter(.photo)
        #expect(!session.canUndo)
        #expect(!session.canRedo)

        session.undo()
        #expect(session.undoStack.count == 1)

        session.cancel()
        #expect(session.canUndo)
    }

    @Test func displayedSceneReflectsDraftImmediately() throws {
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)])
        #expect(session.displayedScene.ringFrames.isEmpty)

        session.enter(.new(.border))
        #expect(session.displayedScene.ringFrames.count == 1)

        session.cancel()
        #expect(session.displayedScene.ringFrames.isEmpty)
    }

    @Test func noChangeCommitDoesNotAddToUndoStack() throws {
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)])
        session.enter(.photo)
        session.commit()
        #expect(session.undoStack.isEmpty)
    }

    @Test func batchMultiPhotoImportAndIdentityCropAndNoDemoExif() throws {
        let entry1 = PhotoEntry(pixelSize: landscape)
        let entry2 = PhotoEntry(pixelSize: portrait)
        let session = EditSession(entries: [entry1, entry2])

        #expect(session.entries.count == 2)
        #expect(session.entries[0].exif == nil)
        #expect(session.entries[1].exif == nil)
        #expect(session.crop(for: entry1.id) == CropTransform.identity)
        #expect(session.crop(for: entry2.id) == CropTransform.identity)

        session.receive(exif: ExifMetadata(make: "Sony", model: "ILCE-7RM5"), for: entry1.id)
        #expect(session.entries[0].exif?.make == "Sony")
        #expect(session.entries[1].exif == nil)
    }

    @Test func rotateSelectedPhotoKeepsCropScaleAndDisplayWindow() throws {
        let photo = solidPhoto(width: 60, height: 40)
        let entry = PhotoEntry(
            pixelSize: CGSize(width: photo.width, height: photo.height),
            cgImage: photo
        )
        let session = EditSession(entries: [entry])
        session.enter(.photo)
        session.edit { snapshot in
            snapshot.document.layers.photo.imageRatio = .r4x5
            snapshot.document.layers.photo.ratioRotated = false
        }
        session.editCrop(for: entry.id) { crop in
            crop = CropTransform(scale: 2.5, offsetX: 0.12, offsetY: -0.08)
        }
        let displayBefore = session.scene(for: entry.id).display

        session.rotateSelectedPhoto()

        let crop = session.crop(for: entry.id)
        let displayAfter = session.scene(for: entry.id).display
        #expect(abs(crop.scale - 2.5) < 0.001)
        #expect(crop.quarterTurns == 1)
        #expect(session.entries[0].pixelSize == CGSize(width: 60, height: 40))
        #expect(session.displayedDocument.layers.photo.imageRatio == .r4x5)
        #expect(session.displayedDocument.layers.photo.ratioRotated == false)
        #expect(displayAfter == displayBefore)
        #expect(session.scene(for: entry.id).contentQuarterTurns == 1)

        let remapped = CropTransform(scale: 2.5, offsetX: 0.12, offsetY: -0.08)
            .remappedAfterPhotoRotate90Clockwise()
        #expect(abs(remapped.offsetX - 0.08) < 0.001)
        #expect(abs(remapped.offsetY - 0.12) < 0.001)
        #expect(remapped.quarterTurns == 1)
    }

    @Test func rotateCompositionKeepsPhotoRelativeToBorder() throws {
        var stack = LayerStack()
        _ = try stack.addBorder(
            color: .white,
            sizing: .ratio(RatioSizing(
                aspect: .r3x2,
                minimum: EdgeValues(top: Percent(5), bottom: Percent(5), left: Percent(8), right: Percent(2)),
                role: .drives,
                rotated: false
            ))
        )
        let session = EditSession(
            entries: [PhotoEntry(pixelSize: landscape)],
            document: FrameDocument(layers: stack)
        )
        session.enter(.photo)
        session.edit { snapshot in
            snapshot.document.layers.photo.imageRatio = .r4x5
            snapshot.document.layers.photo.ratioRotated = false
        }
        let before = session.displayedScene
        let insetLeft = before.display.x - before.canvasSize.x
        let insetTop = before.display.y - before.canvasSize.y
        let insetRight = before.canvasSize.maxX - before.display.maxX
        let insetBottom = before.canvasSize.maxY - before.display.maxY

        session.rotateComposition90Clockwise()

        let after = session.displayedScene
        #expect(session.displayedDocument.compositionQuarterTurns == 1)
        #expect(session.displayedDocument.layers.photo.ratioRotated == false)
        #expect(session.crop(for: session.entries[0].id).quarterTurns == 0)
        #expect(after.canvasSize.width == before.canvasSize.height)
        #expect(after.canvasSize.height == before.canvasSize.width)
        // 順時針後：新上邊距＝舊左邊距，新右邊距＝舊上邊距…
        #expect(after.display.y - after.canvasSize.y == insetLeft)
        #expect(after.canvasSize.maxX - after.display.maxX == insetTop)
        #expect(after.canvasSize.maxY - after.display.maxY == insetRight)
        #expect(after.display.x - after.canvasSize.x == insetBottom)
    }

    @Test func photoRatioRotateTogglesOrientationOnly() throws {
        let session = EditSession(entries: [PhotoEntry(pixelSize: landscape)])
        session.enter(.photo)
        session.edit { snapshot in
            snapshot.document.layers.photo.imageRatio = .r3x2
            snapshot.document.layers.photo.ratioRotated = false
        }
        #expect(session.displayedDocument.layers.photo.imageRatio.widthOverHeight(photoAspect: 1.5) == 1.5)
        session.edit { snapshot in
            snapshot.document.layers.photo.ratioRotated.toggle()
        }
        #expect(session.displayedDocument.layers.photo.ratioRotated)
        let aspect = session.displayedDocument.layers.photo.imageRatio.widthOverHeight(
            photoAspect: 1.5,
            rotated: true
        )
        #expect(abs(aspect - 2.0 / 3.0) < 1e-9)
        #expect(session.displayedDocument.layers.photo.imageRatio == .r3x2)
    }

    @Test func w8TwoPhotosShareDocumentAndIndependentCrops() throws {
        var stack = LayerStack()
        _ = try stack.addBorder(color: .white, sizing: .ratio(RatioSizing(
            aspect: .r1x1,
            minimum: EdgeValues(top: Percent(5), bottom: Percent(5), left: Percent(5), right: Percent(5)),
            role: .drives
        )))
        let doc = FrameDocument(layers: stack)
        let entry1 = PhotoEntry(pixelSize: landscape)
        let entry2 = PhotoEntry(pixelSize: portrait)
        let session = EditSession(entries: [entry1, entry2], document: doc)

        session.editCrop(for: entry2.id) { crop in
            crop = CropTransform(scale: 4, offsetX: 0.1, offsetY: -0.1)
        }

        #expect(session.crop(for: entry1.id) == CropTransform.identity)
        #expect(session.crop(for: entry2.id).scale == 4)

        let scene1 = session.scene(for: entry1.id, format: .sns)
        let scene2 = session.scene(for: entry2.id, format: .sns)

        #expect(scene1.canvasSize == PixelRect(x: 0, y: 0, width: 1080, height: 1080))
        #expect(scene2.canvasSize == PixelRect(x: 0, y: 0, width: 1080, height: 1080))
        #expect(scene1.display == PixelRect(x: 54, y: 54, width: 972, height: 648))
        #expect(scene2.display == PixelRect(x: 216, y: 54, width: 648, height: 972))
    }

    @Test func infoSlotCanBeMovedTwiceAndTheDraftFollows() {
        var layers = LayerStack()
        layers.setInfo(InfoBar(spacing: Percent(2), regions: []), at: .frameBottom)
        let session = EditSession(document: FrameDocument(layers: layers))
        session.enter(.existing(.info(.frameBottom)))

        let stale = ToolTarget.existing(.info(.frameBottom))
        #expect(stale.resolvedInfoSlot(in: [.frameBottom]) == .frameBottom)

        session.moveInfo(from: .frameBottom, to: .photoTop)
        #expect(session.displayedDocument.layers.infos[.photoTop] != nil)
        #expect(session.displayedDocument.layers.infos[.frameBottom] == nil)
        #expect(session.activeDraft?.target == .existing(.info(.photoTop)))
        #expect(stale.resolvedInfoSlot(in: session.displayedDocument.layers.infos.keys) == .photoTop)

        session.moveInfo(from: .photoTop, to: .frameLeft)
        #expect(session.displayedDocument.layers.infos[.frameLeft] != nil)
        #expect(session.displayedDocument.layers.infos[.photoTop] == nil)
        #expect(session.activeDraft?.target == .existing(.info(.frameLeft)))
    }

    @Test func keyboardLiftClearsTheKeysAndAddsAGap() {
        #expect(EditorView.keyboardOverlap(screenMaxY: 800, keyboardMinY: 800) == 0)
        #expect(EditorView.keyboardOverlap(screenMaxY: 800, keyboardMinY: 900) == 0)
        #expect(EditorView.keyboardOverlap(screenMaxY: 800, keyboardMinY: 460) == 340)
        #expect(EditorView.keyboardDismissGap >= 8)
        #expect(EditorView.keyboardContentInset(overlap: 0) == 0)
        #expect(EditorView.keyboardContentInset(overlap: 340) == 340 + EditorView.keyboardDismissGap)
    }

    @Test func keyboardLiftUsesTheNotificationCurve() {
        #expect(KeyboardMotion.animationOptions(curveRaw: 7) == (UInt(7) << 16))
        #expect(KeyboardMotion.animationOptions(curveRaw: 0) == 0)
    }

    @Test func keyboardLiftIgnoresStaleInterruptedCompletions() {
        #expect(KeyboardFollowEpoch.shouldCommit(finished: true, token: 2, current: 2))
        #expect(!KeyboardFollowEpoch.shouldCommit(finished: false, token: 1, current: 2))
        #expect(!KeyboardFollowEpoch.shouldCommit(finished: true, token: 1, current: 2))
    }

    private func solidPhoto(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }
}
