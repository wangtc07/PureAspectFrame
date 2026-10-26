import CoreGraphics
import Foundation
import Testing
@testable import PureAspectFrame

@MainActor
struct OutputPreviewLayoutTests {
    @Test func previewCenterSitsAboveTheTool() {
        let container = CGSize(width: 390, height: 700)
        let reservedBottom: CGFloat = 280
        let viewport = OutputPreviewLayout.viewport(container: container, reservedBottom: reservedBottom)
        let center = OutputPreviewLayout.restingCenter(container: container, reservedBottom: reservedBottom)

        #expect(viewport.height == 420)
        #expect(center.y == 210)
        #expect(center.y < container.height / 2)
    }

    @Test func fittedImageKeepsAGapAboveTheTool() {
        let viewport = CGSize(width: 390, height: 420)
        let fitted = OutputPreviewLayout.fittedSize(
            pixelSize: CGSize(width: 1080, height: 1350),
            viewport: viewport
        )

        #expect(fitted.height <= viewport.height - OutputPreviewLayout.margin)
        #expect(fitted.width <= viewport.width - OutputPreviewLayout.margin)
        #expect(viewport.height - fitted.height >= OutputPreviewLayout.margin)
    }

    @Test func zoomOutStaysSmallerThanTheFit() {
        let scale = OutputPreviewLayout.liveScale(base: 1, magnification: 0.5, maximum: 6)
        #expect(scale == 0.5)
    }

    @Test func repeatedPinchReachesTheMaximum() {
        let first = OutputPreviewLayout.liveScale(base: 1, magnification: 3, maximum: 6)
        let second = OutputPreviewLayout.liveScale(base: first, magnification: 3, maximum: 6)
        #expect(first == 3)
        #expect(second == 6)
    }

    @Test func largeOriginalCanReachActualPixels() {
        let fitted = CGSize(width: 200, height: 266)
        let maximum = OutputPreviewLayout.maximumScale(
            pixelSize: CGSize(width: 8000, height: 10640),
            fittedSize: fitted,
            displayScale: 2
        )
        #expect(maximum == 20)
    }

    @Test func panContinuesFromWhereTheFingerLeft() {
        let fitted = CGSize(width: 300, height: 400)
        let viewport = CGSize(width: 390, height: 600)
        let first = OutputPreviewLayout.liveOffset(
            base: .zero,
            translation: CGSize(width: 40, height: 20),
            scale: 2,
            fitted: fitted,
            viewport: viewport
        )
        let second = OutputPreviewLayout.liveOffset(
            base: first,
            translation: CGSize(width: 40, height: 20),
            scale: 2,
            fitted: fitted,
            viewport: viewport
        )

        #expect(first == CGSize(width: 40, height: 20))
        #expect(second == CGSize(width: 80, height: 40))
    }

    @Test func panCanBringTheImageEdgeToThePreviewEdge() {
        let fitted = CGSize(width: 200, height: 200)
        let viewport = CGSize(width: 200, height: 200)
        let offset = OutputPreviewLayout.liveOffset(
            base: .zero,
            translation: CGSize(width: 500, height: -500),
            scale: 3,
            fitted: fitted,
            viewport: viewport
        )

        #expect(offset == CGSize(width: 200, height: -200))
    }

    @Test func calculatingLabelSitsBetweenTheScreenTopAndTheTool() {
        let screen = CGSize(width: 390, height: 844)
        let reservedBottom: CGFloat = 320
        let center = OutputPreviewLayout.calculatingCenter(
            screen: screen,
            reservedBottom: reservedBottom
        )

        #expect(center.x == 195)
        #expect(center.y == 262)
        #expect(center.y == (screen.height - reservedBottom) / 2)
        #expect(center.y < screen.height / 2)
    }

    @Test func calculatingVeilCoversTheWholeScreen() {
        let screen = CGSize(width: 390, height: 844)
        let rect = OutputPreviewLayout.calculatingVeilRect(screen: screen)

        #expect(rect.minY == 0)
        #expect(rect.minX == 0)
        #expect(rect.width == screen.width)
        #expect(rect.height == screen.height)
        #expect(OutputPreviewLayout.calculatingVeilOpacity == 0.7)
    }
}
