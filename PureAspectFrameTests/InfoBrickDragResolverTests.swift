import CoreGraphics
import Testing
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
@testable import PureAspectFrame

@MainActor
private final class AnchorProbe {
    var anchors: [InfoBrickAnchor: CGRect] = [:]
}

@MainActor
struct InfoBrickDragResolverTests {
    private let slots: [CGRect] = [
        CGRect(x: 0, y: 0, width: 80, height: 36),
        CGRect(x: 88, y: 0, width: 80, height: 36),
        CGRect(x: 176, y: 0, width: 80, height: 36),
        CGRect(x: 264, y: 0, width: 80, height: 36)
    ]

    @Test func quickHorizontalFlickScrollsOnlyWhenTheRowOverflows() {
        let flick = CGSize(width: 24, height: 3)
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: flick,
                elapsed: 0.06,
                contentOverflows: true,
                hit: .chip
            ) == .scroll
        )
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: flick,
                elapsed: 0.06,
                contentOverflows: false,
                hit: .chip
            ) == .lift
        )
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: flick,
                elapsed: 0.06,
                contentOverflows: true,
                hit: .background
            ) == .scroll
        )
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: flick,
                elapsed: 0.06,
                contentOverflows: false,
                hit: .background
            ) == .pending
        )
    }

    @Test func verticalDragLiftsAChipImmediatelyAndBackgroundDoesNot() {
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: CGSize(width: 3, height: 22),
                elapsed: 0.05,
                contentOverflows: true,
                hit: .chip
            ) == .lift
        )
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: CGSize(width: -3, height: -22),
                elapsed: 0.05,
                contentOverflows: true,
                hit: .chip
            ) == .lift
        )
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: CGSize(width: 3, height: 22),
                elapsed: 0.05,
                contentOverflows: true,
                hit: .background
            ) == .pending
        )
    }

    @Test func heldHorizontalDragLiftsEvenWhenTheRowOverflows() {
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: CGSize(width: 20, height: 2),
                elapsed: 0.30,
                contentOverflows: true,
                hit: .chip
            ) == .lift
        )
        #expect(
            InfoBrickDragResolver.pointerIntent(
                translation: CGSize(width: 3, height: 2),
                elapsed: 0.40,
                contentOverflows: true,
                hit: .chip
            ) == .pending
        )
    }

    @Test func reorderIndexFollowsTheFingerAcrossSlotMidpoints() {
        #expect(InfoBrickDragResolver.reorderIndex(from: 0, fingerX: 50, frames: slots) == 0)
        #expect(InfoBrickDragResolver.reorderIndex(from: 0, fingerX: 129, frames: slots) == 1)
        #expect(InfoBrickDragResolver.reorderIndex(from: 0, fingerX: 250, frames: slots) == 2)
        #expect(InfoBrickDragResolver.reorderIndex(from: 0, fingerX: 310, frames: slots) == 3)

        #expect(InfoBrickDragResolver.reorderIndex(from: 3, fingerX: 300, frames: slots) == 3)
        #expect(InfoBrickDragResolver.reorderIndex(from: 3, fingerX: 200, frames: slots) == 2)
        #expect(InfoBrickDragResolver.reorderIndex(from: 3, fingerX: 100, frames: slots) == 1)
        #expect(InfoBrickDragResolver.reorderIndex(from: 3, fingerX: 39, frames: slots) == 0)

        #expect(InfoBrickDragResolver.reorderIndex(from: 1, fingerX: 50, frames: slots) == 1)
        #expect(InfoBrickDragResolver.reorderIndex(from: 1, fingerX: 30, frames: slots) == 0)
    }

    @Test func movedOrderMatchesTheLivePreview() {
        let bricks: [InfoBrick] = [.logo, .camera, .lens, .date]
        #expect(InfoBrickDragResolver.moved(bricks, from: 0, to: 2) == [.camera, .lens, .logo, .date])
        #expect(InfoBrickDragResolver.moved(bricks, from: 3, to: 1) == [.logo, .date, .camera, .lens])
        #expect(InfoBrickDragResolver.moved(bricks, from: 1, to: 1) == bricks)
        #expect(InfoBrickDragResolver.moved(bricks, from: 8, to: 0) == bricks)
    }

    @Test func insertionIndexUsesActiveSlotMidpoints() {
        #expect(InfoBrickDragResolver.insertionIndex(fingerX: 10, frames: []) == 0)
        #expect(InfoBrickDragResolver.insertionIndex(fingerX: 10, frames: slots) == 0)
        #expect(InfoBrickDragResolver.insertionIndex(fingerX: 100, frames: slots) == 1)
        #expect(InfoBrickDragResolver.insertionIndex(fingerX: 400, frames: slots) == 4)
    }

    @Test func draggingDownIntoTheLibraryReturnsTheBrickThere() {
        let active = CGRect(x: 0, y: 0, width: 300, height: 48)
        let library = CGRect(x: 0, y: 70, width: 300, height: 48)
        #expect(InfoBrickDragResolver.dropZone(finger: CGPoint(x: 40, y: 24), activeZone: active, libraryZone: library) == .active)
        #expect(InfoBrickDragResolver.dropZone(finger: CGPoint(x: 40, y: 80), activeZone: active, libraryZone: library) == .library)
        #expect(InfoBrickDragResolver.dropZone(finger: CGPoint(x: 40, y: 59), activeZone: active, libraryZone: library) == .library)
        #expect(InfoBrickDragResolver.dropZone(finger: CGPoint(x: 40, y: -40), activeZone: active, libraryZone: library) == .outside)

        let down = InfoBrickDragResolver.resolve(
            origin: .active(index: 1),
            finger: CGPoint(x: 120, y: 90),
            activeFrames: slots,
            activeZone: active,
            libraryZone: library
        )
        #expect(down == .returnToLibrary(index: 1))

        let reorder = InfoBrickDragResolver.resolve(
            origin: .active(index: 0),
            finger: CGPoint(x: 250, y: 20),
            activeFrames: slots,
            activeZone: active,
            libraryZone: library
        )
        #expect(reorder == .reorder(from: 0, to: 2))

        let stay = InfoBrickDragResolver.resolve(
            origin: .active(index: 0),
            finger: CGPoint(x: 50, y: 20),
            activeFrames: slots,
            activeZone: active,
            libraryZone: library
        )
        #expect(stay == .cancel)
    }

    @Test func draggingALibraryBrickUpInsertsItIntoTheActiveRow() {
        let active = CGRect(x: 0, y: 0, width: 300, height: 48)
        let library = CGRect(x: 0, y: 70, width: 300, height: 48)
        let inserted = InfoBrickDragResolver.resolve(
            origin: .library(.camera),
            finger: CGPoint(x: 100, y: 20),
            activeFrames: slots,
            activeZone: active,
            libraryZone: library
        )
        #expect(inserted == .insertIntoActive(.camera, index: 1))

        let stayed = InfoBrickDragResolver.resolve(
            origin: .library(.iso),
            finger: CGPoint(x: 100, y: 90),
            activeFrames: slots,
            activeZone: active,
            libraryZone: library
        )
        #expect(stayed == .cancel)
    }

    @Test func scrollOffsetClampsToTheOverflowingRow() {
        #expect(InfoBrickDragResolver.clampedScrollOffset(proposed: -40, contentWidth: 100, viewportWidth: 200) == 0)
        #expect(InfoBrickDragResolver.clampedScrollOffset(proposed: -50, contentWidth: 400, viewportWidth: 200) == -50)
        #expect(InfoBrickDragResolver.clampedScrollOffset(proposed: -300, contentWidth: 400, viewportWidth: 200) == -200)
        #expect(InfoBrickDragResolver.clampedScrollOffset(proposed: 20, contentWidth: 400, viewportWidth: 200) == 0)
    }

    @Test func edgeAutoScrollRevealsItemsBeyondTheViewport() {
        let viewport = CGRect(x: 0, y: 0, width: 300, height: 48)
        #expect(InfoBrickDragResolver.autoScrollStep(fingerX: 150, viewport: viewport) == 0)
        #expect(InfoBrickDragResolver.autoScrollStep(fingerX: 300, viewport: viewport) == -18)
        #expect(InfoBrickDragResolver.autoScrollStep(fingerX: 280, viewport: viewport) == -10.5)
        #expect(InfoBrickDragResolver.autoScrollStep(fingerX: 0, viewport: viewport) == 18)
        #expect(InfoBrickDragResolver.autoScrollStep(fingerX: 20, viewport: viewport) == 10.5)

        let band = CGRect(x: 10, y: 100, width: 200, height: 48)
        #expect(InfoBrickDragResolver.scrollDeltaToReveal(targetX: 100, viewport: band) == 0)
        #expect(InfoBrickDragResolver.scrollDeltaToReveal(targetX: 15, viewport: band) == 11)
        #expect(InfoBrickDragResolver.scrollDeltaToReveal(targetX: 200, viewport: band) == -6)
    }

    @Test func landingCenterDropsTheBrickIntoTheLibrarySlot() {
        let frames = [
            CGRect(x: 8, y: 80, width: 72, height: 34),
            CGRect(x: 88, y: 80, width: 72, height: 34)
        ]
        let size = CGSize(width: 72, height: 34)
        let atStart = InfoBrickDragResolver.landingCenter(insertingAt: 0, existingFrames: frames, itemSize: size, spacing: 8)
        #expect(atStart == CGPoint(x: 8 + 36, y: 97))
        let atEnd = InfoBrickDragResolver.landingCenter(insertingAt: 2, existingFrames: frames, itemSize: size, spacing: 8)
        #expect(atEnd == CGPoint(x: 160 + 8 + 36, y: 97))
        let inMiddle = InfoBrickDragResolver.landingCenter(insertingAt: 1, existingFrames: frames, itemSize: size, spacing: 8)
        #expect(inMiddle == CGPoint(x: 88 + 36, y: 97))
    }

    @Test func bottomPanelGrowsAheadOfTheCanvasAndTitlesStayHidden() {
        #expect(EditorView.bottomPanelLayoutPriority > EditorView.canvasLayoutPriority)
        #expect(InfoBrickBoardView.showsSectionTitles == false)
        #expect(InfoBrickBoardView.emptyActivePrompt == "拖入或點選下方元素")
    }

    @Test func infoBrickBoardStaysAShortPairOfRows() {
        #if canImport(UIKit)
        let session = EditSession()
        session.enter(.new(.info(.frameBottom)))
        let fitted = fittedSize(of: InfoBrickBoardView(session: session, slot: .frameBottom), width: 220)
        #expect(fitted.height > 90)
        #expect(fitted.height < 280)

        session.edit { snapshot in
            let bricks: [InfoBrick] = [.logo, .camera, .lens, .focalLength, .aperture, .shutter, .iso, .parameters]
            let bar = InfoBar(spacing: Percent(0), regions: InfoBar.makeRegions(from: bricks))
            snapshot.document.layers.setInfo(bar, at: .frameBottom)
        }
        let crowded = fittedSize(
            of: InfoBrickBoardView(session: session, slot: .frameBottom),
            width: 220
        )
        #expect(crowded.height > 90)
        #expect(crowded.height < 280)
        #else
        #expect(Bool(true))
        #endif
    }

    @Test func crowdedBricksExtendPastTheStripSoTheRowCanScroll() async {
        #if canImport(UIKit)
        let session = EditSession()
        session.enter(.new(.info(.frameBottom)))
        session.edit { snapshot in
            let bricks: [InfoBrick] = [.logo, .camera, .lens, .focalLength, .aperture, .shutter, .iso, .parameters]
            let bar = InfoBar(spacing: Percent(0), regions: InfoBar.makeRegions(from: bricks))
            snapshot.document.layers.setInfo(bar, at: .frameBottom)
        }
        let probe = AnchorProbe()
        let controller = UIHostingController(
            rootView: InfoBrickBoardView(session: session, slot: .frameBottom)
                .frame(width: 220)
                .onPreferenceChange(InfoBrickAnchorKey.self) { probe.anchors = $0 }
        )
        controller.overrideUserInterfaceStyle = .dark
        controller.view.frame = CGRect(x: 0, y: 0, width: 220, height: 360)
        let window = UIWindow(frame: controller.view.frame)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = controller
        window.isHidden = false
        window.makeKeyAndVisible()
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 250_000_000)
        controller.view.layoutIfNeeded()

        let activeContent = probe.anchors[.activeContent]?.width ?? 0
        let activeViewport = probe.anchors[.activeViewport]?.width ?? 0
        let activeSpan = span(of: probe.anchors.compactMap { element -> CGRect? in
            if case .activeChip = element.key { return element.value }
            return nil
        })
        let librarySpan = span(of: probe.anchors.compactMap { element -> CGRect? in
            if case .libraryChip = element.key { return element.value }
            return nil
        })
        let libraryViewport = probe.anchors[.libraryViewport]?.width ?? 0
        #expect(activeViewport > 80)
        #expect(max(activeContent, activeSpan) > activeViewport + 20)
        #expect(libraryViewport > 80)
        #expect(librarySpan > 0)
        #else
        #expect(Bool(true))
        #endif
    }

    #if canImport(UIKit)
    private func span(of frames: [CGRect]) -> CGFloat {
        guard let minX = frames.map(\.minX).min(), let maxX = frames.map(\.maxX).max() else { return 0 }
        return maxX - minX
    }
    #endif

    #if canImport(UIKit)
    @MainActor
    private func fittedSize<V: View>(of view: V, width: CGFloat) -> CGSize {
        let controller = UIHostingController(rootView: view)
        controller.view.bounds = CGRect(x: 0, y: 0, width: width, height: 0)
        return controller.sizeThatFits(in: CGSize(width: width, height: 2000))
    }
    #endif
}
