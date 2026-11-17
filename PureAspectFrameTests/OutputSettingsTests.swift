import CoreGraphics
import Foundation
import Testing
@testable import PureAspectFrame

struct OutputSettingsTests {
    @Test func borderWidthSnapsToHalfSteps() {
        #expect(BorderWidthStep.snapped(5.2) == 5)
        #expect(BorderWidthStep.snapped(5.3) == 5.5)
        #expect(BorderWidthStep.snapped(5.5) == 5.5)
        #expect(BorderWidthStep.snapped(40.4) == 40)
        #expect(BorderWidthStep.snapped(-1) == 0)
        #expect(BorderWidthStep.label(5) == "5")
        #expect(BorderWidthStep.label(5.5) == "5.5")
    }

    @Test func ratioMinimumCanUpdateASingleEdge() {
        var minimum = EdgeValues(
            top: Percent(5),
            bottom: Percent(5),
            left: Percent(5),
            right: Percent(5)
        )
        minimum[.bottom] = Percent(12)
        #expect(minimum.top.value == 5)
        #expect(minimum.bottom.value == 12)
        #expect(minimum.left.value == 5)
        #expect(minimum.right.value == 5)
    }

    @Test func perSideLinksJoinOnLongPressThenTapAndSplitOnDoubleTap() {
        var links = BorderEdgeLinks()
        let t0 = Date(timeIntervalSince1970: 1_000)
        links.longPress(.top)
        links.tap(.bottom, now: t0)
        links.tap(.left, now: t0.addingTimeInterval(0.2))
        #expect(links.targets(for: .top) == [.top])
        #expect(links.isChoosing)

        _ = links.beginDrag(on: .bottom)
        #expect(links.targets(for: .top) == [.top, .bottom, .left])
        #expect(links.targets(for: .right) == [.right])
        #expect(!links.isChoosing)

        links.tap(.top, now: t0.addingTimeInterval(2))
        links.tap(.top, now: t0.addingTimeInterval(2.2))
        #expect(links.targets(for: .top) == [.top])
        #expect(links.targets(for: .bottom) == [.bottom])
    }

    @Test func oldFilmGrainJsonDefaultsTheZoneSliders() throws {
        let json = #"{"isOn":true,"strength":40,"size":20}"#.data(using: .utf8)!
        let settings = try JSONDecoder().decode(FilmGrainSettings.self, from: json)
        #expect(settings.shadow == 100)
        #expect(settings.highlight == 15)
    }

    @Test func missingOutputSettingUsesSNSHighAndStaysOffTheLayerList() {
        let settings = OutputSettings.unset
        #expect(settings.isAdded == false)
        #expect(settings.effectiveSize == .snsHigh)
        #expect(settings.effectiveRetainedGrain < 0.5)
        #expect(settings.effectiveFilmGrain.isOn == false)
    }

    @Test func snsHighUsesSocialPixels() {
        let square = OutputSettings.canvasSize(choice: .snsHigh, widthOverHeight: 1)
        #expect(square == CGSize(width: 1080, height: 1080))

        let landscape = OutputSettings.canvasSize(choice: .snsHigh, widthOverHeight: 4.0 / 3.0)
        #expect(landscape == CGSize(width: 1920, height: 1440))

        let portrait = OutputSettings.canvasSize(choice: .snsHigh, widthOverHeight: 3.0 / 4.0)
        #expect(portrait.width == 1080)
        #expect(portrait.height == 1440)
    }

    @Test func customSizeFollowsTheFrameAndOnlyScalesThePhoto() {
        let frame = OutputSettings.framedPixels(
            canvas: CGSize(width: 100, height: 100),
            photoFraction: CGSize(width: 0.5, height: 0.5),
            sourcePhoto: CGSize(width: 4000, height: 4000)
        )
        #expect(frame.photo == CGSize(width: 50, height: 50))
        #expect(frame.canvas == CGSize(width: 100, height: 100))
    }

    @Test func customSizeCannotMakeThePhotoLargerThanTheOriginal() {
        let frame = OutputSettings.framedPixels(
            canvas: CGSize(width: 100, height: 100),
            photoFraction: CGSize(width: 0.5, height: 0.5),
            sourcePhoto: CGSize(width: 40, height: 40)
        )
        #expect(frame.photo == CGSize(width: 40, height: 40))
        #expect(frame.canvas == CGSize(width: 80, height: 80))
    }

    @Test func originalOutputDoesNotShrinkThePhoto() {
        let frame = OutputSettings.framedPixels(
            canvas: CGSize(width: 100, height: 100),
            photoFraction: CGSize(width: 0.5, height: 0.5),
            sourcePhoto: CGSize(width: 200, height: 200),
            useSourcePhoto: true
        )
        #expect(frame.photo == CGSize(width: 200, height: 200))
        #expect(frame.canvas == CGSize(width: 400, height: 400))
    }

    @Test func typingOneSideFillsTheOtherFromTheFrame() {
        let size = OutputSettings.linkedCanvas(width: 200, height: nil, widthOverHeight: 0.5)
        #expect(size == CGSize(width: 200, height: 400))
        let other = OutputSettings.linkedCanvas(width: nil, height: 400, widthOverHeight: 0.5)
        #expect(other == CGSize(width: 200, height: 400))
    }

    @Test func customGapKeepsEachExportedSliceAt1080() throws {
        var stack = LayerStack()
        stack.setSplit(SplitLayer(count: 2, gap: .custom(Percent(1))))
        let scene = FrameScene(
            document: FrameDocument(layers: stack),
            photoPixelSize: CGSize(width: 6000, height: 4000),
            format: .sns
        )
        #expect(scene.slices.count == 2)
        #expect(scene.slices.allSatisfy { $0.width == 1080 })
        #expect(scene.canvasSize.width == 1080 * 2 + scene.fileGap)
    }

    @Test func platformXRemovesExactlyTheDisplayedSeamAndKeepsEverySliceEqual() throws {
        var stack = LayerStack()
        stack.setSplit(SplitLayer(count: 2, gap: .platform(.x)))
        let scene = FrameScene(
            document: FrameDocument(layers: stack),
            photoPixelSize: CGSize(width: 6000, height: 4000),
            format: .sns
        )
        #expect(scene.slices.count == 2)
        #expect(scene.fileGap > 0)
        #expect(SNSDisplaySpec.spec(for: .x).previewSeamGap == 4)
        #expect(SNSDisplaySpec.spec(for: .x).previewCornerRadius == 8)
        #expect(scene.slices.allSatisfy { $0.width == 1080 })
        #expect(scene.slices[1].x == scene.slices[0].maxX + scene.fileGap)
        let sourceGapRatio = Double(scene.fileGap) / Double(scene.canvasSize.height)
        let browserRatio = Double(SNSDisplaySpec.spec(for: .x).sourceSeamGapToMediaHeight)
        #expect(abs(sourceGapRatio - browserRatio) <= 0.5 / Double(scene.canvasSize.height))
    }

    @Test func twentyXOriginalSizeSlicesNeverDifferByOnePixel() {
        var stack = LayerStack()
        stack.setSplit(SplitLayer(count: 20, gap: .platform(.x)))
        let scene = FrameScene(
            document: FrameDocument(layers: stack),
            photoPixelSize: CGSize(width: 6000, height: 4000),
            pixels: .longEdge(6332)
        )

        #expect(scene.slices.count == 20)
        #expect(Set(scene.slices.map(\.width)).count == 1)
        #expect(scene.fileGap == 24)
        for pair in zip(scene.slices, scene.slices.dropFirst()) {
            #expect(pair.1.x == pair.0.maxX + scene.fileGap)
        }
    }

    @Test func xIPhoneAppCalibrationKeepsTwentySlicesEqualAndUsesMeasuredGap() {
        var stack = LayerStack()
        stack.setSplit(SplitLayer(count: 20, gap: .xCalibrated(.iPhoneApp)))
        let scene = FrameScene(
            document: FrameDocument(layers: stack),
            photoPixelSize: CGSize(width: 6000, height: 4000),
            pixels: .longEdge(6332)
        )

        #expect(scene.slices.count == 20)
        #expect(Set(scene.slices.map(\.width)).count == 1)
        #expect(scene.fileGap == SNSDisplaySpec.xSourceSeamGap(
            mediaHeight: CGFloat(scene.canvasSize.height),
            calibration: .iPhoneApp
        ))
        #expect(scene.fileGap > SNSDisplaySpec.spec(for: .x).sourceSeamGap(
            mediaHeight: CGFloat(scene.canvasSize.height)
        ))
        for pair in zip(scene.slices, scene.slices.dropFirst()) {
            #expect(pair.1.x == pair.0.maxX + scene.fileGap)
        }
    }
}
