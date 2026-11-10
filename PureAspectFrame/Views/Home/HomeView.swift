#if os(iOS)
import SwiftUI
import SwiftData
import PhotosUI
import Photos

/// 主頁視圖（遵循 ChekiLens 與 iOS 26 原生 Liquid Glass 設計語言）
public struct HomeView: View {
    /// UI 設計規範常數（對齊 iOS 系統相簿選擇介面與右側垂直堆疊圖示按鈕）
    public static let selectionCloseButtonIcon: String = "xmark"
    public static let selectionBottomExportIcon: String = "square.and.arrow.up"
    public static let selectionBottomDeleteIcon: String = "trash"
    public static let quickImportIconName: String = "bolt.fill"
    public static let customEditIconName: String = "plus"
    
    public static func selectionStatusText(count: Int) -> String {
        count > 0 ? "已選取 \(count) 張" : "選取項目"
    }

    private static let modeControlMinWidth: CGFloat = 96
    
    @Query(sort: \ArtworkRecord.createdAt, order: .reverse) private var artworks: [ArtworkRecord]
    @Environment(\.modelContext) private var modelContext
    
    // 相片選取狀態
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var quickImportBatchEntries: [PhotoEntry] = []
    @State private var loadedCGImage: CGImage? = DemoImageProvider.makeDemoImage()
    @State private var loadedExif: ExifMetadata = DemoImageProvider.demoExif
    @State private var loadedOriginalMetadata: OriginalImageMetadata? = nil
    
    // 漸進式載入與提示狀態
    @State private var isImportingPhoto: Bool = false
    @State private var importStatusText: String = ""
    
    // 導航目的地
    private enum HomeSheet: Identifiable {
        case settings
        case quickImport

        var id: Int { hashValue }
    }
    @State private var activeSheet: HomeSheet?
    @State private var customEditSession: EditSession? = nil
    @State private var isQuickImportMode: Bool = false
    
    // 放大預覽狀態
    @State private var previewingArtwork: ArtworkRecord? = nil
    @State private var loadedAssetLocalIdentifier: String? = nil
    
    // 多選與批次操作狀態
    @State private var isSelectMode: Bool = false
    @Namespace private var homeChrome
    @State private var selectionState: ArtworkSelectionState = ArtworkSelectionState()
    @State private var showingBatchDeleteAlert: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var exportItems: [Any] = []

    // 長按拖動多選狀態
    @State private var cardFrames: [UUID: CGRect] = [:]
    @State private var cardGlobalFrames: [UUID: CGRect] = [:]
    @State private var dragInitialTargetState: Bool? = nil
    @State private var dragTouchedIDs: Set<UUID> = []
    @State private var isDragSelecting: Bool = false
    
    public init(initialSelectMode: Bool = false, initialSelection: Set<UUID> = []) {
        self._isSelectMode = State(initialValue: initialSelectMode)
        self._selectionState = State(initialValue: ArtworkSelectionState(selectedIDs: initialSelection))
    }
    
    public var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            
            // 1. 主要內容：相片列表或無作品空狀態
            if artworks.isEmpty {
                emptyStateView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                artworksGridView
            }
            
            // 2. 頂部懸浮透明玻璃工具列（完全移除「作品」與「PureAspect...」標題，移除「全部/已存圖」切換）
            topFloatingHeaderBar
            
            // 3. 漸進式導入提示浮動膠囊（Liquid Glass 風格）
            if isImportingPhoto {
                VStack {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.regular)
                        Text(importStatusText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .liquidGlassCapsule(height: 44, horizontalPadding: 20, ink: .primary)
                    .padding(.top, 64)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isImportingPhoto)
                .zIndex(100)
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomActionFloatingBar
        }
        .sheet(item: $activeSheet) { item in
            switch item {
            case .settings:
                SettingsView()
            case .quickImport:
                if !quickImportBatchEntries.isEmpty {
                    QuickImportView(entries: quickImportBatchEntries)
                } else {
                    QuickImportView(
                        sourceImage: Binding(
                            get: { loadedCGImage ?? DemoImageProvider.makeDemoImage() },
                            set: { loadedCGImage = $0 }
                        ),
                        exifMetadata: loadedExif,
                        originalMetadata: loadedOriginalMetadata
                    )
                }
            }
        }
        .fullScreenCover(item: $customEditSession) { session in
            EditorView(session: session)
        }
        .overlay {
            if let record = previewingArtwork {
                ArtworkDetailPreviewView(
                    record: record,
                    cardFrames: cardGlobalFrames,
                    onDismiss: {
                        previewingArtwork = nil
                    },
                    onDelete: { targetRecord in
                        deleteSingleArtwork(targetRecord)
                    }
                )
                .zIndex(200)
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareActivityView(activityItems: exportItems)
        }
        .confirmationDialog(
            "確定要刪除選取的 \(selectionState.selectedIDs.count) 個作品嗎？",
            isPresented: $showingBatchDeleteAlert,
            titleVisibility: .visible
        ) {
            Button("刪除 \(selectionState.selectedIDs.count) 個作品", role: .destructive) {
                deleteSelectedArtworks()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("刪除後將無法復原。")
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let targetQuickImport = isQuickImportMode
            isImportingPhoto = true
            importStatusText = newItems.count > 1 ? "正在載入 \(newItems.count) 張相片..." : "正在載入相片..."

            Task {
                var entries: [PhotoEntry] = []
                for (index, item) in newItems.enumerated() {
                    if newItems.count > 1 {
                        importStatusText = "正在載入第 \(index + 1)/\(newItems.count) 張相片..."
                    }
                    if let entry = await loadPickedPhotoEntry(from: item) {
                        entries.append(entry)
                    }
                }

                if let first = entries.first {
                    loadedCGImage = first.cgImage
                    loadedExif = first.exif ?? ExifMetadata()
                    loadedOriginalMetadata = first.originalMetadata
                    loadedAssetLocalIdentifier = first.assetLocalIdentifier

                    if targetQuickImport {
                        quickImportBatchEntries = entries
                        activeSheet = .quickImport
                    } else {
                        customEditSession = EditSession(entries: entries)
                    }
                }

                isImportingPhoto = false
                selectedPhotoItems = []
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .onAppear {
            FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: modelContext)
            checkPendingShareHandoff()
            if loadedCGImage == nil {
                loadedCGImage = DemoImageProvider.makeDemoImage()
                loadedExif = DemoImageProvider.demoExif
            }
        }
    }
    
    // MARK: - 頂部懸浮工具列 (對齊 iOS 系統相簿選擇 UI 與「設定 -> 選擇」按鈕順序)
    private var topFloatingHeaderBar: some View {
        HStack(alignment: .center) {
            Spacer()
            topModeControls
        }
        .padding(.horizontal, ChromeMetrics.edgeHorizontal)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(
            Color(.systemGroupedBackground)
                .opacity(0.9)
                .ignoresSafeArea(edges: .top)
        )
    }

    private var topModeControls: some View {
        let controls = TopControls(
            isSelectMode: isSelectMode,
            hasArtworks: !artworks.isEmpty,
            isAllSelected: selectionState.isAllSelected(of: artworks.map(\.id))
        )
        return ChromeGlassGroup(morphToken: isSelectMode, animation: .smooth(duration: 0.35)) {
            HStack(spacing: ChromeMetrics.groupSpacing) {
                topControlButton(controls.leading, morphID: TopControls.leadingMorphID)
                if let trailing = controls.trailing {
                    topControlButton(trailing, morphID: TopControls.trailingMorphID)
                }
            }
        }
    }

    @ViewBuilder
    private func topControlButton(_ control: TopControl, morphID: String) -> some View {
        let chromeID = ChromeMorphID(morphID, in: homeChrome)
        let button = Button {
            perform(control)
        } label: {
            switch control.glyph {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                    .frame(width: ChromeMetrics.circle, height: ChromeMetrics.circle)
            case .text(let title):
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                    .frame(minWidth: Self.modeControlMinWidth, minHeight: ChromeMetrics.capsuleHeight)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(control.accessibilityLabel)
        .accessibilityIdentifier(control.accessibilityIdentifier)

        switch control.glyph {
        case .symbol:
            button
                .liquidGlassCircle(size: ChromeMetrics.circle, morphID: chromeID)
                .id(control.accessibilityIdentifier)
        case .text:
            button
                .liquidGlassCapsule(height: nil, horizontalPadding: nil, morphID: chromeID)
                .id(control.accessibilityIdentifier)
        }
    }

    private func perform(_ control: TopControl) {
        switch control {
        case .settings:
            activeSheet = .settings
        case .selectAll:
            selectionState.toggleSelectAll(from: artworks.map(\.id))
        case .enterSelection:
            isSelectMode = true
            selectionState.deselectAll()
        case .exitSelection:
            isSelectMode = false
            selectionState.deselectAll()
        }
    }
    
    // MARK: - 空狀態視圖 (Liquid Glass 示範體驗)
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Spacer()
            
            Image(systemName: "photo.stack")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.tertiary)
            
            Text("尚未有任何作品")
                .font(.headline)
                .foregroundStyle(.secondary)
            
            Button {
                loadDemoPhoto(quickImport: false)
            } label: {
                Text("載入示範相片")
                    .font(.subheadline.weight(.semibold))
                    .liquidGlassCapsule(height: ChromeMetrics.capsuleHeight, horizontalPadding: 18, ink: .primary)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            
            Spacer()
        }
    }
    
    // MARK: - 歷史作品網格視圖
    private var artworksGridView: some View {
        GeometryReader { proxy in
            let columnCount = max(3, Int(proxy.size.width / 180))
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columnCount),
                    spacing: 2
                ) {
                    ForEach(artworks) { record in
                        artworkCardView(for: record)
                    }
                }
                .padding(2)
                .padding(.top, 64)
                .padding(.bottom, 80)
            }
            .coordinateSpace(name: "ArtworksGridCoordinateSpace")
            .gesture(dragSelectGesture)
            .onPreferenceChange(ArtworkCardFramePreferenceKey.self) { frames in
                self.cardFrames = frames
            }
            .onPreferenceChange(ArtworkCardGlobalFramePreferenceKey.self) { frames in
                self.cardGlobalFrames = frames
            }
        }
    }

    // MARK: - 長按拖動多選手勢 (Drag-to-select)
    private var dragSelectGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.18)
            .sequenced(before: DragGesture(coordinateSpace: .named("ArtworksGridCoordinateSpace")))
            .onChanged { value in
                switch value {
                case .second(true, let drag):
                    if let drag = drag {
                        handleDragSelection(at: drag.location)
                    }
                default:
                    break
                }
            }
            .onEnded { _ in
                isDragSelecting = false
                dragInitialTargetState = nil
                dragTouchedIDs.removeAll()
            }
    }

    private func handleDragSelection(at location: CGPoint) {
        guard let hitRecord = artworks.first(where: { record in
            cardFrames[record.id]?.contains(location) == true
        }) else { return }

        if !isSelectMode {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                isSelectMode = true
            }
        }

        if dragInitialTargetState == nil {
            let currentlySelected = selectionState.isSelected(hitRecord.id)
            dragInitialTargetState = !currentlySelected
            isDragSelecting = true
        }

        guard !dragTouchedIDs.contains(hitRecord.id) else { return }
        dragTouchedIDs.insert(hitRecord.id)

        let targetSelect = dragInitialTargetState ?? true
        if targetSelect {
            if !selectionState.isSelected(hitRecord.id) {
                selectionState.select(hitRecord.id)
                #if canImport(UIKit)
                UISelectionFeedbackGenerator().selectionChanged()
                #endif
            }
        } else {
            if selectionState.isSelected(hitRecord.id) {
                selectionState.deselect(hitRecord.id)
                #if canImport(UIKit)
                UISelectionFeedbackGenerator().selectionChanged()
                #endif
            }
        }
    }
    
    // MARK: - 單一作品卡片視圖（選擇狀態完全對齊 iOS 系統相簿：右下角藍色白邊打勾、未選取不顯示空圓圈）
    @ViewBuilder
    private func artworkCardView(for record: ArtworkRecord) -> some View {
        let isSelected = selectionState.isSelected(record.id)
        
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let thumbData = record.displayPreviewData,
                   let uiImg = UIImage(data: thumbData) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelectMode && isSelected {
                    ZStack {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 24, height: 24)
                        Circle()
                            .strokeBorder(Color.white, lineWidth: 1.8)
                            .frame(width: 24, height: 24)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                    .padding(8)
                    .accessibilityIdentifier("artwork_selected_\(record.id.uuidString)")
                }
            }
        .contentShape(Rectangle())
        .background {
            GeometryReader { cardGeo in
                Color.clear
                    .preference(
                        key: ArtworkCardFramePreferenceKey.self,
                        value: [record.id: cardGeo.frame(in: .named("ArtworksGridCoordinateSpace"))]
                    )
                    .preference(
                        key: ArtworkCardGlobalFramePreferenceKey.self,
                        value: [record.id: cardGeo.frame(in: .global)]
                    )
            }
        }
        .onTapGesture {
            if isSelectMode {
                #if canImport(UIKit)
                UISelectionFeedbackGenerator().selectionChanged()
                #endif
                selectionState.toggle(record.id)
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    previewingArtwork = record
                }
            }
        }
        .task(id: record.id) {
            guard !record.isDeleted, record.modelContext != nil else { return }
            if record.thumbnailData == nil {
                await repairRecordThumbnail(record)
            }
        }
        .contextMenu {
            Button {
                exportSingleArtwork(record)
            } label: {
                Label("導出作品", systemImage: "square.and.arrow.up")
            }
            
            Divider()
            
            Button(role: .destructive) {
                deleteSingleArtwork(record)
            } label: {
                Label("刪除作品", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("artwork_card_\(record.id.uuidString)")
        .accessibilityLabel(record.title)
        .accessibilityAddTraits(.isButton)
    }
    
    // MARK: - 底部浮動液態玻璃操作列
    private var bottomActionFloatingBar: some View {
        ChromeGlassGroup {
            if isSelectMode {
                selectionBottomButtons
            } else {
                bottomButtonsContent
            }
        }
        .padding(.horizontal, ChromeMetrics.edgeHorizontal)
        .padding(.bottom, ChromeMetrics.edgeBottom)
    }
    
    // MARK: - 多選模式底部操作列（100% 參考系統相簿第三張圖：左圓形分享鈕 + 中間選取數量文字 + 右圓形垃圾桶刪除鈕）
    private var selectionBottomButtons: some View {
        let count = selectionState.selectedIDs.count
        return HStack(alignment: .center) {
            // 左下：圓形分享導出按鈕
            Button {
                exportSelectedArtworks()
            } label: {
                Image(systemName: Self.selectionBottomExportIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: count > 0 ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
            .opacity(count > 0 ? 1.0 : 0.45)
            .accessibilityLabel("導出")
            .accessibilityIdentifier("home_batch_export_button")
            
            Spacer()
            
            // 中間：選取數量狀態文字
            Text(Self.selectionStatusText(count: count))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .accessibilityIdentifier("home_selection_status_text")
            
            Spacer()
            
            // 右下：圓形垃圾桶刪除按鈕
            Button {
                showingBatchDeleteAlert = true
            } label: {
                Image(systemName: Self.selectionBottomDeleteIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: count > 0 ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
            .opacity(count > 0 ? 1.0 : 0.45)
            .accessibilityLabel("刪除")
            .accessibilityIdentifier("home_batch_delete_button")
        }
    }
    
    // MARK: - 一般模式右側垂直堆疊圖示按鈕（快速導入 + 自訂編輯，僅顯示 Icon）
    private var bottomButtonsContent: some View {
        HStack {
            Spacer()
            
            VStack(spacing: 12) {
                // 上方：快速導入圓形圖示按鈕（支援多選相片）
                PhotosPicker(selection: $selectedPhotoItems, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: Self.quickImportIconName)
                        .font(.system(size: 19, weight: .semibold))
                        .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .simultaneousGesture(TapGesture().onEnded { isQuickImportMode = true })
                .accessibilityLabel("快速導入")
                .accessibilityIdentifier("home_quick_import_button")
                
                // 下方：自訂編輯圓形圖示按鈕（支援單張或多張相片）
                PhotosPicker(selection: $selectedPhotoItems, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: Self.customEditIconName)
                        .font(.system(size: 21, weight: .bold))
                        .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .simultaneousGesture(TapGesture().onEnded { isQuickImportMode = false })
                .accessibilityLabel("自訂編輯")
                .accessibilityIdentifier("home_custom_edit_button")
            }
        }
    }
    
    // MARK: - 作品導出與刪除操作
    private func exportSingleArtwork(_ record: ArtworkRecord) {
        let urls = ArtworkExportHelper.exportShareFileURLs(for: [record])
        if !urls.isEmpty {
            exportItems = urls
            showingShareSheet = true
        } else if let img = ArtworkExportHelper.exportImage(for: record) {
            exportItems = [img]
            showingShareSheet = true
        }
    }
    
    private func deleteSingleArtwork(_ record: ArtworkRecord) {
        let libraryIsEmpty = withAnimation {
            selectionState.selectedIDs.remove(record.id)
            modelContext.delete(record)
            try? modelContext.save()
            return artworks.isEmpty
        }
        if libraryIsEmpty {
            // ChromeGlassGroup morphs this flag. withAnimation would also scale the checkmark.
            isSelectMode = false
        }
    }
    
    private func exportSelectedArtworks() {
        let selectedRecords = artworks.filter { selectionState.isSelected($0.id) }
        let urls = ArtworkExportHelper.exportShareFileURLs(for: selectedRecords)
        if !urls.isEmpty {
            exportItems = urls
            showingShareSheet = true
        } else {
            let images = ArtworkExportHelper.exportImages(for: selectedRecords)
            if !images.isEmpty {
                exportItems = images
                showingShareSheet = true
            }
        }
    }
    
    private func deleteSelectedArtworks() {
        withAnimation {
            for record in artworks where selectionState.isSelected(record.id) {
                modelContext.delete(record)
            }
            try? modelContext.save()
            selectionState.deselectAll()
        }
        // ChromeGlassGroup morphs this flag. withAnimation would also scale the checkmark.
        isSelectMode = false
    }
    
    private func loadPickedPhotoEntry(from item: PhotosPickerItem) async -> PhotoEntry? {
        var loadedData: Data? = nil
        var loadedOrientationCG: CGImage? = nil
        var sourceFilename: String? = nil

        // 1. 優先透過 PhotoKit 請求當前編輯版本 (.current) 之 UIImage，完美保留相簿內旋轉與編輯後之方向
        if let localId = item.itemIdentifier {
            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
            if let asset = fetchResult.firstObject {
                sourceFilename = PHAssetResource.assetResources(for: asset).first?.originalFilename
                let options = PHImageRequestOptions()
                options.version = .current
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .highQualityFormat
                options.isSynchronous = false

                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    var didResume = false
                    PHImageManager.default().requestImage(
                        for: asset,
                        targetSize: PHImageManagerMaximumSize,
                        contentMode: .default,
                        options: options
                    ) { uiImg, info in
                        let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                        if let uiImg, !isDegraded {
                            loadedOrientationCG = uiImg.normalizedCGImage()
                            if !didResume {
                                didResume = true
                                continuation.resume()
                            }
                        } else if !isDegraded {
                            if !didResume {
                                didResume = true
                                continuation.resume()
                            }
                        }
                    }
                }

                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    var didResume = false
                    PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                        loadedData = data
                        if !didResume {
                            didResume = true
                            continuation.resume()
                        }
                    }
                }
            }
        }

        // 2. 若未取得，透過 Transferable 請求 .image 格式
        if loadedOrientationCG == nil {
            if let picked = try? await item.loadTransferable(type: PickedPhotoAsset.self) {
                loadedData = picked.data
                if let uiImg = UIImage(data: picked.data) {
                    loadedOrientationCG = uiImg.normalizedCGImage()
                }
            }
        }

        // 3. 最後備用：直接讀取 Data
        if loadedData == nil {
            loadedData = try? await item.loadTransferable(type: Data.self)
        }
        if loadedOrientationCG == nil, let data = loadedData, let uiImg = UIImage(data: data) {
            loadedOrientationCG = uiImg.normalizedCGImage()
        }

        guard let finalCG = loadedOrientationCG else { return nil }
        let parsed = loadedData.map { ExifParserService.parseComplete(imageData: $0) }
        return PhotoEntry(
            pixelSize: CGSize(width: finalCG.width, height: finalCG.height),
            exif: parsed?.exif ?? ExifMetadata(),
            assetLocalIdentifier: item.itemIdentifier,
            cgImage: finalCG,
            originalMetadata: parsed?.originalMetadata,
            sourceFilename: sourceFilename
        )
    }

    // MARK: - 相簿分享導入處理 (Share Extension Handoff)
    private func checkPendingShareHandoff() {
        guard ShareHandoffStore.shared.hasPendingPayload else { return }
        loadPendingSharePhoto()
    }

    private func handleIncomingURL(_ url: URL) {
        guard ShareHandoffStore.isQuickImportDeepLink(url) else { return }
        loadPendingSharePhoto()
    }

    private func loadPendingSharePhoto() {
        guard let payload = ShareHandoffStore.shared.consumePendingPayload() else {
            if loadedCGImage != nil {
                quickImportBatchEntries = []
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    activeSheet = .quickImport
                }
            }
            return
        }

        #if canImport(UIKit)
        if let uiImg = UIImage(data: payload.imageData),
           let cgImg = uiImg.normalizedCGImage() {
            let parsed = ExifParserService.parseComplete(imageData: payload.imageData)
            self.loadedCGImage = cgImg
            self.loadedExif = payload.exif ?? parsed.exif
            self.loadedOriginalMetadata = parsed.originalMetadata
            self.loadedAssetLocalIdentifier = nil
            self.quickImportBatchEntries = []
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                self.activeSheet = .quickImport
            }
        }
        #endif
    }
    
    // MARK: - 歷史作品縮圖自動補齊修復 (Lazy Backfill)
    private func repairRecordThumbnail(_ record: ArtworkRecord) async {
        guard !record.isDeleted, record.modelContext != nil else { return }
        if let exportData = record.exportedImageData,
           let uiImg = UIImage(data: exportData),
           let cg = uiImg.normalizedCGImage() {
            let thumb = ArtworkImageCacheService.makeJPEG(from: cg, maxDimension: 512, compressionQuality: 0.75)
            let preview = ArtworkImageCacheService.makeJPEG(from: cg, maxDimension: 2048, compressionQuality: 0.82)
            record.thumbnailData = thumb
            record.previewImageData = preview
            record.diskSizeBytes = Int64(exportData.count + (thumb?.count ?? 0) + (preview?.count ?? 0) + (record.sourceImageData?.count ?? 0))
            try? modelContext.save()
            return
        }

        guard let localId = record.assetLocalIdentifier else { return }
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
        guard let asset = fetchResult.firstObject else { return }

        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 2048, height: 2048),
                contentMode: .aspectFit,
                options: options
            ) { uiImg, _ in
                if let uiImg, let cg = uiImg.normalizedCGImage() {
                    let doc = record.document
                    let crop = record.crops[record.id] ?? .identity
                    let slices = PhotoFinish.slices(
                        document: doc,
                        photo: cg,
                        crop: crop,
                        exif: nil
                    )
                    if let first = slices.first {
                        let thumb = ArtworkImageCacheService.makeJPEG(from: first, maxDimension: 512, compressionQuality: 0.75)
                        let preview = ArtworkImageCacheService.makeJPEG(from: first, maxDimension: 2048, compressionQuality: 0.82)
                        record.thumbnailData = thumb
                        record.previewImageData = preview
                        record.diskSizeBytes = Int64((record.exportedImageData?.count ?? 0) + (thumb?.count ?? 0) + (preview?.count ?? 0) + (record.sourceImageData?.count ?? 0))
                        try? self.modelContext.save()
                    }
                }
                continuation.resume()
            }
        }
    }
    
    private func loadDemoPhoto(quickImport: Bool = false) {
        let demoCG = DemoImageProvider.makeDemoImage()
        loadedExif = DemoImageProvider.demoExif
        loadedCGImage = demoCG
        if quickImport {
            quickImportBatchEntries = []
            activeSheet = .quickImport
        } else {
            let entry = PhotoEntry(
                pixelSize: CGSize(width: demoCG.width, height: demoCG.height),
                exif: DemoImageProvider.demoExif,
                cgImage: demoCG
            )
            customEditSession = EditSession(entries: [entry])
        }
    }
}

extension HomeView {
    enum TopControl: Equatable {
        case settings
        case selectAll(isAllSelected: Bool)
        case enterSelection
        case exitSelection

        enum Glyph: Equatable {
            case symbol(String)
            case text(String)
        }

        var glyph: Glyph {
            switch self {
            case .settings:
                return .symbol("gearshape")
            case .selectAll(let isAllSelected):
                return .text(isAllSelected ? "取消全選" : "全選")
            case .enterSelection:
                return .text("選擇")
            case .exitSelection:
                return .symbol(HomeView.selectionCloseButtonIcon)
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .settings:
                return "設定"
            case .selectAll(let isAllSelected):
                return isAllSelected ? "取消全選" : "全選"
            case .enterSelection:
                return "選擇"
            case .exitSelection:
                return "結束選擇"
            }
        }

        var accessibilityIdentifier: String {
            switch self {
            case .settings:
                return "home_settings_button"
            case .selectAll:
                return "home_select_all_button"
            case .enterSelection:
                return "home_select_button"
            case .exitSelection:
                return "home_select_done_button"
            }
        }
    }

    struct TopControls: Equatable {
        static let leadingMorphID = "home-leading"
        static let trailingMorphID = "home-trailing"

        let leading: TopControl
        let trailing: TopControl?

        init(isSelectMode: Bool, hasArtworks: Bool, isAllSelected: Bool) {
            if isSelectMode {
                leading = .selectAll(isAllSelected: isAllSelected)
                trailing = .exitSelection
            } else if hasArtworks {
                leading = .settings
                trailing = .enterSelection
            } else {
                leading = .settings
                trailing = nil
            }
        }
    }
}

private struct ArtworkCardFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct ArtworkCardGlobalFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
#endif
