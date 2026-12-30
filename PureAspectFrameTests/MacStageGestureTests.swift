import Testing
import Foundation
import CoreGraphics
import SwiftUI
import SwiftData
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

    // MARK: - macOS 儲存的模板庫：自訂順序持久化與長按拖曳重排演算法
    @Test func testFrameTemplateOrderPersistenceAndMigrationFallback() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let t1 = Date(timeIntervalSince1970: 1000)
        let t2 = Date(timeIntervalSince1970: 2000)
        let t3 = Date(timeIntervalSince1970: 3000)

        let oldest = FrameTemplate(name: "舊模板 A", createdAt: t1)
        let middle = FrameTemplate(name: "中模板 B", createdAt: t2)
        let newest = FrameTemplate(name: "新模板 C", createdAt: t3)
        context.insert(oldest)
        context.insert(middle)
        context.insert(newest)
        try context.save()

        // 1. 尚未自訂排序時（sortOrder == nil），預設仍依 createdAt 由新到舊排序（向下相容）
        let fetchedInitial = try context.fetch(FetchDescriptor<FrameTemplate>())
        let initialOrdered = FrameTemplateOrder.sorted(fetchedInitial)
        #expect(initialOrdered.map(\.name) == ["新模板 C", "中模板 B", "舊模板 A"])
        #expect(initialOrdered.allSatisfy { $0.sortOrder == nil })
        #expect(FrameTemplateOrder.topSortOrderForNewTemplate(existing: initialOrdered) == nil)

        // 2. 將最底部「舊模板 A」（index 2）拖到最頂部（index 0）並寫入 SwiftData
        let movedUp = FrameTemplateOrder.applyMove(on: initialOrdered, from: 2, to: 0)
        #expect(movedUp.map(\.name) == ["舊模板 A", "新模板 C", "中模板 B"])
        #expect(movedUp.map(\.sortOrder) == [0, 1, 2])
        try context.save()

        // 重新撈取確認持久化生效
        let refetched = try context.fetch(FetchDescriptor<FrameTemplate>())
        let persistedUp = FrameTemplateOrder.sorted(refetched)
        #expect(persistedUp.map(\.name) == ["舊模板 A", "新模板 C", "中模板 B"])

        // 3. 將頂部項目（index 0）往下拖到 index 2
        let movedDown = FrameTemplateOrder.applyMove(on: persistedUp, from: 0, to: 2)
        #expect(movedDown.map(\.name) == ["新模板 C", "中模板 B", "舊模板 A"])
        #expect(movedDown.map(\.sortOrder) == [0, 1, 2])
        try context.save()

        // 4. 在已有自訂順序的情況下新增模板，新模板預設排在最頂端同時保留後續自訂順序
        let topOrder = FrameTemplateOrder.topSortOrderForNewTemplate(existing: movedDown)
        #expect(topOrder == -1)
        let brandNew = FrameTemplate(name: "最新建立 D", createdAt: Date(timeIntervalSince1970: 4000), sortOrder: topOrder)
        context.insert(brandNew)
        try context.save()

        let finalOrdered = FrameTemplateOrder.sorted(try context.fetch(FetchDescriptor<FrameTemplate>()))
        #expect(finalOrdered.map(\.name) == ["最新建立 D", "新模板 C", "中模板 B", "舊模板 A"])
    }

    @Test func testTemplateReorderResolverTargetIndexAndDisplacement() {
        // 3 列高度 44、間距 6：y 分別為 0...44, 50...94, 100...144，中心分別為 22, 72, 122
        let frames = [
            CGRect(x: 0, y: 0, width: 280, height: 44),
            CGRect(x: 0, y: 50, width: 280, height: 44),
            CGRect(x: 0, y: 100, width: 280, height: 44)
        ]

        // 第 0 列向下拖曳
        #expect(TemplateReorderResolver.targetIndex(from: 0, draggedMidY: 60, frames: frames) == 0)
        #expect(TemplateReorderResolver.targetIndex(from: 0, draggedMidY: 75, frames: frames) == 1)
        #expect(TemplateReorderResolver.targetIndex(from: 0, draggedMidY: 130, frames: frames) == 2)

        // 第 2 列向上拖曳
        #expect(TemplateReorderResolver.targetIndex(from: 2, draggedMidY: 80, frames: frames) == 2)
        #expect(TemplateReorderResolver.targetIndex(from: 2, draggedMidY: 65, frames: frames) == 1)
        #expect(TemplateReorderResolver.targetIndex(from: 2, draggedMidY: 15, frames: frames) == 0)

        // 視覺讓位偏移計算（rowStride = 50）
        // 當第 0 列移動到第 2 列時，第 1、2 列各向上讓位 -50pt
        #expect(TemplateReorderResolver.displacementY(for: 0, from: 0, to: 2, rowStride: 50) == 0)
        #expect(TemplateReorderResolver.displacementY(for: 1, from: 0, to: 2, rowStride: 50) == -50)
        #expect(TemplateReorderResolver.displacementY(for: 2, from: 0, to: 2, rowStride: 50) == -50)

        // 當第 2 列移動到第 0 列時，第 0、1 列各向下讓位 +50pt
        #expect(TemplateReorderResolver.displacementY(for: 0, from: 2, to: 0, rowStride: 50) == 50)
        #expect(TemplateReorderResolver.displacementY(for: 1, from: 2, to: 0, rowStride: 50) == 50)
        #expect(TemplateReorderResolver.displacementY(for: 2, from: 2, to: 0, rowStride: 50) == 0)

        // 未越過中線（from == to）時無讓位
        #expect(TemplateReorderResolver.displacementY(for: 1, from: 0, to: 0, rowStride: 50) == 0)

        // 拖曳位移須限制在清單上下邊界內
        let listBounds = CGRect(x: 0, y: 0, width: 280, height: 144)
        #expect(TemplateReorderResolver.clampedTranslationY(proposed: -80, rowFrame: frames[0], listBounds: listBounds) == 0)
        #expect(TemplateReorderResolver.clampedTranslationY(proposed: 200, rowFrame: frames[0], listBounds: listBounds) == 100)
        #expect(TemplateReorderResolver.clampedTranslationY(proposed: -200, rowFrame: frames[2], listBounds: listBounds) == -100)
    }

    @Test func testQuickImportMultiPresetSelectionShiftClickRules() {
        let initial = QuickImportMultiPresetSelection.State(primaryPresetID: "presetA")
        #expect(initial.primaryPresetID == "presetA")
        #expect(initial.selectedPresetIDs == ["presetA"])

        // 1. Shift+點選第二個模板：至多選取 2 個，預覽維持原本模板 A
        let step1 = QuickImportMultiPresetSelection.handleSelection(
            current: initial,
            clickedID: "presetB",
            isShiftPressed: true
        )
        #expect(step1.primaryPresetID == "presetA")
        #expect(step1.selectedPresetIDs == ["presetA", "presetB"])

        // 2. 再次 Shift+點選第三個模板：替換第二個，清單仍維持 2 個，預覽仍維持原本模板 A
        let step2 = QuickImportMultiPresetSelection.handleSelection(
            current: step1,
            clickedID: "presetC",
            isShiftPressed: true
        )
        #expect(step2.primaryPresetID == "presetA")
        #expect(step2.selectedPresetIDs == ["presetA", "presetC"])

        // 3. Shift+點選目前已選中的第二個模板：反選取消，剩餘 1 個
        let step3 = QuickImportMultiPresetSelection.handleSelection(
            current: step2,
            clickedID: "presetC",
            isShiftPressed: true
        )
        #expect(step3.primaryPresetID == "presetA")
        #expect(step3.selectedPresetIDs == ["presetA"])

        // 4. 當選取 2 個時，Shift+點選主要預覽模板 A：A 被取消，主要預覽自動移轉給剩餘的 C
        let step4 = QuickImportMultiPresetSelection.handleSelection(
            current: step2,
            clickedID: "presetA",
            isShiftPressed: true
        )
        #expect(step4.primaryPresetID == "presetC")
        #expect(step4.selectedPresetIDs == ["presetC"])

        // 5. 普通點選（非 Shift）：重設為單選，並切換主要預覽
        let normal = QuickImportMultiPresetSelection.handleSelection(
            current: step2,
            clickedID: "presetB",
            isShiftPressed: false
        )
        #expect(normal.primaryPresetID == "presetB")
        #expect(normal.selectedPresetIDs == ["presetB"])
    }

    @Test func testQuickImportExportNamingAppendPresetName() {
        // 1. 有原始檔名與副檔名
        let (name1, base1) = QuickImportExportNaming.appendPresetName(
            sourceFilename: "/Users/test/Pictures/DSC01234.JPG",
            fallbackBaseFilename: "PureAspectFrame",
            presetName: "0.5-noise"
        )
        #expect(name1 == "DSC01234_0.5-noise.JPG")
        #expect(base1 == "PureAspectFrame_0.5-noise")

        // 2. 無原始檔名（由相機資訊組成的 fallback，注意冒號被安全替換為底線）
        let (name2, base2) = QuickImportExportNaming.appendPresetName(
            sourceFilename: nil,
            fallbackBaseFilename: "Sony ILCE-7M4",
            presetName: "1:1 白邊"
        )
        #expect(name2 == nil)
        #expect(base2 == "Sony ILCE-7M4_1_1 白邊")

        // 3. 模板名稱包含非法字元（如 / 與 :）自動安全過濾
        let (name3, base3) = QuickImportExportNaming.appendPresetName(
            sourceFilename: "photo.png",
            fallbackBaseFilename: "PureAspectFrame",
            presetName: "16:9/電影"
        )
        #expect(name3 == "photo_16_9_電影.png")
        #expect(base3 == "PureAspectFrame_16_9_電影")
    }

    @Test func testQuickImportRenderingCropSupport() {
        let photo = DemoImageProvider.makeDemoImage()
        let doc = FrameDocument()
        let crop = CropTransform(scale: 2.0, offsetX: 0.1, offsetY: -0.1)

        let fastSlices = QuickImportRendering.fastSlices(document: doc, photo: photo, exif: nil, crop: crop)
        #expect(!fastSlices.isEmpty)

        let slices = QuickImportRendering.slices(document: doc, photo: photo, exif: nil, crop: crop)
        #expect(!slices.isEmpty)
    }

    @Test func testArtworkDetailContentLayoutMetricsAvoidsBottomCover() {
        let viewport = CGSize(width: 1040, height: 760)
        // 1. Chrome 顯示時：保留頂部 (54) 與底部 (130)，中心微幅向上偏移，確保畫布不被底部按鈕遮蓋
        let visibleMetrics = ArtworkDetailPreviewView.contentLayoutMetrics(viewportSize: viewport, isChromeHidden: false)
        #expect(abs(visibleMetrics.maxSize.height - CGFloat(760 - 184)) < 0.001)
        #expect(abs(visibleMetrics.yOffset - CGFloat(-38)) < 0.001)

        // 2. 滿版 / Chrome 隱藏時：完全填滿 viewport，無垂直偏移
        let hiddenMetrics = ArtworkDetailPreviewView.contentLayoutMetrics(viewportSize: viewport, isChromeHidden: true)
        #expect(abs(hiddenMetrics.maxSize.height - CGFloat(760)) < 0.001)
        #expect(abs(hiddenMetrics.yOffset - CGFloat(0)) < 0.001)
    }

    @Test func testEscActionResolvesFullScreenBeforeDismiss() {
        #expect(QuickImportView.resolveEscAction(isCropping: true, isFullScreen: true) == .cancelCrop)
        #expect(QuickImportView.resolveEscAction(isCropping: false, isFullScreen: true) == .exitFullScreen)
        #expect(QuickImportView.resolveEscAction(isCropping: false, isFullScreen: false) == .dismiss)
    }

    @Test func testQuickImportStagePaddingKeepsTemplateRoomInFullScreen() {
        let fullScreenPadding = QuickImportView.stagePadding(isFullScreen: true, isBatchMode: false)
        #expect(fullScreenPadding.top == 32)
        #expect(fullScreenPadding.bottom == 96)
        #expect(fullScreenPadding.leading == 32)
        #expect(fullScreenPadding.trailing == 32)

        let fullScreenBatchPadding = QuickImportView.stagePadding(isFullScreen: true, isBatchMode: true)
        #expect(fullScreenBatchPadding.bottom == 130)

        let windowedSinglePadding = QuickImportView.stagePadding(isFullScreen: false, isBatchMode: false)
        #expect(windowedSinglePadding.top == 54)
        #expect(windowedSinglePadding.bottom == 96)

        let windowedBatchPadding = QuickImportView.stagePadding(isFullScreen: false, isBatchMode: true)
        #expect(windowedBatchPadding.top == 54)
        #expect(windowedBatchPadding.bottom == 130)
    }
}
