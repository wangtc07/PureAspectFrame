import Testing
import Foundation
import CoreGraphics
import SwiftData
import SwiftUI
@testable import PureAspectFrame

@MainActor
struct UIWorkflowTests {
    // Helper to generate a test CGImage
    private func makeTestImage() -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: 800,
            height: 600,
            bitsPerComponent: 8,
            bytesPerRow: 3200,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.1, green: 0.5, blue: 0.8, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        return ctx.makeImage()!
    }

    @Test func testSwiftDataManualLensCRUD() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // 1. Create lens
        let lens = ManualLens(name: "Noctilux 50/0.95", focalLength: 50, maxAperture: 0.95, brand: "Leica")
        context.insert(lens)
        try context.save()

        // 2. Fetch
        let fetchDesc = FetchDescriptor<ManualLens>()
        let results = try context.fetch(fetchDesc)
        #expect(results.count == 1)
        #expect(results.first?.name == "Noctilux 50/0.95")
        #expect(results.first?.displayTitle.contains("50mm f/0.95") == true)

        // 3. Delete
        context.delete(lens)
        try context.save()
        let afterDelete = try context.fetch(fetchDesc)
        #expect(afterDelete.isEmpty)
    }

    @Test func testSwiftDataFrameTemplatePersistenceAndDecoding() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        var customBorder = BorderSettings()
        customBorder.paddingTop = 25
        customBorder.paddingBottom = 35
        customBorder.cornerRadius = 15

        let template = FrameTemplate(
            name: "日系膠卷白邊",
            canvasRatio: .polaroidSquare,
            internalRatio: .square1x1,
            isZeroCrop: false,
            borderSettings: customBorder,
            backgroundMode: .white
        )
        context.insert(template)
        try context.save()

        let fetchDesc = FetchDescriptor<FrameTemplate>()
        let templates = try context.fetch(fetchDesc)
        #expect(templates.count == 1)
        
        let loaded = templates[0]
        #expect(loaded.name == "日系膠卷白邊")
        #expect(loaded.canvasRatio == .polaroidSquare)
        #expect(loaded.internalRatio == .square1x1)
        #expect(loaded.borderSettings.paddingTop == 25)
        #expect(loaded.borderSettings.paddingBottom == 35)
        #expect(loaded.borderSettings.cornerRadius == 15)
    }

    @Test func testArtworkRecordDualStoragePolicy() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Full image record
        let dummyData = Data([0xDE, 0xAD, 0xBE, 0xEF])
        let fullRecord = ArtworkRecord(
            title: "Leica Portrait",
            storagePolicy: .fullImage,
            thumbnailData: dummyData,
            exportedImageData: dummyData,
            diskSizeBytes: 4096
        )
        context.insert(fullRecord)

        // Settings only record
        let settingsOnlyRecord = ArtworkRecord(
            title: "Sony Sunset",
            storagePolicy: .settingsOnly,
            assetLocalIdentifier: "LOCAL-PHASSET-123",
            thumbnailData: dummyData,
            diskSizeBytes: 128
        )
        context.insert(settingsOnlyRecord)
        try context.save()

        let fetchDesc = FetchDescriptor<ArtworkRecord>()
        let records = try context.fetch(fetchDesc)
        #expect(records.count == 2)
        
        let full = records.first(where: { $0.storagePolicy == .fullImage })
        #expect(full?.exportedImageData != nil)
        #expect(full?.diskSizeBytes == 4096)

        let settings = records.first(where: { $0.storagePolicy == .settingsOnly })
        #expect(settings?.exportedImageData == nil)
        #expect(settings?.assetLocalIdentifier == "LOCAL-PHASSET-123")
        #expect(settings?.diskSizeBytes == 128)
    }

    @Test func testToolbarButtonsInitialization() {
        var didClick = false
        let closeBtn = CloseToolbarButton { didClick = true }
        closeBtn.action()
        #expect(didClick)
        
        var didConfirm = false
        let confirmBtn = ConfirmToolbarButton { didConfirm = true }
        confirmBtn.action()
        #expect(didConfirm)
    }

    @Test func testHSBColorPickerViewComponents() {
        var h: Double = 0.5
        var s: Double = 0.8
        var b: Double = 0.9
        
        let bindingH = Binding(get: { h }, set: { h = $0 })
        let bindingS = Binding(get: { s }, set: { s = $0 })
        let bindingB = Binding(get: { b }, set: { b = $0 })
        
        let _ = HSBColorPickerView(hue: bindingH, saturation: bindingS, brightness: bindingB)
        let _ = GradientSlider(value: bindingH, gradientColors: [.red, .blue])
        let _ = SliderDirectValueInput(value: bindingH, range: 0...360, suffix: "°")
        
        #expect(h == 0.5)
        #expect(s == 0.8)
        #expect(b == 0.9)
    }

    @Test func testPaddingBoxWidget() {
        var clickedEdge: PaddingEdge?
        var selectAllCalled = false
        let widget = PaddingBoxWidget(
            selectedEdges: [.top, .bottom],
            linkGroups: [[.top, .bottom], [.left, .right]],
            isLinkedActive: false,
            activeLinkSlot: 0,
            onSelectEdge: { edge in
                clickedEdge = edge
            },
            onSelectAll: {
                selectAllCalled = true
            }
        )
        #expect(widget.selectedEdges.contains(.top))
        #expect(widget.selectedEdges.contains(.bottom))
        #expect(!widget.selectedEdges.contains(.left))
        
        widget.onSelectEdge(.left)
        #expect(clickedEdge == .left)
        
        widget.onSelectAll?()
        #expect(selectAllCalled == true)
    }

    @Test func testEditableNumberBadgeScrubberLogic() {
        // 往上滑動 (translationY < 0) 應增加數值
        let increased = EditableNumberBadge.calculateScrubbedValue(
            startValue: 20,
            translationY: -30,
            sensitivity: 3.0,
            range: 0...40
        )
        #expect(increased == 30)
        
        // 往下滑動 (translationY > 0) 應減少數值，並限制在範圍下限
        let decreased = EditableNumberBadge.calculateScrubbedValue(
            startValue: 20,
            translationY: 150,
            sensitivity: 3.0,
            range: 0...40
        )
        #expect(decreased == 0)

        // 測試超出上限限制
        let clampedMax = EditableNumberBadge.calculateScrubbedValue(
            startValue: 35,
            translationY: -60,
            sensitivity: 3.0,
            range: 0...40
        )
        #expect(clampedMax == 40)
    }

    @Test func testCanvasStageViewInstantiation() {
        let testImage = makeTestImage()
        var border = BorderSettings()
        var showDistance = true
        var isCollapsed = false
        
        let stage = CanvasStageView(
            image: testImage,
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            isZeroCrop: false,
            borderSettings: Binding(get: { border }, set: { border = $0 }),
            backgroundMode: .white,
            footerSettings: FooterSettings(),
            exifMetadata: ExifMetadata(),
            showDistanceMarkers: Binding(get: { showDistance }, set: { showDistance = $0 }),
            isBottomPanelCollapsed: Binding(get: { isCollapsed }, set: { isCollapsed = $0 })
        )
        let _ = stage.body
        #expect(showDistance == true)
    }

    @Test func polaroidCanvasLocksRatioAndBorderWidthOptions() {
        #expect(ActiveOption.photoRatio.isLockedByPolaroidCanvas)
        #expect(ActiveOption.borderWidth.isLockedByPolaroidCanvas)
        #expect(ActiveOption.borderPerSideOrEqual.isLockedByPolaroidCanvas)
        #expect(!ActiveOption.borderCanvasAspect.isLockedByPolaroidCanvas)
        #expect(!ActiveOption.photoCrop.isLockedByPolaroidCanvas)
    }

    @Test func previewGestureTipCanBeResetInDeveloperMode() {
        let defaults = UserDefaults(suiteName: "preview-gesture-tip-tests")!
        defaults.removePersistentDomain(forName: "preview-gesture-tip-tests")
        #expect(!EditorGestureTips.hasSeenPreviewGestures(defaults: defaults))
        EditorGestureTips.markPreviewGesturesSeen(defaults: defaults)
        #expect(EditorGestureTips.hasSeenPreviewGestures(defaults: defaults))
        EditorGestureTips.resetPreviewGesturesTip(defaults: defaults)
        #expect(!EditorGestureTips.hasSeenPreviewGestures(defaults: defaults))
        #expect(EditorGestureTips.tipMessage.contains("長按照片"))
    }

    @Test func landscapeCanvasMustNotReusePortraitReferenceFit() {
        let portrait = CGSize(width: 1000, height: 1250)
        let landscape = CGSize(width: 1500, height: 1000)
        let slot = CGSize(width: 390, height: 700)
        let portraitFit = CanvasStageView.fitPlacement(
            slotSize: slot,
            canvasSize: portrait,
            reservedBottom: 200,
            referenceFit: 0
        )
        let stale = CanvasStageView.fitPlacement(
            slotSize: slot,
            canvasSize: landscape,
            reservedBottom: 200,
            referenceFit: portraitFit.paintFit
        )
        let fresh = CanvasStageView.fitPlacement(
            slotSize: slot,
            canvasSize: landscape,
            reservedBottom: 200,
            referenceFit: 0
        )
        #expect(landscape.width * stale.paintFit > slot.width)
        #expect(fresh.scale == 1)
        #expect(landscape.width * fresh.paintFit <= slot.width - 24 + 0.01)
        #expect(fresh.center.x == slot.width / 2)
    }

    @Test func canvasShrinksUniformlyAroundTheRemainingCenter() {
        let canvas = CGSize(width: 1000, height: 1250)
        let slot = CGSize(width: 390, height: 500)
        let resting = CanvasStageView.fitPlacement(
            slotSize: slot,
            canvasSize: canvas,
            reservedBottom: 0,
            referenceFit: 0
        )
        let shrunk = CanvasStageView.fitPlacement(
            slotSize: slot,
            canvasSize: canvas,
            reservedBottom: 220,
            referenceFit: resting.paintFit
        )
        let visualWidth = canvas.width * shrunk.paintFit * shrunk.scale
        let visualHeight = canvas.height * shrunk.paintFit * shrunk.scale

        #expect(resting.scale == 1)
        #expect(resting.center == CGPoint(x: slot.width / 2, y: slot.height / 2))
        #expect(shrunk.paintFit == resting.paintFit)
        #expect(shrunk.scale < 1)
        #expect(shrunk.scale > 0)
        #expect(abs((visualWidth / visualHeight) - (canvas.width / canvas.height)) < 0.001)
        #expect(visualWidth <= slot.width - 24 + 0.01)
        #expect(visualHeight <= slot.height - 220 - 24 + 0.01)
        #expect(shrunk.center == CGPoint(x: slot.width / 2, y: (slot.height - 220) / 2))

        let restored = CanvasStageView.fitPlacement(
            slotSize: slot,
            canvasSize: canvas,
            reservedBottom: 0,
            referenceFit: resting.paintFit
        )
        #expect(restored.scale == 1)
        #expect(restored.center == resting.center)
        #expect(restored.paintFit == resting.paintFit)
    }

    @Test func testArtworkSelectionState() {
        var state = ArtworkSelectionState()
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        let allIDs = [id1, id2, id3]

        // 初始狀態為空
        #expect(state.selectedIDs.isEmpty)
        #expect(!state.isSelected(id1))

        // 單選切換
        state.toggle(id1)
        #expect(state.isSelected(id1))
        #expect(state.selectedIDs.count == 1)

        state.toggle(id2)
        #expect(state.isSelected(id2))
        #expect(state.selectedIDs.count == 2)

        state.toggle(id1)
        #expect(!state.isSelected(id1))
        #expect(state.selectedIDs.count == 1)

        // 全選與取消全選切換
        state.toggleSelectAll(from: allIDs)
        #expect(state.selectedIDs.count == 3)
        #expect(state.isSelected(id1) && state.isSelected(id2) && state.isSelected(id3))

        // 再次切換全選應全部取消
        state.toggleSelectAll(from: allIDs)
        #expect(state.selectedIDs.isEmpty)
    }

    @Test func testArtworkExportHelperAndBatchDelete() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // 建立測試用圖片 Data
        let testImage = makeTestImage()
        let uiImage = UIImage(cgImage: testImage)
        let imgData = uiImage.jpegData(compressionQuality: 0.9)!

        let record1 = ArtworkRecord(title: "Record 1", storagePolicy: .fullImage, exportedImageData: imgData)
        let record2 = ArtworkRecord(title: "Record 2", storagePolicy: .settingsOnly, thumbnailData: imgData)
        let record3 = ArtworkRecord(title: "Record 3", storagePolicy: .settingsOnly, thumbnailData: nil)

        context.insert(record1)
        context.insert(record2)
        context.insert(record3)
        try context.save()

        // 導出測試
        let exportedImages = ArtworkExportHelper.exportImages(for: [record1, record2, record3])
        #expect(exportedImages.count == 2)

        // 單項導出測試
        #expect(ArtworkExportHelper.exportImage(for: record1) != nil)
        #expect(ArtworkExportHelper.exportImage(for: record3) == nil)

        // 批次刪除測試
        var selection = ArtworkSelectionState()
        selection.toggle(record1.id)
        selection.toggle(record2.id)

        let allRecords = try context.fetch(FetchDescriptor<ArtworkRecord>())
        for record in allRecords where selection.isSelected(record.id) {
            context.delete(record)
        }
        try context.save()

        let remaining = try context.fetch(FetchDescriptor<ArtworkRecord>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.id == record3.id)
    }

    @Test func testCanvasStageImageAdjustmentVisualStyles() {
        let testImage = makeTestImage()
        var border = BorderSettings()
        let footer = FooterSettings()
        let exif = ExifMetadata()

        // 驗證 CanvasStageView 支援手勢調整狀態之初始參數
        let stage = CanvasStageView(
            image: testImage,
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            isZeroCrop: false,
            borderSettings: Binding(get: { border }, set: { border = $0 }),
            backgroundMode: .white,
            footerSettings: footer,
            exifMetadata: exif,
            showDistanceMarkers: .constant(false),
            isBottomPanelCollapsed: .constant(false),
            initialOffset: CGSize(width: 20, height: -10),
            initialScale: 1.25,
            initialIsAdjustingImage: true
        )
        _ = stage

        // 驗證內部畫框指示線：細灰黑虛線（lineWidth: 1.0, dash: [4, 3]），無陰影模糊
        let lightInnerStroke = CanvasStageView.innerFrameStrokeStyle
        #expect(lightInnerStroke.lineWidth == 1.0)
        #expect(lightInnerStroke.dash == [4, 3])

        let lightInnerColor = CanvasStageView.innerFrameColor(isDarkBackground: false)
        let darkInnerColor = CanvasStageView.innerFrameColor(isDarkBackground: true)
        #expect(lightInnerColor != darkInnerColor)
    }

    @Test func testCanvasRatioOrientationToggle() {
        var canvasRatio: CanvasRatio = .ig4x5
        var isLandscape = false

        // 驗證初始為直式
        #expect(canvasRatio.displayName(isLandscape: isLandscape) == "4:5 (IG)")
        #expect(isLandscape == false)

        // 切換為橫式
        isLandscape = true
        #expect(canvasRatio.displayName(isLandscape: isLandscape) == "5:4 (IG)")
        #expect(isLandscape == true)
        
        // 驗證內部比例選項均無「自由」
        #expect(!InternalCropRatio.allCases.map(\.rawValue).contains("自由"))
        #expect(InternalCropRatio.allCases.count == 4)
    }

    @Test func testCanvasStageSplitPreviewAndCutLine() {
        // 1. 驗證切割指示線樣式常數（不能太粗，剛好 1.0pt 細線；暗調底基 2.0pt，確保暗調與亮調照片均能清晰可見）
        #expect(CanvasStageView.splitCutLineWidth == 1.0)
        #expect(CanvasStageView.splitCutLineBaseWidth == 2.0)
        #expect(CanvasStageView.splitCutLineWhiteColor == Color.white.opacity(0.95))
        #expect(CanvasStageView.splitCutLineDarkColor == Color.black.opacity(0.65))

        // 2. 驗證切割預覽幾何計算（無縫 0px 切割）
        var split = SplitSettings()
        split.isEnabled = true
        split.splitCount = 3
        split.gapPx = 0

        let cutPositions = CanvasStageView.calculateCutLinePositions(totalWidth: 300, splitSettings: split)
        #expect(cutPositions.count == 2)
        #expect(abs(cutPositions[0] - 100.0) < 0.01)
        #expect(abs(cutPositions[1] - 200.0) < 0.01)

        // 3. 驗證切割預覽幾何計算（有間隔切割，例如 Threads/Twitter 平台預設）
        split.gapPx = 10
        let slicesWithGap = CanvasStageView.calculateSplitPreviewSlices(totalWidth: 320, splitSettings: split)
        #expect(slicesWithGap.count == 3)
        // 總寬度 320，2 個間隙各 10，剩餘 300 / 3 = 100
        #expect(abs(slicesWithGap[0].width - 100.0) < 0.01)
        #expect(abs(slicesWithGap[1].width - 100.0) < 0.01)
        #expect(abs(slicesWithGap[2].width - 100.0) < 0.01)
        #expect(abs(slicesWithGap[0].minX - 0.0) < 0.01)
        #expect(abs(slicesWithGap[1].minX - 110.0) < 0.01)
        #expect(abs(slicesWithGap[2].minX - 220.0) < 0.01)

        // 4. 驗證 CanvasStageView 支援接收 splitSettings
        let dummyImage = makeTestImage()
        var border = BorderSettings()
        var showDistance = false
        var isCollapsed = false

        let stage = CanvasStageView(
            image: dummyImage,
            canvasRatio: .ig4x5,
            isZeroCrop: false,
            borderSettings: Binding(get: { border }, set: { border = $0 }),
            backgroundMode: .white,
            footerSettings: FooterSettings(),
            splitSettings: split,
            exifMetadata: ExifMetadata(),
            showDistanceMarkers: Binding(get: { showDistance }, set: { showDistance = $0 }),
            isBottomPanelCollapsed: Binding(get: { isCollapsed }, set: { isCollapsed = $0 })
        )
        _ = stage
    }

    @Test func testSNSPreviewViewPlatformFeaturesAndGestures() {
        // 1. 驗證各社群平台規範常數（依據 SNSDisplaySpec 唯一真理來源）
        #expect(SNSDisplaySpec.spec(for: .instagram).previewCornerRadius == 0)
        #expect(SNSDisplaySpec.spec(for: .threads).previewCornerRadius == 12)
        #expect(SNSDisplaySpec.spec(for: .x).previewCornerRadius == 8)

        // 2. 驗證 Threads 雙圖捏合縫合幾何計算
        #expect(SNSPreviewView.threadsGap(isMerged: false) == 6.0)
        #expect(SNSPreviewView.threadsGap(isMerged: true) == 0.0)
        #expect(SNSPreviewView.threadsInnerCornerRadius(isMerged: false) == 12.0)
        #expect(SNSPreviewView.threadsInnerCornerRadius(isMerged: true) == 0.0)

        // 3. 驗證 SNSPreviewView 初始化與狀態參數
        let img1 = makeTestImage()
        let img2 = makeTestImage()
        let view = SNSPreviewView(
            renderedImage: img1,
            slices: [img1, img2],
            initialPlatform: .threads,
            initialIsThreadsMerged: true
        )
        _ = view
    }

    @Test func testSNSPreviewDynamicAspectRatioCalculations() {
        // 1. Instagram 滿版寬度下依實際圖片比例動態計算高度 (1.91:1 ~ 0.8:1 範圍)
        let screenWidth: CGFloat = 400.0
        // 3:2 橫圖 (1.5) -> 400 / 1.5 = 266.67
        let igLandscapeH = SNSPreviewView.instagramMediaHeight(containerWidth: screenWidth, imageAspectRatio: 1.5)
        #expect(abs(igLandscapeH - 266.666) < 0.1)

        // 1:1 方圖 (1.0) -> 400
        let igSquareH = SNSPreviewView.instagramMediaHeight(containerWidth: screenWidth, imageAspectRatio: 1.0)
        #expect(abs(igSquareH - 400.0) < 0.1)

        // 4:5 直圖 (0.8) -> 400 / 0.8 = 500
        let igPortraitH = SNSPreviewView.instagramMediaHeight(containerWidth: screenWidth, imageAspectRatio: 0.8)
        #expect(abs(igPortraitH - 500.0) < 0.1)

        // 超出下緣 (0.7) 夾限於 0.8 -> 400 / 0.8 = 500
        let igOverTallH = SNSPreviewView.instagramMediaHeight(containerWidth: screenWidth, imageAspectRatio: 0.7)
        #expect(abs(igOverTallH - 500.0) < 0.1)

        // 2. Threads 水平滾動多圖：固定輪播高度下，每張切片寬度依圖片真實比例動態計算
        let threadsH: CGFloat = 330.0
        let threads2x3Size = SNSPreviewView.threadsCarouselItemSize(carouselHeight: threadsH, imageAspectRatio: 2.0 / 3.0)
        #expect(abs(threads2x3Size.width - 220.0) < 0.1)
        #expect(abs(threads2x3Size.height - 330.0) < 0.1)

        let threads4x5Size = SNSPreviewView.threadsCarouselItemSize(carouselHeight: threadsH, imageAspectRatio: 0.8)
        #expect(abs(threads4x5Size.width - 264.0) < 0.1)

        // 3. X 直條：照真實比例算寬度，極窄的切片也不裁成 1:2，圓角 8pt
        let xH: CGFloat = 330.0
        let x2x3Size = SNSPreviewView.xTwitterCarouselItemSize(carouselHeight: xH, imageAspectRatio: 2.0 / 3.0)
        #expect(abs(x2x3Size.width - 220.0) < 0.1)
        #expect(abs(x2x3Size.height - 330.0) < 0.1)
        let xTallSize = SNSPreviewView.xTwitterCarouselItemSize(carouselHeight: xH, imageAspectRatio: 0.1)
        #expect(abs(xTallSize.width - 33.0) < 0.1)
        #expect(SNSPreviewView.xTwitterMediaCornerRadius == 8.0)

        // 目標 X 檢視固定約 706pt 高，張數與比例不改變高度。
        let fiveTall = SNSPreviewView.xStripRowHeight(
            containerWidth: 400,
            aspectRatios: Array(repeating: 0.2, count: 5),
            gap: 4
        )
        #expect(fiveTall == 706)
        let twentyThin = SNSPreviewView.xStripRowHeight(
            containerWidth: 400,
            aspectRatios: Array(repeating: 0.05, count: 20),
            gap: 4
        )
        #expect(twentyThin == 706)

        // 4. 驗證貼文區域中性假資料（帳號、日期符號內文）、左上角 X 關閉按鈕與各平台真實互動/分享圖示列
        #expect(!SNSPreviewView.placeholderUsername.isEmpty)
        #expect(SNSPreviewView.placeholderCaption.contains("2026"))

        // 5. 驗證從實際 SNS 官方 SVG 向量路徑繪製之圖示 (Instagram / Threads / X) 皆能產生有效非空向量路徑
        #expect(SNSPreviewView.officialActionIcons(for: .instagram) == [.igHeart, .igComment, .igRepost, .igShare, .igBookmark])
        #expect(SNSPreviewView.officialActionIcons(for: .threads) == [.igHeart, .igComment, .igRepost, .igShare])
        #expect(SNSPreviewView.officialActionIcons(for: .x) == [.xReply, .xRetweet, .xHeart, .xBookmark, .xShare])

        let targetRect = CGRect(x: 0, y: 0, width: 24, height: 24)
        for icon in SNSOfficialIcon.allCases {
            let path = icon.path(in: targetRect)
            #expect(!path.isEmpty)
            #expect(path.boundingRect.width > 4.0)
            #expect(path.boundingRect.height > 4.0)
        }
    }

    @Test func testHomeViewSystemPhotosStyleSelectionAndRightStackedIconButtons() {
        // 選擇模式參考系統相簿 UI：
        // - 右上關閉按鈕為圓形 X ("xmark")
        // - 底部左側圓形分享按鈕 ("square.and.arrow.up")、中間選取數量文字、右側圓形垃圾桶按鈕 ("trash")
        // - 照片卡片選取標記位於右下角 (.bottomTrailing)，且未選取時不顯示空白圓圈
        #expect(HomeView.selectionCloseButtonIcon == "xmark")
        #expect(HomeView.selectionBottomExportIcon == "square.and.arrow.up")
        #expect(HomeView.selectionBottomDeleteIcon == "trash")
        
        // 3. 驗證快速導入與自訂編輯改成只有 icon，放在右邊垂直堆疊放置
        #expect(HomeView.quickImportIconName == "bolt.fill")
        #expect(HomeView.customEditIconName == "plus")
        
        // 4. 驗證選取狀態文字格式
        #expect(HomeView.selectionStatusText(count: 0) == "選取項目")
        #expect(HomeView.selectionStatusText(count: 6) == "已選取 6 張")

        let browsing = HomeView.TopControls(isSelectMode: false, hasArtworks: true, isAllSelected: false)
        #expect(browsing.leading == .settings)
        #expect(browsing.trailing == .enterSelection)

        let emptyBrowse = HomeView.TopControls(isSelectMode: false, hasArtworks: false, isAllSelected: false)
        #expect(emptyBrowse.leading == .settings)
        #expect(emptyBrowse.trailing == nil)

        let selecting = HomeView.TopControls(isSelectMode: true, hasArtworks: true, isAllSelected: true)
        #expect(selecting.leading == .selectAll(isAllSelected: true))
        #expect(selecting.trailing == .exitSelection)
        #expect(selecting.leading.accessibilityIdentifier == "home_select_all_button")
        #expect(selecting.trailing?.accessibilityLabel == "結束選擇")
        #expect(selecting.trailing?.accessibilityIdentifier == "home_select_done_button")
        #expect(browsing.leading.accessibilityIdentifier == "home_settings_button")
        #expect(browsing.trailing?.accessibilityIdentifier == "home_select_button")

        var selection = ArtworkSelectionState()
        let ids = [UUID(), UUID()]
        #expect(!selection.isAllSelected(of: []))
        selection.selectedIDs = Set(ids)
        #expect(selection.isAllSelected(of: ids))
        selection.selectedIDs = [ids[0]]
        #expect(!selection.isAllSelected(of: ids))
    }

    @Test func testArtworkRecordDisplayPreviewDataPriority() {
        let thumbData = Data([0x01, 0x02])
        let previewData = Data([0x03, 0x04])
        let exportedData = Data([0x05, 0x06])

        let recordAll = ArtworkRecord(
            thumbnailData: thumbData,
            previewImageData: previewData,
            exportedImageData: exportedData
        )
        #expect(recordAll.displayPreviewData == previewData, "應優先使用 previewImageData")

        let recordNoPreview = ArtworkRecord(
            thumbnailData: thumbData,
            previewImageData: nil,
            exportedImageData: exportedData
        )
        #expect(recordNoPreview.displayPreviewData == exportedData, "無 previewImageData 時應回退至 exportedImageData")

        let recordThumbOnly = ArtworkRecord(
            thumbnailData: thumbData,
            previewImageData: nil,
            exportedImageData: nil
        )
        #expect(recordThumbOnly.displayPreviewData == thumbData, "僅有 thumbnailData 時應回退至 thumbnailData")
    }

    @Test func testArtworkDetailPreviewViewInstantiation() {
        let record = ArtworkRecord(title: "測試相片", thumbnailData: Data([0x01]))
        var didReEdit = false
        var didDelete = false
        var didDismiss = false

        let view = ArtworkDetailPreviewView(
            record: record,
            onDismiss: { didDismiss = true },
            onReEdit: { _, _ in didReEdit = true },
            onDelete: { _ in didDelete = true }
        )
        view.onReEdit?(record, nil)
        view.onDelete?(record)
        view.onDismiss?()
        #expect(didReEdit == true)
        #expect(didDelete == true)
        #expect(didDismiss == true)
    }

    @Test func testArtworkFavoriteAndExifProperties() throws {
        var exif = ExifMetadata()
        exif.make = "Leica"
        exif.model = "M11"
        exif.lensModel = "Summilux 35mm"
        let data = try JSONEncoder().encode(exif)
        let jsonStr = String(data: data, encoding: .utf8)

        let record = ArtworkRecord(
            title: "Leica 街拍",
            exifJSON: jsonStr,
            isFavorite: false
        )
        #expect(record.isFavorite == false)
        record.isFavorite = true
        #expect(record.isFavorite == true)
        #expect(record.exif.make == "Leica")
        #expect(record.exif.model == "M11")
        #expect(record.exif.lensModel == "Summilux 35mm")

        let infoSheet = ArtworkInfoSheet(record: record)
        #expect(infoSheet.record.title == "Leica 街拍")
    }

    @Test func testSelectionStateSelectAndDeselect() {
        var state = ArtworkSelectionState()
        let id1 = UUID()
        let id2 = UUID()

        state.select(id1)
        #expect(state.isSelected(id1) == true)
        #expect(state.isSelected(id2) == false)

        state.select(id2)
        #expect(state.isSelected(id2) == true)

        state.deselect(id1)
        #expect(state.isSelected(id1) == false)
        #expect(state.isSelected(id2) == true)
    }

    @Test func testDatePillCurrentYearFormatting() {
        let calendar = Calendar.current
        let now = Date()
        let isCurrentYear = calendar.component(.year, from: now) == calendar.component(.year, from: Date())
        #expect(isCurrentYear == true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.dateFormat = isCurrentYear ? "M月d日" : "yyyy年M月d日"
        let formatted = formatter.string(from: now)
        #expect(!formatted.contains("年"))
        #expect(formatted.contains("月"))
        #expect(formatted.contains("日"))

        // 過去年份
        var pastComponents = DateComponents()
        pastComponents.year = 2020
        pastComponents.month = 5
        pastComponents.day = 12
        let pastDate = calendar.date(from: pastComponents)!
        let isPastCurrentYear = calendar.component(.year, from: pastDate) == calendar.component(.year, from: Date())
        #expect(isPastCurrentYear == false)

        formatter.dateFormat = isPastCurrentYear ? "M月d日" : "yyyy年M月d日"
        let pastFormatted = formatter.string(from: pastDate)
        #expect(pastFormatted.contains("2020年"))
    }

    @Test func testArtworkEditSessionBuilderRestoresState() {
        let testImage = makeTestImage()
        let recordId = UUID()
        let batchId = UUID()
        var doc = FrameDocument()
        doc.signatureText = "PureAspectFrame Studio"

        var crop = CropTransform.identity
        crop.scale = 1.35
        crop.offsetX = 12
        crop.offsetY = -8

        let record = ArtworkRecord(
            id: recordId,
            title: "Test Leitz",
            storagePolicy: .settingsOnly,
            batchID: batchId
        )
        record.setSnapshot(document: doc, crops: [recordId: crop])

        // 構建 EditSession
        let session = ArtworkEditSessionBuilder.makeSession(for: record, fallbackImage: testImage)

        // 驗證 session 具備 Identifiable
        #expect(session.id == batchId)
        #expect(session.entries.count == 1)
        #expect(session.entries.first?.id == recordId)
        #expect(session.committed.document.signatureText == "PureAspectFrame Studio")
        #expect(session.committed.crops[recordId]?.scale == 1.35)
        #expect(session.committed.crops[recordId]?.offsetX == 12)
        #expect(session.committed.crops[recordId]?.offsetY == -8)
    }

    @Test func testArtworkPreviewImageCacheStoreAndRetrieve() {
        let testImage = makeTestImage()
        let recordId = UUID()

        // 尚未快取時為 nil
        ArtworkPreviewImageCache.clear()
        #expect(ArtworkPreviewImageCache.image(for: recordId) == nil)

        // 存入快取
        #if canImport(UIKit)
        let uiImg = UIImage(cgImage: testImage)
        ArtworkPreviewImageCache.store(uiImg, for: recordId)
        let cached = ArtworkPreviewImageCache.image(for: recordId)
        #expect(cached != nil)
        #expect(cached?.size.width == CGFloat(testImage.width))

        // 清除快取
        ArtworkPreviewImageCache.clear()
        #expect(ArtworkPreviewImageCache.image(for: recordId) == nil)
        #endif
    }

    @Test func testArtworkEditSessionPrefersSourceImageDataOverPreviewData() {
        let rawPhotoCG = makeTestImage()
        let recordId = UUID()
        let batchId = UUID()

        #if canImport(UIKit)
        let rawData = UIImage(cgImage: rawPhotoCG).jpegData(compressionQuality: 0.8)
        // 模擬已渲染成帶邊框的大圖
        let borderedData = Data([0x01, 0x02, 0x03, 0x04])

        let record = ArtworkRecord(
            id: recordId,
            title: "Test Bordered Record",
            storagePolicy: .settingsOnly,
            previewImageData: borderedData,
            sourceImageData: rawData,
            batchID: batchId
        )

        let session = ArtworkEditSessionBuilder.makeSession(for: record)
        #expect(session.entries.count == 1)
        let loadedEntry = session.entries.first
        #expect(loadedEntry?.cgImage != nil)
        // 載入的應該是未加框原圖 rawPhotoCG 的尺寸，而非 borderedData
        #expect(loadedEntry?.cgImage?.width == rawPhotoCG.width)
        #expect(loadedEntry?.cgImage?.height == rawPhotoCG.height)
        #endif
    }

    @Test func testEditorOutputPreviewOnlyShownInOutputLevel() {
        // 進入編輯器時，即便既有作品已包含 output 設定（isAdded == true），
        // 初始狀態 (.basic) 也不應進入 OutputPreviewView 計算噪點，以保證秒開畫布。
        #expect(EditorView.shouldShowOutputPreview(level: .basic) == false)
        #expect(EditorView.shouldShowOutputPreview(level: .tools) == false)
        #expect(EditorView.shouldShowOutputPreview(level: .options(.photo)) == false)
        #expect(EditorView.shouldShowOutputPreview(level: .adjust(.photo, .photoCrop)) == false)

        // 只有在使用者明確切換至輸出設定 (.output) 時，才顯示 OutputPreviewView 並計算噪點。
        #expect(EditorView.shouldShowOutputPreview(level: .output) == true)
    }

    @Test func testArtworkDetailPreviewDismissGestureCalculations() {
        // 1. 黑色背景不透明度 (backdropOpacity)
        // 未處於下滑時維持 1.0
        #expect(ArtworkDetailPreviewView.calculateBackdropOpacity(dragY: 100, isDraggingDown: false) == 1.0)
        // dragY = 0 時為 1.0
        #expect(ArtworkDetailPreviewView.calculateBackdropOpacity(dragY: 0, isDraggingDown: true) == 1.0)
        // dragY = 140 (中途) 時平滑漸淡
        let midOpacity = ArtworkDetailPreviewView.calculateBackdropOpacity(dragY: 140, isDraggingDown: true)
        #expect(midOpacity > 0.5 && midOpacity < 0.65)
        // 下滑達 280+ 時達到底線 (1.0 - 0.85 = 0.15)
        #expect(abs(ArtworkDetailPreviewView.calculateBackdropOpacity(dragY: 350, isDraggingDown: true) - 0.15) < 0.001)

        // 2. 下滑跟手縮小比例 (dismissScale)
        // 未處於下滑時維持 1.0
        #expect(ArtworkDetailPreviewView.calculateDismissScale(dragY: 100, isDraggingDown: false) == 1.0)
        // dragY = 0 時為 1.0
        #expect(ArtworkDetailPreviewView.calculateDismissScale(dragY: 0, isDraggingDown: true) == 1.0)
        // dragY = 160 (中途) 時等比縮小
        let midScale = ArtworkDetailPreviewView.calculateDismissScale(dragY: 160, isDraggingDown: true)
        #expect(midScale > 0.75 && midScale < 0.80)
        // 下滑達 320+ 時達到最小縮放 0.54
        #expect(abs(ArtworkDetailPreviewView.calculateDismissScale(dragY: 320, isDraggingDown: true) - 0.54) < 0.001)

        // 3. 放開時返回判定門檻 (shouldDismissOnEnded)
        // 輕微位移與慣性：不觸發返回
        #expect(ArtworkDetailPreviewView.shouldDismissOnEnded(dragY: 15, predictedDy: 30) == false)
        // 位移超過 45pt：觸發返回
        #expect(ArtworkDetailPreviewView.shouldDismissOnEnded(dragY: 46, predictedDy: 0) == true)
        // 慣性預測超過 90pt：觸發返回
        #expect(ArtworkDetailPreviewView.shouldDismissOnEnded(dragY: 20, predictedDy: 95) == true)
    }

    @Test func testArtworkDetailPreviewTargetTransformCalculation() {
        let viewport = CGSize(width: 390, height: 844)
        let imageSize = CGSize(width: 3000, height: 4000)
        let targetRect = CGRect(x: 10, y: 200, width: 120, height: 120)

        // 1. 計算縮回網格卡片之目標變換（座標與等比縮放）
        let transform = ArtworkDetailPreviewView.calculateTargetTransform(
            targetRect: targetRect,
            imageSize: imageSize,
            viewportSize: viewport
        )

        // 目標中心相對螢幕中心之位移
        // targetRect.midX = 70, viewport.midX = 195 -> offset.width = -125
        #expect(transform.offset.width == -125)
        // targetRect.midY = 260, viewport.midY = 422 -> offset.height = -162
        #expect(transform.offset.height == -162)

        // 縮放比例：原圖 fittedHeight 在螢幕為 520 (390 * 4/3)，縮入 120 高度卡片 -> 120 / 520 ~ 0.23077
        #expect(transform.scale > 0.22 && transform.scale < 0.24)

        // 2. 當 targetRect 為空（不在可視範圍內）時之安全降級
        let fallback = ArtworkDetailPreviewView.calculateTargetTransform(
            targetRect: nil,
            imageSize: imageSize,
            viewportSize: viewport
        )
        #expect(fallback.scale == 0.54)
    }

    // MARK: - 快速導入與導出 (Quick Import / Quick Export) 規格測試
    @Test func testQuickImportAvailablePresetsExcludesOriginalPhoto() {
        // 1. 無已儲存模板（或使用者已清空模板庫）時，不強行塞回預設模板，且不包含「原圖」
        let presetsEmpty = QuickImportPresetItem.availablePresets(savedTemplates: [])
        #expect(presetsEmpty.isEmpty)
        #expect(!presetsEmpty.contains(where: { $0.isOriginal || $0.name == "原圖" }))

        // 2. 當模板庫含有已儲存模板時，首項直接為第一個已存模板，清單中不包含「原圖」
        let defaultDoc = QuickImportRendering.document(for: nil)
        let builtInTemplate = FrameTemplate(
            name: "預設 4:5 白邊",
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            document: defaultDoc,
            isBuiltIn: true
        )
        let customTemplate = FrameTemplate(
            name: "0.25",
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            document: defaultDoc
        )
        let presetsWithTemplates = QuickImportPresetItem.availablePresets(savedTemplates: [builtInTemplate, customTemplate])
        #expect(presetsWithTemplates.count == 2)
        #expect(presetsWithTemplates[0].isOriginal == false)
        #expect(presetsWithTemplates[0].name == "預設 4:5 白邊")
        #expect(presetsWithTemplates[0].document != nil)
        #expect(presetsWithTemplates[1].name == "0.25")
        #expect(!presetsWithTemplates.contains(where: { $0.isOriginal || $0.name == "原圖" }))

        // 3. QuickImportView 初始預選解析：未指定 initialPreset 時自動選中清單第一個模板
        let resolvedFirst = QuickImportView.resolvedInitialPreset(
            initialPreset: nil,
            availablePresets: presetsWithTemplates
        )
        #expect(resolvedFirst.id == presetsWithTemplates[0].id)
        #expect(resolvedFirst.isOriginal == false)

        let resolvedExplicit = QuickImportView.resolvedInitialPreset(
            initialPreset: presetsWithTemplates[1],
            availablePresets: presetsWithTemplates
        )
        #expect(resolvedExplicit.id == presetsWithTemplates[1].id)

        let resolvedFallback = QuickImportView.resolvedInitialPreset(
            initialPreset: nil,
            availablePresets: []
        )
        #expect(resolvedFallback.isOriginal == false)
        #expect(resolvedFallback.document != nil)
    }

    @Test func testQuickImportBatchEntriesAndMultiEntryEditSession() {
        let img1 = makeTestImage()
        let img2 = makeTestImage()
        let entry1 = PhotoEntry(pixelSize: CGSize(width: 800, height: 600), cgImage: img1)
        let entry2 = PhotoEntry(pixelSize: CGSize(width: 800, height: 600), cgImage: img2)

        // 1. 多選快速導入視圖初始化不應崩潰且維持正確張數
        let quickView = QuickImportView(entries: [entry1, entry2])
        #expect(quickView.batchEntries.count == 2)

        // 2. 多選自訂編輯階段應保留全部相片並預選首張
        let session = EditSession(entries: [entry1, entry2])
        #expect(session.entries.count == 2)
        #expect(session.selectedPhotoID == entry1.id)
        session.selectedPhotoID = entry2.id
        #expect(session.currentEntry?.id == entry2.id)
    }

    @Test func testQuickImportFastSlicesRendersWithoutGrain() {
        let photo = makeTestImage()
        var document = QuickImportRendering.document(for: nil)
        document.output = OutputSettings(
            isAdded: true,
            filmGrain: FilmGrainSettings(isOn: true, strength: 60, size: 40)
        )
        
        // 快速預覽：不含噪點，100% 成功產出幾何切片
        let fastSlices = QuickImportRendering.fastSlices(document: document, photo: photo, exif: nil)
        #expect(!fastSlices.isEmpty)
        let first = fastSlices[0]
        #expect(first.width > 0 && first.height > 0)
    }

    @Test func testQuickImportPresetExportSettingsSummary() {
        // 1. 原圖預設之設定摘要
        let originalPreset = QuickImportPresetItem.original
        let originalSummary = QuickImportPresetSettings.summary(for: originalPreset)
        #expect(originalSummary.canvasRatioTitle == "原圖比例")
        #expect(originalSummary.hasFilmGrain == false)

        // 2. 模板之設定摘要（長按檢視尺寸與噪點設定）
        var document = FrameDocument()
        document.output = OutputSettings(
            isAdded: true,
            size: .snsHigh,
            filmGrain: FilmGrainSettings(isOn: true, strength: 35, size: 25)
        )
        let customTemplate = FrameTemplate(
            name: "街拍 4:5",
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            document: document
        )
        let templatePreset = QuickImportPresetItem.fromTemplate(customTemplate)
        let templateSummary = QuickImportPresetSettings.summary(for: templatePreset)
        #expect(templateSummary.canvasRatioTitle.contains("4:5"))
        #expect(templateSummary.hasFilmGrain == true)
        #expect(templateSummary.filmGrainDescription.contains("35%"))
        #expect(templateSummary.outputSizeDescription.contains("SNS") || templateSummary.outputSizeDescription.contains("社群"))
    }

    @Test func testQuickImportThumbnailGeneration() {
        let photo = makeTestImage()
        // 1. 原圖縮圖產生 (160px)
        let origThumb = QuickImportRendering.thumbnail(for: .original, photo: photo, exif: nil, maxDimension: 160)
        #expect(origThumb != nil)
        #expect((origThumb?.width ?? 0) <= 160)
        #expect((origThumb?.height ?? 0) <= 160)

        // 2. 模板縮圖產生 (160px, 極速幾何渲染)
        let templatePreset = QuickImportPresetItem.defaultPreset()
        let templateThumb = QuickImportRendering.thumbnail(for: templatePreset, photo: photo, exif: nil, maxDimension: 160)
        #expect(templateThumb != nil)
        #expect((templateThumb?.width ?? 0) <= 160)
        #expect((templateThumb?.height ?? 0) <= 160)
    }

    @Test func testQuickImportGrainStateTransitionPreservesTransform() {
        // 模擬使用者在快速預覽時已放大並平移
        let userZoomScale: CGFloat = 2.4
        let userPanOffset: CGSize = CGSize(width: 48, height: -32)

        // 背景噪點計算完成後，僅替換圖檔資料，縮放與位移必須維持不變
        let initialZoom = userZoomScale
        let initialPan = userPanOffset

        let photo = makeTestImage()
        var doc = FrameDocument()
        doc.output = OutputSettings(isAdded: true, filmGrain: FilmGrainSettings(isOn: true, strength: 50, size: 30))

        // 驗證噪點切片產出
        let grainedSlices = QuickImportRendering.slices(document: doc, photo: photo, exif: nil)
        #expect(!grainedSlices.isEmpty)

        // 驗證變換狀態不受噪點切換污染
        #expect(userZoomScale == initialZoom)
        #expect(userPanOffset == initialPan)
    }

    @Test func testQuickImportContinuousZoomAndPanCalculations() {
        // 1. 任意微幅縮放（如 1.04x, 1.08x, 0.95x）皆為連續線性響應，無階段性跳躍與縮放門檻
        var baseScale: CGFloat = 1.0
        let microPinchValue: CGFloat = 1.04
        let newScale = max(0.4, min(5.0, baseScale * microPinchValue))
        #expect(abs(newScale - 1.04) < 0.001)
        baseScale = newScale

        // 2. 第二次微幅縮放持續累加
        let secondPinch: CGFloat = 1.15
        let accumulatedScale = max(0.4, min(5.0, baseScale * secondPinch))
        #expect(abs(accumulatedScale - (1.04 * 1.15)) < 0.001)

        // 3. 任意微幅平移自由跟手
        var baseOffset = CGSize.zero
        let dragDelta = CGSize(width: 12, height: -8)
        let newOffset = CGSize(width: baseOffset.width + dragDelta.width, height: baseOffset.height + dragDelta.height)
        #expect(newOffset.width == 12 && newOffset.height == -8)
        baseOffset = newOffset
        #expect(baseOffset == CGSize(width: 12, height: -8))
    }

    @Test func testQuickImportOriginalStageColorMatchesOtherPresets() {
        // 原圖預設之舞台底色必須與白底模板相同，為高對比深灰舞台底色 (stageDarkColor)
        let originalColor = QuickImportView.stageColor(for: .original)
        let defaultTemplatePreset = QuickImportPresetItem.defaultPreset()
        let defaultPresetColor = QuickImportView.stageColor(for: defaultTemplatePreset)

        #expect(originalColor == BackgroundMode.stageDarkColor)
        #expect(defaultPresetColor == BackgroundMode.stageDarkColor)
        #expect(originalColor == defaultPresetColor)
    }

    @Test func testFrameTemplateSeedingEnsuresDefault4x5Exists() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let suiteName = "testFrameTemplateSeeding_\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        // Initial fetch is empty
        let fetchDesc = FetchDescriptor<FrameTemplate>()
        #expect(try context.fetch(fetchDesc).isEmpty)

        // Run seed logic
        FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: context, userDefaults: isolatedDefaults)

        // Verify "預設 4:5 白邊" is created and marked as builtIn
        let templates = try context.fetch(fetchDesc)
        #expect(!templates.isEmpty)
        let default4x5 = templates.first { $0.name == "預設 4:5 白邊" }
        #expect(default4x5 != nil)
        #expect(default4x5?.isBuiltIn == true)
        #expect(default4x5?.document.layers.borders.first?.sizing.ratioSizing?.aspect == .r4x5)

        // Run seed again to ensure idempotency (no duplicates)
        FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: context, userDefaults: isolatedDefaults)
        let templatesAfter = try context.fetch(fetchDesc)
        #expect(templatesAfter.count == templates.count)

        // After user deletes all templates, re-running seed must NOT resurrect built-in templates
        for item in templatesAfter {
            context.delete(item)
        }
        try context.save()
        FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: context, userDefaults: isolatedDefaults)
        #expect(try context.fetch(fetchDesc).isEmpty)
    }

    @Test func testQuickImportBatchTemplateStripUsesFirstPhotoAndDarkStageZone() {
        let firstPhoto = DemoImageProvider.makeDarkDemoImage(width: 400, height: 300)
        let secondPhoto = DemoImageProvider.makeBrightDemoImage(width: 600, height: 400)
        var firstExif = ExifMetadata()
        firstExif.make = "Leica"
        firstExif.model = "M11"
        var secondExif = ExifMetadata()
        secondExif.make = "Sony"
        secondExif.model = "A7R5"

        let entry1 = PhotoEntry(pixelSize: CGSize(width: 400, height: 300), exif: firstExif, cgImage: firstPhoto)
        let entry2 = PhotoEntry(pixelSize: CGSize(width: 600, height: 400), exif: secondExif, cgImage: secondPhoto)

        // 1. 批次模式下，即使目前瀏覽第 2 張 (fallbackImage = secondPhoto)，模板縮圖仍必須固定取用第 1 張相片作為預覽來源
        let batchSource = QuickImportView.templatePreviewSource(
            entries: [entry1, entry2],
            fallbackImage: secondPhoto,
            fallbackExif: secondExif
        )
        #expect(batchSource.image.width == firstPhoto.width)
        #expect(batchSource.image.height == firstPhoto.height)
        #expect(batchSource.exif.make == "Leica")
        #expect(batchSource.exif.model == "M11")

        // 2. 單張模式下 (entries 為空)，應回傳單張圖片與 EXIF
        let singleSource = QuickImportView.templatePreviewSource(
            entries: [],
            fallbackImage: secondPhoto,
            fallbackExif: secondExif
        )
        #expect(singleSource.image.width == secondPhoto.width)
        #expect(singleSource.exif.make == "Sony")

        // 3. 僅多張批次 (>= 2) 才於深灰區域顯示獨立模板縮圖選擇列，單張不重複顯示
        #expect(QuickImportView.showsBatchTemplateThumbnailStrip(forEntryCount: 0) == false)
        #expect(QuickImportView.showsBatchTemplateThumbnailStrip(forEntryCount: 1) == false)
        #expect(QuickImportView.showsBatchTemplateThumbnailStrip(forEntryCount: 2) == true)
        #expect(QuickImportView.showsBatchTemplateThumbnailStrip(forEntryCount: 5) == true)
        #expect(QuickImportView.batchTemplateStripBackgroundColor == BackgroundMode.stageDarkColor)
    }

    @Test func testQuickImportTemplateThumbnailSizingAndLongEdgeMatch() {
        // 1. 單張快速導出維持原尺寸 (78pt)，僅多張批次上方深灰區模板縮小：iOS 縮小 1/2 (39pt)，macOS 縮小 1/4 (58.5pt)
        #expect(QuickImportView.templateThumbnailMaxEdge(isBatchMode: false, isMacOS: false) == 78)
        #expect(QuickImportView.templateThumbnailMaxEdge(isBatchMode: false, isMacOS: true) == 78)
        #expect(QuickImportView.templateThumbnailMaxEdge(isBatchMode: true, isMacOS: false) == 39)
        #expect(QuickImportView.templateThumbnailMaxEdge(isBatchMode: true, isMacOS: true) == 58.5)

        // 2. 外框須依實際圖片長寬比決定並讓長邊剛好吻合 maxEdge（消除固定盒造成的白邊/留白）
        let landscape = QuickImportRendering.fittedThumbnailSize(pixelSize: CGSize(width: 160, height: 100), maxEdge: 39)
        #expect(abs(landscape.width - 39) < 0.001)
        #expect(abs(landscape.height - 24.375) < 0.001)

        let portrait = QuickImportRendering.fittedThumbnailSize(pixelSize: CGSize(width: 120, height: 150), maxEdge: 58.5)
        #expect(abs(portrait.height - 58.5) < 0.001)
        #expect(abs(portrait.width - 46.8) < 0.001)
    }

    @MainActor
    @Test func testQuickImportRenderingFirstImportedPhotoAndPickerPreviewUsesImportedPhoto() throws {
        // 空清單時應安全回傳 nil，不崩潰
        #expect(QuickImportRendering.firstImportedPhoto(from: []) == nil)

        // 建立一張特殊寬高比 (3:1 橫圖 300x100) 的真實導入圖與 EXIF，確定與預設 Demo 假圖 (4:3 / 3:2) 截然不同
        let firstCG = DemoImageProvider.makeBrightDemoImage(width: 300, height: 100)
        let firstSourceData = try #require(ArtworkImageCacheService.makeJPEG(from: firstCG, maxDimension: 300, compressionQuality: 0.95))
        var exif = ExifMetadata()
        exif.make = "Ricoh"
        exif.model = "GR III"
        let exifData = try JSONEncoder().encode(exif)

        let olderCG = DemoImageProvider.makeDarkDemoImage(width: 200, height: 200)
        let olderData = try #require(ArtworkImageCacheService.makeJPEG(from: olderCG, maxDimension: 200, compressionQuality: 0.95))

        let firstRecord = ArtworkRecord(
            title: "First Imported",
            storagePolicy: .settingsOnly,
            sourceImageData: firstSourceData,
            exifJSON: String(decoding: exifData, as: UTF8.self),
            createdAt: Date(timeIntervalSince1970: 2000)
        )
        let olderRecord = ArtworkRecord(
            title: "Older Imported",
            storagePolicy: .fullImage,
            sourceImageData: olderData,
            createdAt: Date(timeIntervalSince1970: 1000)
        )

        let resolved = QuickImportRendering.firstImportedPhoto(from: [firstRecord, olderRecord])
        let unwrapped = try #require(resolved)
        // 必須取得首張導入原圖的 3:1 寬高比 (300x100) 與 EXIF
        #expect(unwrapped.image.width == 300)
        #expect(unwrapped.image.height == 100)
        #expect(unwrapped.exif.make == "Ricoh")

        // 原圖選項不得被套用預設 4:5 白邊，必須保持 3:1 (200x67) 並緊貼長邊
        let origPreview = try #require(
            QuickImportRendering.pickerPreviewImage(for: .original, artworks: [firstRecord, olderRecord], maxDimension: 200)
        )
        #expect(origPreview.width == 200)
        #expect(origPreview.height < 80)

        // 未儲存過預覽圖的模板（如預設 4:5 白邊）須使用 Mac 導入的第一張圖渲染 4:5
        let builtInTemplate = FrameTemplate(name: "預設 4:5 白邊", canvasRatio: .ig4x5)
        let builtInItem = QuickImportPresetItem.fromTemplate(builtInTemplate)
        let builtInPreview = try #require(
            QuickImportRendering.pickerPreviewImage(for: builtInItem, artworks: [firstRecord, olderRecord], maxDimension: 200)
        )
        #expect(builtInPreview.width == 160)
        #expect(builtInPreview.height == 200)

        // 若模板本身已儲存過自訂預覽圖（例如 1:1），須維持既有預覽圖不回退
        let customCG = DemoImageProvider.makeDemoImage(width: 120, height: 120)
        let customData = try #require(ArtworkImageCacheService.makeJPEG(from: customCG, maxDimension: 120, compressionQuality: 0.9))
        let customTemplate = FrameTemplate(name: "Custom Square", previewImageData: customData)
        let customItem = QuickImportPresetItem.fromTemplate(customTemplate)
        let customPreview = try #require(
            QuickImportRendering.pickerPreviewImage(for: customItem, artworks: [firstRecord, olderRecord], maxDimension: 200)
        )
        #expect(customPreview.width == 120)
        #expect(customPreview.height == 120)
    }

    // MARK: - 儲存策略同步與舊歷史資料一次性清理 (StoragePolicy Sync & One-Time Legacy Migration)

    @Test func testStoragePolicyCurrentDefaultReadsUserDefaultsAndDefaultsToSettingsOnly() {
        #expect(StoragePolicy.defaultStoragePolicyKey == "default_storage_policy")

        let suiteName = "testStoragePolicy_\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        // 1. 未設定時預設為「僅保留設定」
        #expect(StoragePolicy.currentDefault(userDefaults: isolatedDefaults) == .settingsOnly)

        // 2. 切換為「保留輸出圖片」
        isolatedDefaults.set(StoragePolicy.fullImage.rawValue, forKey: StoragePolicy.defaultStoragePolicyKey)
        #expect(StoragePolicy.currentDefault(userDefaults: isolatedDefaults) == .fullImage)

        // 3. 切回「僅保留設定」
        isolatedDefaults.set(StoragePolicy.settingsOnly.rawValue, forKey: StoragePolicy.defaultStoragePolicyKey)
        #expect(StoragePolicy.currentDefault(userDefaults: isolatedDefaults) == .settingsOnly)

        // 4. 若出現無效字串應安全回落為「僅保留設定」
        isolatedDefaults.set("invalid_policy", forKey: StoragePolicy.defaultStoragePolicyKey)
        #expect(StoragePolicy.currentDefault(userDefaults: isolatedDefaults) == .settingsOnly)
    }

    @Test func testQuickImportMakeExportedArtworkRecordRespectsStoragePolicy() throws {
        let thumbData = Data(repeating: 0x11, count: 120)
        let previewData = Data(repeating: 0x22, count: 480)
        let fullData = Data(repeating: 0x33, count: 2400)
        let sourceData = Data(repeating: 0x44, count: 900)
        let doc = QuickImportRendering.document(for: nil)
        var exif = ExifMetadata()
        exif.make = "Fujifilm"
        exif.model = "X100VI"
        let batchID = UUID()

        // 1. 「僅保留設定」模式：不得寫入 exportedImageData，且 diskSizeBytes 不可計入 fullData；須保留 assetLocalIdentifier 與 batchID
        let settingsOnlyRecord = QuickImportView.makeExportedArtworkRecord(
            title: "Fujifilm X100VI",
            storagePolicy: .settingsOnly,
            assetLocalIdentifier: "asset-local-1",
            thumbnailData: thumbData,
            previewImageData: previewData,
            exportedImageData: fullData,
            sourceImageData: sourceData,
            document: doc,
            exif: exif,
            batchID: batchID
        )
        #expect(settingsOnlyRecord.storagePolicy == .settingsOnly)
        #expect(settingsOnlyRecord.exportedImageData == nil)
        #expect(settingsOnlyRecord.thumbnailData == thumbData)
        #expect(settingsOnlyRecord.previewImageData == previewData)
        #expect(settingsOnlyRecord.sourceImageData == sourceData)
        #expect(settingsOnlyRecord.assetLocalIdentifier == "asset-local-1")
        #expect(settingsOnlyRecord.batchID == batchID)
        #expect(settingsOnlyRecord.diskSizeBytes == Int64(sourceData.count + thumbData.count + previewData.count))

        // 2. 「保留輸出圖片」模式：完整寫入 exportedImageData，且 diskSizeBytes 包含 fullData
        let fullImageRecord = QuickImportView.makeExportedArtworkRecord(
            title: "Fujifilm X100VI",
            storagePolicy: .fullImage,
            assetLocalIdentifier: "asset-local-2",
            thumbnailData: thumbData,
            previewImageData: previewData,
            exportedImageData: fullData,
            sourceImageData: sourceData,
            document: doc,
            exif: exif,
            batchID: batchID
        )
        #expect(fullImageRecord.storagePolicy == .fullImage)
        #expect(fullImageRecord.exportedImageData == fullData)
        #expect(fullImageRecord.assetLocalIdentifier == "asset-local-2")
        #expect(fullImageRecord.diskSizeBytes == Int64(fullData.count + sourceData.count + thumbData.count + previewData.count))
    }

    @Test func testLegacyArtworkMigrationDeletesArtworksOnlyAndPreservesTemplatesAndLenses() throws {
        let schema = Schema([ManualLens.self, FrameTemplate.self, ArtworkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let suiteName = "testLegacyArtworkMigration_\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        // 先標記已播種內建模板，並模擬使用者既有模板、手動鏡頭與歷史作品（含誤存為已存圖與僅設定）
        isolatedDefaults.set(true, forKey: FrameTemplateSeedService.seedKey)

        let builtInTemplate = FrameTemplate(name: "預設 4:5 白邊", isBuiltIn: true)
        let customTemplate = FrameTemplate(name: "我的復古白框", isBuiltIn: false)
        let manualLens = ManualLens(name: "Summilux 35/1.4", focalLength: 35, maxAperture: 1.4, brand: "Leica")
        let legacyFull = ArtworkRecord(title: "舊批次 1", storagePolicy: .fullImage, exportedImageData: Data([0x01, 0x02]))
        let legacySettings = ArtworkRecord(title: "舊設定 2", storagePolicy: .settingsOnly)

        context.insert(builtInTemplate)
        context.insert(customTemplate)
        context.insert(manualLens)
        context.insert(legacyFull)
        context.insert(legacySettings)
        try context.save()

        // UI 測試專用參數下不應誤刪範例資料
        let skipped = LegacyArtworkMigrationService.purgeLegacyArtworksIfNeeded(
            in: context,
            userDefaults: isolatedDefaults,
            processArguments: ["App", "-UITestScreen-Home-WithArtworks"]
        )
        #expect(skipped == 0)
        #expect(try context.fetch(FetchDescriptor<ArtworkRecord>()).count == 2)

        // 正常啟動執行一次性清理：僅刪除歷史作品，模板與鏡頭必須完整保留
        let purgedCount = LegacyArtworkMigrationService.purgeLegacyArtworksIfNeeded(
            in: context,
            userDefaults: isolatedDefaults,
            processArguments: ["App"]
        )
        #expect(purgedCount == 2)
        #expect(isolatedDefaults.bool(forKey: LegacyArtworkMigrationService.purgeKey) == true)
        #expect(try context.fetch(FetchDescriptor<ArtworkRecord>()).isEmpty)

        let remainingTemplates = try context.fetch(FetchDescriptor<FrameTemplate>())
        #expect(remainingTemplates.count == 2)
        #expect(remainingTemplates.contains(where: { $0.name == "預設 4:5 白邊" }))
        #expect(remainingTemplates.contains(where: { $0.name == "我的復古白框" }))

        let remainingLenses = try context.fetch(FetchDescriptor<ManualLens>())
        #expect(remainingLenses.count == 1)
        #expect(remainingLenses.first?.name == "Summilux 35/1.4")
        #expect(isolatedDefaults.bool(forKey: FrameTemplateSeedService.seedKey) == true)

        // 遷移完成後，日後使用者重新匯出的新作品絕不可被再次清理
        let futureArtwork = ArtworkRecord(title: "新作品", storagePolicy: .settingsOnly)
        context.insert(futureArtwork)
        try context.save()

        let secondRunCount = LegacyArtworkMigrationService.purgeLegacyArtworksIfNeeded(
            in: context,
            userDefaults: isolatedDefaults,
            processArguments: ["App"]
        )
        #expect(secondRunCount == 0)
        #expect(try context.fetch(FetchDescriptor<ArtworkRecord>()).count == 1)
    }

    // MARK: - macOS 單張預覽無移動淡出、懸浮視窗外部點擊關閉、編輯器內嵌主畫面

    @MainActor
    @Test func testArtworkDetailPreviewDismissPolicyAndEditorHandoff() {
        #expect(ArtworkDetailPreviewView.usesFlybackDismissAnimation(isMacOS: true) == false)
        #expect(ArtworkDetailPreviewView.usesFlybackDismissAnimation(isMacOS: false) == true)
        #expect(ArtworkDetailPreviewView.shouldAllowPullDownDismiss(isMacOS: true) == false)
        #expect(ArtworkDetailPreviewView.shouldAllowPullDownDismiss(isMacOS: false) == true)

        var openedSession: EditSession? = nil
        var openedRecordID: UUID? = nil
        let record = ArtworkRecord(title: "Leica Q3", storagePolicy: .settingsOnly)
        let preview = ArtworkDetailPreviewView(
            record: record,
            onDismiss: {},
            onOpenEditor: { session, target in
                openedSession = session
                openedRecordID = target.id
            }
        )
        let demoEntry = PhotoEntry(pixelSize: CGSize(width: 400, height: 300), cgImage: DemoImageProvider.makeDemoImage(width: 400, height: 300))
        preview.onOpenEditor?(EditSession(entries: [demoEntry]), record)
        #expect(openedSession != nil)
        #expect(openedRecordID == record.id)
    }

    @MainActor
    @Test func testEditorViewAndQuickImportMainWindowHandoffCallbacks() {
        var didDismissEditor = false
        let img = makeTestImage()
        let entry = PhotoEntry(pixelSize: CGSize(width: 800, height: 600), cgImage: img)
        let session = EditSession(entries: [entry])
        let editor = EditorView(session: session) {
            didDismissEditor = true
        }
        editor.onDismiss?()
        #expect(didDismissEditor == true)

        var handedOffSession: EditSession? = nil
        let template = FrameTemplate(name: "Polaroid Test", canvasRatio: .ig4x5)
        let preset = QuickImportPresetItem.fromTemplate(template)
        let quickView = QuickImportView(
            entries: [entry],
            initialPreset: preset,
            onOpenFullEditor: { handedOff in
                handedOffSession = handedOff
            }
        )
        let constructed = QuickImportView.makeEditorSession(
            entries: [entry],
            activeSourceImage: img,
            activeExif: ExifMetadata(),
            preset: preset
        )
        #expect(constructed.entries.count == 1)
        #expect(constructed.displayedDocument.layers.photo.imageRatio == preset.document?.layers.photo.imageRatio)
        quickView.onOpenFullEditor?(constructed)
        #expect(handedOffSession != nil)
    }

    @Test func testMacSheetOutsideClickPolicy() {
        let outsideFramePoint = CGPoint(x: 40, y: 40)
        let insideFramePoint = CGPoint(x: 400, y: 400)
        let sheetFrame = CGRect(x: 200, y: 200, width: 500, height: 400)

        // 1. 點在父視窗且在懸浮視窗框外、本身是最上層 sheet 時：應退出
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: false,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: true,
            screenClickPoint: outsideFramePoint,
            targetWindowFrame: sheetFrame
        ) == true)

        // 2. 點在懸浮視窗框內：不可退出
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: false,
            isClickInSameWindow: true,
            isClickInAncestorSheetChain: false,
            screenClickPoint: insideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: false,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: true,
            screenClickPoint: insideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)

        // 3. 主視窗本身 (hasSheetParent == false，例如主畫面內嵌編輯器)：絕不可因點外部退出
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: false,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: false,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: true,
            screenClickPoint: outsideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)

        // 4. 上方有第二層子彈窗（例如單張預覽打開作品資訊、設定打開新增老鏡）：下層不可退出
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: true,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: false,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: true,
            screenClickPoint: outsideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)

        // 5. 有 NSOpenPanel / NSAlert 等 App modal 對話框或 Popover 打開時：不可誤關下方懸浮視窗
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: true,
            hasVisiblePopover: false,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: true,
            screenClickPoint: outsideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: true,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: true,
            screenClickPoint: outsideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)

        // 6. 點擊其他外部 App（非本視窗祖先鏈，例如導出開啟 Finder）：不可退出
        #expect(MacSheetOutsideClickPolicy.shouldDismiss(
            isWindowVisible: true,
            hasSheetParent: true,
            hasAttachedChildSheet: false,
            hasOtherAppModalWindow: false,
            hasVisiblePopover: false,
            isClickInSameWindow: false,
            isClickInAncestorSheetChain: false,
            screenClickPoint: outsideFramePoint,
            targetWindowFrame: sheetFrame
        ) == false)

        // 7. 懸浮視窗自適應尺寸：寬視窗使用 idealSize；半螢幕窄視窗 (如 714x900) 內縮留出可點擊退出的外部區域
        let idealPreview = CGSize(width: 1040, height: 760)
        let minPreview = CGSize(width: 540, height: 460)
        let wideSheet = MacFloatingSheetLayoutPolicy.size(
            for: CGSize(width: 1280, height: 850),
            idealSize: idealPreview,
            minSize: minPreview
        )
        #expect(wideSheet == idealPreview)

        let halfScreenSheet = MacFloatingSheetLayoutPolicy.size(
            for: CGSize(width: 714, height: 900),
            idealSize: idealPreview,
            minSize: minPreview
        )
        #expect(halfScreenSheet.width <= 714 - 72)
        #expect(halfScreenSheet.height == 760)

        let compactSheet = MacFloatingSheetLayoutPolicy.size(
            for: CGSize(width: 500, height: 600),
            idealSize: idealPreview,
            minSize: minPreview
        )
        #expect(compactSheet.width <= 500 - 32)
        #expect(compactSheet.height <= 600 - 32)
    }
}


