import Testing
import Foundation
import CoreGraphics
@testable import PureAspectFrame

@MainActor
struct MacStageGestureTests {
    // MARK: - 共用預覽變換（成品預覽開關時位置縮放不重置）
    @Test func testStageTransformSurvivesAndResets() {
        let t = StageTransform()
        #expect(t.scale == 1 && t.offset == .zero)
        t.scale = 2.5
        t.baseScale = 2.5
        t.offset = CGSize(width: 30, height: -12)
        t.baseOffset = t.offset
        #expect(t.isZoomed)
        t.reset()
        #expect(t.scale == 1 && t.baseScale == 1)
        #expect(t.offset == .zero && t.baseOffset == .zero)
        #expect(!t.isZoomed)
    }

    @Test func testStageTransformKeepsRenderedOutputAcrossToggles() {
        let t = StageTransform()
        #expect(t.outputImages.isEmpty)
        t.outputImages = [DemoImageProvider.makeDemoImage(width: 40, height: 30)]
        t.reset()
        // 重置位置縮放不應清掉已算好的成品（開關成品預覽時先顯示它，避免閃一下）
        #expect(t.outputImages.count == 1)
    }

    // MARK: - 兩指點按：100% 與恢復
    @Test func testSmartZoomTogglesBetweenActualAndFit() {
        #expect(StageTransform.smartZoomTarget(current: 1, actual: 3) == 3)
        #expect(StageTransform.smartZoomTarget(current: 3, actual: 3) == 1)
        #expect(StageTransform.smartZoomTarget(current: 1.6, actual: 3) == 1)
        // 原圖已小於視窗（100% 不比目前更大）時仍須有明顯放大
        #expect(StageTransform.smartZoomTarget(current: 1, actual: 0.8) == 2)
    }

    @Test func testZoomAnchorKeepsPointUnderCursor() {
        // 游標在中心右側 100pt，從 1x 放大到 3x：畫面應向左移 200pt，游標下的內容點不變
        let offset = StageTransform.offsetKeepingAnchor(
            anchor: CGSize(width: 100, height: 0),
            oldScale: 1,
            newScale: 3,
            offset: .zero
        )
        #expect(abs(offset.width + 200) < 0.001)
        #expect(abs(offset.height) < 0.001)
        // 回到 1x 時回到原點
        let back = StageTransform.offsetKeepingAnchor(
            anchor: CGSize(width: 100, height: 0),
            oldScale: 3,
            newScale: 1,
            offset: offset
        )
        #expect(abs(back.width) < 0.001)
    }

    // MARK: - 雙指左右快速滑動切換上下一張
    @Test func testSwipeInterpreterTriggersOnceFastHorizontalSwipe() {
        var swipe = TrackpadSwipeInterpreter()
        // 手指向右滑 → 上一張
        #expect(swipe.feed(deltaX: 20, deltaY: 1, began: true, ended: false, isMomentum: false) == nil)
        #expect(swipe.feed(deltaX: 30, deltaY: 1, began: false, ended: false, isMomentum: false) == .previous)
        // 同一次手勢不得連續觸發
        #expect(swipe.feed(deltaX: 40, deltaY: 0, began: false, ended: false, isMomentum: false) == nil)
        #expect(swipe.feed(deltaX: 0, deltaY: 0, began: false, ended: true, isMomentum: false) == nil)
        // 新手勢向左滑 → 下一張
        #expect(swipe.feed(deltaX: -25, deltaY: 0, began: true, ended: false, isMomentum: false) == nil)
        #expect(swipe.feed(deltaX: -30, deltaY: 0, began: false, ended: false, isMomentum: false) == .next)
    }

    @Test func testSwipeInterpreterIgnoresVerticalAndMomentum() {
        var swipe = TrackpadSwipeInterpreter()
        #expect(swipe.feed(deltaX: 10, deltaY: 60, began: true, ended: false, isMomentum: false) == nil)
        #expect(swipe.feed(deltaX: 10, deltaY: 60, began: false, ended: false, isMomentum: false) == nil)
        // 慣性滾動不觸發
        var momentum = TrackpadSwipeInterpreter()
        #expect(momentum.feed(deltaX: 200, deltaY: 0, began: false, ended: false, isMomentum: true) == nil)
    }

    // MARK: - 編輯選項數字可直接輸入
    @Test func testNumericFieldParsingAndClamping() {
        #expect(NumericFieldInput.parse("42", range: 0...100) == 42)
        #expect(NumericFieldInput.parse(" 12.5 ", range: 0...20) == 12.5)
        #expect(NumericFieldInput.parse("250", range: 0...100) == 100)
        #expect(NumericFieldInput.parse("-5", range: 0...100) == 0)
        #expect(NumericFieldInput.parse("85%", range: 0...100) == 85)
        #expect(NumericFieldInput.parse("abc", range: 0...100) == nil)
        #expect(NumericFieldInput.parse("", range: 0...100) == nil)

        #expect(NumericFieldInput.numberPart(of: "35%") == "35")
        #expect(NumericFieldInput.suffix(of: "35%") == "%")
        #expect(NumericFieldInput.numberPart(of: "4 張") == "4")
        #expect(NumericFieldInput.suffix(of: "4 張") == "張")
        #expect(NumericFieldInput.numberPart(of: "1080") == "1080")
        #expect(NumericFieldInput.suffix(of: "1080") == "")
    }

    // MARK: - 膠片噪點：調整強度／大小必須真的改變成品
    @Test func testFilmGrainSettingsChangeOutputPixels() throws {
        let photo = DemoImageProvider.makeDemoImage(width: 240, height: 180)
        func render(_ grain: FilmGrainSettings) -> CGImage? {
            var doc = FrameDocument()
            doc.output = OutputSettings(isAdded: true, size: .custom(width: 240), filmGrain: grain)
            return PhotoFinish.slices(document: doc, photo: photo, crop: CropTransform(), exif: nil).first
        }
        func bytes(_ image: CGImage) -> Data? { image.dataProvider?.data as Data? }

        let weak = try #require(render(FilmGrainSettings(isOn: true, strength: 20, size: 30)))
        let strong = try #require(render(FilmGrainSettings(isOn: true, strength: 90, size: 30)))
        let big = try #require(render(FilmGrainSettings(isOn: true, strength: 90, size: 90)))
        #expect(bytes(weak) != bytes(strong))
        #expect(bytes(strong) != bytes(big))
    }
}
