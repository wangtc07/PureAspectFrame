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

    @Test func testNumericFieldSnappingFormattingAndArrowStepping() {
        // 連續滑桿數值對齊至指定步進並夾限
        #expect(NumericFieldInput.snap(84.4, step: 1, range: 0...100) == 84)
        #expect(NumericFieldInput.snap(84.6, step: 1, range: 0...100) == 85)
        #expect(NumericFieldInput.snap(5.24, step: 0.5, range: 0...30) == 5.0)
        #expect(NumericFieldInput.snap(5.26, step: 0.5, range: 0...30) == 5.5)
        #expect(NumericFieldInput.snap(2.0, step: 1, range: 5...100) == 5.0)
        #expect(NumericFieldInput.snap(150.0, step: 1, range: 0...100) == 100.0)

        // 上下鍵微調與 Shift+上下 10 倍調整
        #expect(NumericFieldInput.steppedValue(currentValue: 84, step: 1, direction: 1, shiftPressed: false, range: 0...100) == 85)
        #expect(NumericFieldInput.steppedValue(currentValue: 84, step: 1, direction: -1, shiftPressed: false, range: 0...100) == 83)
        #expect(NumericFieldInput.steppedValue(currentValue: 84, step: 1, direction: 1, shiftPressed: true, range: 0...100) == 94)
        #expect(NumericFieldInput.steppedValue(currentValue: 84, step: 1, direction: -1, shiftPressed: true, range: 0...100) == 74)
        #expect(NumericFieldInput.steppedValue(currentValue: 95, step: 1, direction: 1, shiftPressed: true, range: 0...100) == 100)
        #expect(NumericFieldInput.steppedValue(currentValue: 8, step: 1, direction: -1, shiftPressed: true, range: 5...100) == 5)

        // 半百分比步進（0.5% -> Shift 5.0%）
        #expect(NumericFieldInput.steppedValue(currentValue: 5.0, step: 0.5, direction: 1, shiftPressed: false, range: 0...30) == 5.5)
        #expect(NumericFieldInput.steppedValue(currentValue: 5.5, step: 0.5, direction: 1, shiftPressed: true, range: 0...30) == 10.5)
        #expect(NumericFieldInput.format(5.0, step: 0.5) == "5")
        #expect(NumericFieldInput.format(5.5, step: 0.5) == "5.5")
        #expect(NumericFieldInput.format(85.0, step: 1) == "85")
    }

    @Test func testMacNumericEditStateAllowsSliderDragSyncWhileFocusedAndDoesNotRevert() {
        var state = MacNumericEditState(initialValueText: "95%")
        #expect(state.text == "95")
        #expect(!state.hasPendingTypedEdit)

        // 1. 輸入框中手動輸入數字後，按 Enter / 點旁邊會確定提交
        state.userEditedText("60")
        #expect(state.hasPendingTypedEdit)
        #expect(state.commitTypedValue(range: 0...100) == 60)
        #expect(!state.hasPendingTypedEdit)

        // 2. 輸入框仍在輸入狀態（或有未確認文字）時拖拉拉桿：必須即時反應新數值，且之後確認不得回退為舊輸入值
        state.userEditedText("88")
        #expect(state.hasPendingTypedEdit)
        state.syncFromModel("42%")
        #expect(state.text == "42")
        #expect(!state.hasPendingTypedEdit)
        #expect(state.commitTypedValue(range: 0...100) == nil)

        // 3. 上下與 Shift+上下從目前顯示或輸入中的數值累加，並立即更新文字與提交
        state.userEditedText("40")
        let steppedUp = state.applyArrowStep(direction: 1, shiftPressed: false, step: 1, range: 0...100, fallbackValueText: "42%")
        #expect(steppedUp == 41)
        #expect(state.text == "41")
        #expect(!state.hasPendingTypedEdit)

        let steppedShift = state.applyArrowStep(direction: -1, shiftPressed: true, step: 1, range: 0...100, fallbackValueText: "41%")
        #expect(steppedShift == 31)
        #expect(state.text == "31")

        // 4. Esc 取消未提交文字時還原為目前數值
        state.userEditedText("999")
        state.cancelTypedEdit(modelValueText: "31%")
        #expect(state.text == "31")
        #expect(!state.hasPendingTypedEdit)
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

    // MARK: - macOS 右側工具軌底色、按鈕未選擇配色與零縫隙佈局
    @Test func testMacToolStripOpaqueStyleAndZeroGapLayout() {
        #expect(MacToolStripStyle.stripWidth == 48)
        #expect(MacToolStripStyle.buttonSize == 36)
        #expect(MacToolStripStyle.usesTranslucentBackground == false)
        #expect(MacToolStripStyle.unselectedButtonBackgroundOpacity == 0)
        #expect(MacToolStripStyle.unselectedButtonStrokeOpacity == 0)
        #expect(MacToolStripStyle.hoveredButtonBackgroundOpacity > 0)
        #expect(MacToolStripStyle.selectedButtonBackgroundOpacity > 0)
        #expect(MacToolStripStyle.clipsCanvasPane == true)
        #expect(MacToolStripStyle.appliesBackgroundToFullStripWidth == true)
        #expect(MacToolStripStyle.backgroundOpacity == 1.0)
        // 未選取且未懸停時，按鈕底色與邊框完全透明（直接等同工具軌底色）
        #expect(MacToolStripStyle.buttonBackgroundOpacity(isSelected: false, isHovered: false) == 0)
        #expect(MacToolStripStyle.buttonStrokeOpacity(isSelected: false, isHovered: false) == 0)
        // 懸停或選取時才有明確視覺回饋
        #expect(MacToolStripStyle.buttonBackgroundOpacity(isSelected: false, isHovered: true) > 0)
        #expect(MacToolStripStyle.buttonBackgroundOpacity(isSelected: true, isHovered: false) > 0)
        #expect(MacToolStripStyle.buttonStrokeOpacity(isSelected: true, isHovered: false) > 0)
    }
}
