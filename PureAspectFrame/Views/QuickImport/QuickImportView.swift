import SwiftUI
import SwiftData

/// 快速導入模式視圖（選取照片後直接預覽，支援單張/多張批次切換、無預設秒開、雙階段噪點非同步預覽、自由縮放拖曳、純圖示工具列與下方膠卷縮圖）
public struct QuickImportView: View {
    @Binding var sourceImage: CGImage
    var exifMetadata: ExifMetadata
    var originalMetadata: OriginalImageMetadata? = nil
    var sourceFilename: String? = nil
    
    // 多張相片批次支援
    var batchEntries: [PhotoEntry] = []
    @State private var currentBatchIndex: Int = 0
    
    @Query private var savedTemplates: [FrameTemplate]
    
    // 預設選擇：進入畫面時自動套用第一個可用模板
    @State private var selectedPresetItem: QuickImportPresetItem = .original
    private var initialPreset: QuickImportPresetItem? = nil

    // 預覽影像清單（支援單張與左右切割多張）
    @State private var previewImages: [CGImage] = []
    
    // 雙階段噪點非同步渲染狀態
    @State private var isCalculatingGrain: Bool = false
    @State private var grainTask: Task<Void, Never>? = nil
    
    // 下方膠卷小縮圖快取 (preset.id -> CGImage)
    @State private var thumbnailCache: [String: CGImage] = [:]
    
    // 主預覽自由縮放與拖曳手勢狀態（對齊編輯器 CanvasStageView：平滑無段差、微幅捏合即時反饋、自由拖曳移動）
    @State private var stageZoomScale: CGFloat = 1.0
    @State private var stageBaseScale: CGFloat = 1.0
    @State private var stageZoomOffset: CGSize = .zero
    @State private var stageBaseOffset: CGSize = .zero
    
    // 導出與進階微調面板狀態
    @State private var showingFullEditor: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var exportItems: [Any] = []
    #if os(macOS)
    @State private var isHoveringStage: Bool = false
    #endif
    
    @AppStorage(StoragePolicy.defaultStoragePolicyKey) private var defaultStoragePolicyRaw: String = StoragePolicy.settingsOnly.rawValue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    public var onOpenFullEditor: ((EditSession) -> Void)?
    
    public init(
        sourceImage: Binding<CGImage>,
        exifMetadata: ExifMetadata,
        originalMetadata: OriginalImageMetadata? = nil,
        sourceFilename: String? = nil,
        initialPreset: QuickImportPresetItem? = nil,
        onOpenFullEditor: ((EditSession) -> Void)? = nil
    ) {
        self._sourceImage = sourceImage
        self.exifMetadata = exifMetadata
        self.originalMetadata = originalMetadata
        self.sourceFilename = sourceFilename
        self.batchEntries = []
        self.initialPreset = initialPreset
        self.onOpenFullEditor = onOpenFullEditor
        if let initialPreset {
            self._selectedPresetItem = State(initialValue: initialPreset)
        }
    }
    
    public init(
        sourceImage: CGImage,
        exifMetadata: ExifMetadata,
        originalMetadata: OriginalImageMetadata? = nil,
        sourceFilename: String? = nil,
        initialPreset: QuickImportPresetItem? = nil,
        onOpenFullEditor: ((EditSession) -> Void)? = nil
    ) {
        self._sourceImage = .constant(sourceImage)
        self.exifMetadata = exifMetadata
        self.originalMetadata = originalMetadata
        self.sourceFilename = sourceFilename
        self.batchEntries = []
        self.initialPreset = initialPreset
        self.onOpenFullEditor = onOpenFullEditor
        if let initialPreset {
            self._selectedPresetItem = State(initialValue: initialPreset)
        }
    }
    
    public init(
        entries: [PhotoEntry],
        initialPreset: QuickImportPresetItem? = nil,
        onOpenFullEditor: ((EditSession) -> Void)? = nil
    ) {
        let first = entries.first
        let cg = first?.cgImage ?? DemoImageProvider.makeDemoImage()
        let exif = first?.exif ?? ExifMetadata()
        self._sourceImage = .constant(cg)
        self.exifMetadata = exif
        self.originalMetadata = first?.originalMetadata
        self.sourceFilename = first?.sourceFilename
        self.batchEntries = entries
        self.initialPreset = initialPreset
        self.onOpenFullEditor = onOpenFullEditor
        if let initialPreset {
            self._selectedPresetItem = State(initialValue: initialPreset)
        }
    }
    
    private var isBatchMode: Bool {
        Self.showsBatchTemplateThumbnailStrip(forEntryCount: batchEntries.count)
    }

    public static func showsBatchTemplateThumbnailStrip(forEntryCount count: Int) -> Bool {
        count > 1
    }

    public static func templateThumbnailMaxEdge(
        isBatchMode: Bool,
        isMacOS: Bool = {
            #if os(macOS)
            return true
            #else
            return false
            #endif
        }()
    ) -> CGFloat {
        guard isBatchMode else { return 78 }
        return isMacOS ? 58.5 : 39
    }

    public static let batchTemplateStripBackgroundColor: Color = BackgroundMode.stageDarkColor

    public static func templatePreviewSource(
        entries: [PhotoEntry],
        fallbackImage: CGImage,
        fallbackExif: ExifMetadata
    ) -> (image: CGImage, exif: ExifMetadata) {
        if let first = entries.first, let cg = first.cgImage {
            return (cg, first.exif ?? fallbackExif)
        }
        return (fallbackImage, fallbackExif)
    }

    @State private var cachedThumbnailSourceID: ObjectIdentifier? = nil
    
    private var activeSourceImage: CGImage {
        if !batchEntries.isEmpty, currentBatchIndex < batchEntries.count, let cg = batchEntries[currentBatchIndex].cgImage {
            return cg
        }
        return sourceImage
    }
    
    private var activeExif: ExifMetadata {
        if !batchEntries.isEmpty, currentBatchIndex < batchEntries.count {
            return batchEntries[currentBatchIndex].exif ?? ExifMetadata()
        }
        return exifMetadata
    }

    private var activeAssetLocalIdentifier: String? {
        if !batchEntries.isEmpty, currentBatchIndex < batchEntries.count {
            return batchEntries[currentBatchIndex].assetLocalIdentifier
        }
        return nil
    }

    private var activeOriginalMetadata: OriginalImageMetadata? {
        if !batchEntries.isEmpty, currentBatchIndex < batchEntries.count {
            return batchEntries[currentBatchIndex].originalMetadata
        }
        return originalMetadata
    }

    private var activeSourceFilename: String? {
        if !batchEntries.isEmpty, currentBatchIndex < batchEntries.count {
            return batchEntries[currentBatchIndex].sourceFilename
        }
        return sourceFilename
    }
    
    /// 當前是否處於放大狀態
    private var isStageZoomed: Bool {
        stageZoomScale > 1.02 || stageZoomScale < 0.98 || stageZoomOffset != .zero
    }
    
    /// 可用預設項目清單（依序為已儲存之內建與使用者自訂模板，不含原圖）
    private var availablePresets: [QuickImportPresetItem] {
        QuickImportPresetItem.availablePresets(savedTemplates: savedTemplates)
    }

    /// 解析快速導入/導出啟動時應套用的模板（未指定時預設選取清單第一項，無模板時退回預設 4:5 白邊）
    @MainActor
    public static func resolvedInitialPreset(
        initialPreset: QuickImportPresetItem?,
        availablePresets: [QuickImportPresetItem]
    ) -> QuickImportPresetItem {
        if let initial = initialPreset, !initial.isOriginal {
            return initial
        }
        return availablePresets.first ?? .defaultPreset()
    }
    
    public var body: some View {
        let templateSource = Self.templatePreviewSource(
            entries: batchEntries,
            fallbackImage: sourceImage,
            fallbackExif: exifMetadata
        )
        let templateTaskID = "\(ObjectIdentifier(templateSource.image))|\(availablePresets.map(\.id).joined(separator: ","))"

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                // MARK: - 1. 主預覽區（支援自由雙指縮放、雙擊放大與拖曳平移）
                mainPreviewStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(stageColor)

                // MARK: - 2. 多張批次模式：模板小圖預覽列置於深灰區域（以第一張相片生成縮圖）
                if isBatchMode {
                    batchTemplateStrip
                }
                
                // MARK: - 3. 下方膠卷滾動列（淺灰色毛玻璃區：多張顯示相片列，單張顯示模板列）
                bottomFilmstripBar
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .background(.ultraThinMaterial)
            }

            // 頂部統一圓形玻璃導覽列（與 EditorView 100% 視覺一致，消除系統預設藍色按鈕不一致問題）
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityLabel("關閉")

                Spacer()

                Text(isBatchMode ? "快速導出 (\(currentBatchIndex + 1)/\(batchEntries.count))" : "快速導出")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .liquidGlassCapsule(height: 36, horizontalPadding: 16, ink: .primary, interactive: false)

                Spacer()

                if isCalculatingGrain {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.primary)
                        .frame(width: ChromeMetrics.circle, height: ChromeMetrics.circle)
                }

                Button {
                    if let onOpenFullEditor {
                        let session = makeFullEditorSession()
                        dismiss()
                        onOpenFullEditor(session)
                    } else {
                        showingFullEditor = true
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .semibold))
                        .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .accessibilityLabel("進階微調")

                Button {
                    performQuickExport()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                }
                .buttonStyle(.chromePressable)
                .help("直接導出 (Return)")
                .accessibilityLabel("直接導出")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .macDismissOnOutsideClick()
        .modifier(QuickImportMacInteractionsModifier(
            isBatchMode: isBatchMode,
            canPrevious: currentBatchIndex > 0,
            canNext: currentBatchIndex + 1 < batchEntries.count,
            showingFullEditor: showingFullEditor,
            onPrevious: { switchToBatchPhoto(index: currentBatchIndex - 1) },
            onNext: { switchToBatchPhoto(index: currentBatchIndex + 1) },
            onExport: { performQuickExport() },
            onDismiss: { dismiss() }
        ))
            #if os(iOS)
            .fullScreenCover(isPresented: $showingFullEditor) {
                fullEditorDestination
            }
            #else
            .sheet(isPresented: $showingFullEditor) {
                fullEditorDestination
                    .frame(minWidth: 980, idealWidth: 1120, minHeight: 700, idealHeight: 780)
                    .macDismissOnOutsideClick {
                        showingFullEditor = false
                    }
            }
            #endif
            .sheet(isPresented: $showingShareSheet) {
                ShareActivityView(activityItems: exportItems)
            }
            .onAppear {
                let resolved = Self.resolvedInitialPreset(
                    initialPreset: initialPreset,
                    availablePresets: availablePresets
                )
                if selectedPresetItem.id != resolved.id || previewImages.isEmpty {
                    selectPreset(resolved)
                }
            }
            .onChange(of: availablePresets.map(\.id)) { _, _ in
                if selectedPresetItem.isOriginal || (!availablePresets.isEmpty && !availablePresets.contains(where: { $0.id == selectedPresetItem.id })) {
                    let resolved = Self.resolvedInitialPreset(
                        initialPreset: initialPreset,
                        availablePresets: availablePresets
                    )
                    selectPreset(resolved)
                }
            }
            .task(id: templateTaskID) {
                // 非同步產生模板小縮圖（多張批次固定使用第一張相片渲染，長邊 160px 極速渲染）
                let currentSourceID = ObjectIdentifier(templateSource.image)
                if cachedThumbnailSourceID != currentSourceID {
                    thumbnailCache.removeAll()
                    cachedThumbnailSourceID = currentSourceID
                }
                for preset in availablePresets {
                    if thumbnailCache[preset.id] == nil {
                        if let thumb = QuickImportRendering.thumbnail(
                            for: preset,
                            photo: templateSource.image,
                            exif: templateSource.exif,
                            maxDimension: 160
                        ) {
                            thumbnailCache[preset.id] = thumb
                        }
                    }
                }
            }
    }
    
    // MARK: - 微調編輯目的地
    public static func makeEditorSession(
        entries: [PhotoEntry],
        activeSourceImage: CGImage,
        activeExif: ExifMetadata,
        activeOriginalMetadata: OriginalImageMetadata? = nil,
        activeSourceFilename: String? = nil,
        preset: QuickImportPresetItem
    ) -> EditSession {
        let doc = preset.document ?? FrameDocument()
        if !entries.isEmpty {
            return EditSession(entries: entries, document: doc)
        } else {
            let entry = PhotoEntry(
                pixelSize: CGSize(width: activeSourceImage.width, height: activeSourceImage.height),
                exif: activeExif,
                cgImage: activeSourceImage,
                originalMetadata: activeOriginalMetadata,
                sourceFilename: activeSourceFilename
            )
            return EditSession(entries: [entry], document: doc)
        }
    }

    public func makeFullEditorSession() -> EditSession {
        Self.makeEditorSession(
            entries: batchEntries,
            activeSourceImage: activeSourceImage,
            activeExif: activeExif,
            activeOriginalMetadata: activeOriginalMetadata,
            activeSourceFilename: activeSourceFilename,
            preset: selectedPresetItem
        )
    }

    @ViewBuilder
    private var fullEditorDestination: some View {
        EditorView(session: makeFullEditorSession())
    }
    
    // MARK: - 主預覽舞台（自由縮放與拖曳手勢，對齊編輯時流暢感）
    private var mainPreviewStage: some View {
        GeometryReader { geo in
            ZStack {
                // 背景透明點擊區，支援雙擊重設/放大與全域拖曳縮放手勢
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(stageZoomGesture)
                    .onTapGesture(count: 2) {
                        resetStageZoom()
                    }
                
                if previewImages.isEmpty {
                    ProgressView()
                } else {
                    HStack(spacing: 12) {
                        ForEach(Array(previewImages.enumerated()), id: \.offset) { index, slice in
                            Image(decorative: slice, scale: 1.0)
                                .resizable()
                                .scaledToFit()
                                .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 60)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(stageZoomScale)
                    .offset(stageZoomOffset)
                    .animation(isStageZoomed ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: stageZoomScale)
                    .animation(isStageZoomed ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: stageZoomOffset)
                }

                #if os(macOS)
                if isBatchMode {
                    HStack {
                        if currentBatchIndex > 0 {
                            Button {
                                switchToBatchPhoto(index: currentBatchIndex - 1)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 18, weight: .semibold))
                                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                            }
                            .buttonStyle(.chromePressable)
                            .help("上一張相片 (←)")
                            .accessibilityLabel("上一張")
                        }

                        Spacer()

                        if currentBatchIndex + 1 < batchEntries.count {
                            Button {
                                switchToBatchPhoto(index: currentBatchIndex + 1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 18, weight: .semibold))
                                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
                            }
                            .buttonStyle(.chromePressable)
                            .help("下一張相片 (→)")
                            .accessibilityLabel("下一張")
                        }
                    }
                    .padding(.horizontal, 20)
                    .opacity(isHoveringStage ? 1.0 : 0.72)
                    .animation(.easeOut(duration: 0.16), value: isHoveringStage)
                }
                #endif
            }
            #if os(macOS)
            .onHover { isHoveringStage = $0 }
            #endif
        }
    }
    
    // MARK: - 自由平移與縮放手勢（雙指放大 + 自由拖曳）
    private var stageZoomGesture: some Gesture {
        SimultaneousGesture(
            MagnificationGesture()
                .onChanged { val in
                    let delta = val
                    let newScale = stageBaseScale * delta
                    stageZoomScale = min(max(newScale, 0.5), 5.0)
                }
                .onEnded { _ in
                    stageBaseScale = stageZoomScale
                },
            DragGesture(minimumDistance: 1)
                .onChanged { val in
                    stageZoomOffset = CGSize(
                        width: stageBaseOffset.width + val.translation.width,
                        height: stageBaseOffset.height + val.translation.height
                    )
                }
                .onEnded { _ in
                    stageBaseOffset = stageZoomOffset
                }
        )
    }
    
    private func resetStageZoom() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            if stageZoomScale != 1.0 || stageZoomOffset != .zero {
                stageZoomScale = 1.0
                stageBaseScale = 1.0
                stageZoomOffset = .zero
                stageBaseOffset = .zero
            } else {
                stageZoomScale = 2.0
                stageBaseScale = 2.0
            }
        }
    }
    
    // MARK: - 多張批次模板小圖選擇列（置於深灰區域）
    private var batchTemplateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(availablePresets) { preset in
                    presetThumbnailCard(preset)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 4)
        }
        .background(Self.batchTemplateStripBackgroundColor)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - 下方膠卷滾動列 (Filmstrip Bar)
    private var bottomFilmstripBar: some View {
        VStack(spacing: 10) {
            if isBatchMode {
                // 淺灰毛玻璃底部欄僅保留相片批次切換列（支援鍵盤左右與自動置中滾動）
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(batchEntries.enumerated()), id: \.offset) { index, entry in
                                batchPhotoCard(index: index, entry: entry)
                                    .id(index)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .onChange(of: currentBatchIndex) { _, newIndex in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(availablePresets) { preset in
                            presetThumbnailCard(preset)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
    
    // MARK: - 批次相片切換縮圖卡片
    @ViewBuilder
    private func batchPhotoCard(index: Int, entry: PhotoEntry) -> some View {
        let isSelected = currentBatchIndex == index
        
        Button {
            switchToBatchPhoto(index: index)
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        #if canImport(UIKit)
                        .fill(Color(uiColor: .secondarySystemBackground))
                        #else
                        .fill(Color(nsColor: .controlBackgroundColor))
                        #endif
                    
                    if let cg = entry.cgImage {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    
                    // 序號標記
                    Text("\(index + 1)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.65))
                        .clipShape(Capsule())
                        .padding(3)
                }
                .frame(width: 60, height: 60)
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                            lineWidth: isSelected ? 2.5 : 0.6
                        )
                }
                .shadow(
                    color: isSelected ? Color.accentColor.opacity(0.35) : Color.clear,
                    radius: 5, x: 0, y: 2
                )
                
                Text("相片 \(index + 1)")
                    .font(.caption2)
                    .fontWeight(isSelected ? .bold : .medium)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.chromePressable)
    }
    
    // MARK: - 預設縮圖卡片（包含長按 ContextMenu 查看匯出設定；無白邊內距，長邊剛好吻合外框）
    @ViewBuilder
    private func presetThumbnailCard(_ preset: QuickImportPresetItem) -> some View {
        let isSelected = selectedPresetItem.id == preset.id
        let maxEdge = Self.templateThumbnailMaxEdge(isBatchMode: isBatchMode)
        let cornerRadius = min(8.0, max(4.0, (maxEdge * 0.1).rounded()))
        let borderWidth: CGFloat = isSelected ? (maxEdge <= 44 ? 1.8 : 2.2) : 0.75
        let slotMinWidth: CGFloat = maxEdge <= 44 ? 44 : (isBatchMode ? 58 : 68)
        let labelFontSize: CGFloat = (isBatchMode && maxEdge <= 44) ? 10 : 11

        Button {
            selectPreset(preset)
        } label: {
            VStack(spacing: isBatchMode ? 4 : 6) {
                ZStack {
                    if let thumb = thumbnailCache[preset.id] {
                        let fittedSize = QuickImportRendering.fittedThumbnailSize(
                            pixelSize: CGSize(width: thumb.width, height: thumb.height),
                            maxEdge: maxEdge
                        )
                        Image(decorative: thumb, scale: 1.0)
                            .resizable()
                            .frame(width: fittedSize.width, height: fittedSize.height)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.accentColor : Color.primary.opacity(0.22),
                                        lineWidth: borderWidth
                                    )
                            }
                            .shadow(
                                color: isSelected ? Color.accentColor.opacity(0.35) : Color.clear,
                                radius: isBatchMode ? 3 : 5, x: 0, y: isBatchMode ? 1 : 2
                            )
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: maxEdge * 0.8, height: maxEdge)
                            .overlay {
                                ProgressView()
                                    .controlSize(maxEdge <= 44 ? .mini : .small)
                            }
                    }
                }
                .frame(minWidth: slotMinWidth, minHeight: maxEdge, maxHeight: maxEdge)

                Text(preset.name)
                    .font(.system(size: labelFontSize, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .frame(minWidth: slotMinWidth, maxWidth: isBatchMode ? 72 : 76)
            }
            .padding(.vertical, isBatchMode ? 2 : 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.chromePressable)
        .contextMenu {
            presetContextMenu(for: preset)
        }
    }
    
    // MARK: - 預設長按 ContextMenu（檢視尺寸、噪點等匯出參數）
    @ViewBuilder
    private func presetContextMenu(for preset: QuickImportPresetItem) -> some View {
        let summary = QuickImportPresetSettings.summary(for: preset)
        
        Section("匯出設定") {
            Label("尺寸：\(summary.outputSizeDescription)", systemImage: "arrow.down.circle")
            Label("噪點：\(summary.filmGrainDescription)", systemImage: "sparkles")
            Label("比例：\(summary.canvasRatioTitle)", systemImage: "aspectratio")
            Label("留白：\(summary.borderDescription)", systemImage: "rectangle.inset.filled")
            Label("相片：\(summary.photoRatioDescription)", systemImage: "photo")
            if summary.splitDescription != "無切割" {
                Label("切割：\(summary.splitDescription)", systemImage: "scissors")
            }
        }
        
        Button {
            selectPreset(preset)
        } label: {
            Label("套用此預設", systemImage: "checkmark.circle")
        }
    }
    
    // MARK: - 切換相片
    private func switchToBatchPhoto(index: Int) {
        guard index >= 0, index < batchEntries.count, index != currentBatchIndex else { return }
        currentBatchIndex = index
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            stageZoomScale = 1.0
            stageBaseScale = 1.0
            stageZoomOffset = .zero
            stageBaseOffset = .zero
        }
        renderCurrentPreview()
    }
    
    // MARK: - 切換預設與雙階段漸進式渲染邏輯
    private func selectPreset(_ preset: QuickImportPresetItem) {
        selectedPresetItem = preset
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            stageZoomScale = 1.0
            stageBaseScale = 1.0
            stageZoomOffset = .zero
            stageBaseOffset = .zero
        }
        renderCurrentPreview()
    }
    
    private func renderCurrentPreview() {
        grainTask?.cancel()
        let photo = activeSourceImage
        let exif = activeExif
        
        if selectedPresetItem.isOriginal {
            previewImages = [photo]
            isCalculatingGrain = false
            return
        }
        
        guard let doc = selectedPresetItem.document else {
            previewImages = [photo]
            isCalculatingGrain = false
            return
        }
        
        // 階段 1：秒開快速幾何切片（無噪點，10ms 內完成）
        previewImages = QuickImportRendering.fastSlices(
            document: doc,
            photo: photo,
            exif: exif
        )
        
        // 階段 2：若有開啟噪點，啟動背景任務計算，完成後平滑替換且絕不重設縮放位置
        let grain = doc.output.effectiveFilmGrain
        if grain.isOn && grain.strength > 0.5 {
            isCalculatingGrain = true
            grainTask = Task.detached(priority: .userInitiated) {
                let grainedSlices = QuickImportRendering.slices(
                    document: doc,
                    photo: photo,
                    exif: exif
                )
                
                if !Task.isCancelled {
                    await MainActor.run {
                        self.previewImages = grainedSlices
                        self.isCalculatingGrain = false
                    }
                }
            }
        } else {
            isCalculatingGrain = false
        }
    }
    
    // MARK: - 舞台反差底色
    public static func stageColor(for item: QuickImportPresetItem) -> Color {
        guard let doc = item.document else {
            return BackgroundMode.stageDarkColor
        }
        let color = doc.background.color
        let luminance = color.red * 0.299 + color.green * 0.587 + color.blue * 0.114
        return luminance > 0.6 ? BackgroundMode.stageDarkColor : BackgroundMode.stageLightColor
    }
    
    private var stageColor: Color {
        Self.stageColor(for: selectedPresetItem)
    }
    
    // MARK: - 建立作品記錄（依設定決定是否寫入完整輸出點陣圖）
    public static func makeExportedArtworkRecord(
        title: String,
        storagePolicy: StoragePolicy,
        assetLocalIdentifier: String?,
        thumbnailData: Data?,
        previewImageData: Data?,
        exportedImageData: Data?,
        sourceImageData: Data?,
        document: FrameDocument?,
        exif: ExifMetadata?,
        originalMetadata: OriginalImageMetadata? = nil,
        sourceFilename: String? = nil,
        batchID: UUID? = nil
    ) -> ArtworkRecord {
        let effectiveExportedData = (storagePolicy == .fullImage) ? exportedImageData : nil
        let docJSON = document.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        let exifJSON = exif.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        let originalMetaData = originalMetadata?.encodedJSONData()
        let diskBytes = Int64(
            (effectiveExportedData?.count ?? 0)
            + (sourceImageData?.count ?? 0)
            + (thumbnailData?.count ?? 0)
            + (previewImageData?.count ?? 0)
        )
        return ArtworkRecord(
            title: title,
            storagePolicy: storagePolicy,
            assetLocalIdentifier: assetLocalIdentifier,
            thumbnailData: thumbnailData,
            previewImageData: previewImageData,
            exportedImageData: effectiveExportedData,
            sourceImageData: sourceImageData,
            documentJSON: docJSON,
            batchID: batchID,
            exifJSON: exifJSON,
            originalMetadataData: originalMetaData,
            sourceFilename: sourceFilename,
            diskSizeBytes: diskBytes
        )
    }

    // MARK: - 快速導出動作 (Quick Export)
    private func performQuickExport() {
        if isBatchMode {
            performBatchExport()
            return
        }

        let photo = activeSourceImage
        let exif = activeExif
        let originalMeta = activeOriginalMetadata
        let filename = activeSourceFilename
        let slices: [CGImage]
        if selectedPresetItem.isOriginal {
            slices = [photo]
        } else if let doc = selectedPresetItem.document {
            if isCalculatingGrain || previewImages.isEmpty {
                slices = QuickImportRendering.slices(document: doc, photo: photo, exif: exif)
            } else {
                slices = previewImages
            }
        } else {
            slices = [photo]
        }
        guard let firstSlice = slices.first else { return }

        let policy = StoragePolicy(rawValue: defaultStoragePolicyRaw) ?? StoragePolicy.currentDefault()

        #if os(macOS)
        let fullData: Data? = (policy == .fullImage)
            ? ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 3840, compressionQuality: 0.9)
            : nil
        #else
        let urls = slices.compactMap { image in
            try? ExportShareService.writeShareJPEG(image: image, exif: exif, originalMetadata: originalMeta)
        }
        guard let firstURL = urls.first else { return }
        exportItems = urls
        let fullData: Data? = (policy == .fullImage)
            ? ((try? Data(contentsOf: firstURL)) ?? ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 3840, compressionQuality: 0.9))
            : nil
        #endif

        let sourceData = ArtworkImageCacheService.makeJPEG(from: photo, maxDimension: 2560, compressionQuality: 0.85)
        let thumbData = ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 512, compressionQuality: 0.8) ?? fullData
        let previewData = ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 2048, compressionQuality: 0.85) ?? fullData

        let record = Self.makeExportedArtworkRecord(
            title: exif.cameraDisplayString.isEmpty ? "快速導出" : exif.cameraDisplayString,
            storagePolicy: policy,
            assetLocalIdentifier: activeAssetLocalIdentifier,
            thumbnailData: thumbData,
            previewImageData: previewData,
            exportedImageData: fullData,
            sourceImageData: sourceData,
            document: selectedPresetItem.document,
            exif: exif,
            originalMetadata: originalMeta,
            sourceFilename: filename
        )
        modelContext.insert(record)
        try? modelContext.save()

        #if os(macOS)
        let fallbackName = exif.cameraDisplayString.isEmpty ? "PureAspectFrame" : exif.cameraDisplayString
        let written = ExportDirectoryService.shared.saveExportedImages(
            slices,
            exif: exif,
            originalMetadata: originalMeta,
            sourceFilename: filename,
            baseFilename: fallbackName
        )
        if !written.isEmpty {
            ExportDirectoryService.shared.revealInFinder(urls: written)
        }
        #else
        showingShareSheet = true
        #endif
    }

    private func performBatchExport() {
        var exportItemsToSave: [ExportDirectoryService.ExportItem] = []
        var iosShareURLs: [URL] = []
        let doc = selectedPresetItem.document
        let policy = StoragePolicy(rawValue: defaultStoragePolicyRaw) ?? StoragePolicy.currentDefault()
        let batchID = UUID()

        for entry in batchEntries {
            guard let photo = entry.cgImage else { continue }
            let exif = entry.exif
            let slices: [CGImage]
            if selectedPresetItem.isOriginal || doc == nil {
                slices = [photo]
            } else {
                slices = QuickImportRendering.slices(document: doc!, photo: photo, exif: exif)
            }

            let displayTitle = (exif?.cameraDisplayString.isEmpty ?? true) ? "批次快速導出" : (exif?.cameraDisplayString ?? "批次快速導出")
            exportItemsToSave.append(
                ExportDirectoryService.ExportItem(
                    slices: slices,
                    exif: exif,
                    originalMetadata: entry.originalMetadata,
                    sourceFilename: entry.sourceFilename,
                    fallbackBaseFilename: displayTitle
                )
            )

            #if !os(macOS)
            for slice in slices {
                if let url = try? ExportShareService.writeShareJPEG(
                    image: slice,
                    exif: exif,
                    originalMetadata: entry.originalMetadata
                ) {
                    iosShareURLs.append(url)
                }
            }
            #endif

            // 寫入 ArtworkRecord（依設定預設儲存策略決定是否保存完整輸出圖片）
            if let firstSlice = slices.first {
                let fullData: Data? = (policy == .fullImage)
                    ? ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 3840, compressionQuality: 0.9)
                    : nil
                let sourceData = ArtworkImageCacheService.makeJPEG(from: photo, maxDimension: 2560, compressionQuality: 0.85)
                let thumbData = ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 512, compressionQuality: 0.8) ?? fullData
                let previewData = ArtworkImageCacheService.makeJPEG(from: firstSlice, maxDimension: 2048, compressionQuality: 0.85) ?? fullData

                let record = Self.makeExportedArtworkRecord(
                    title: displayTitle,
                    storagePolicy: policy,
                    assetLocalIdentifier: entry.assetLocalIdentifier,
                    thumbnailData: thumbData,
                    previewImageData: previewData,
                    exportedImageData: fullData,
                    sourceImageData: sourceData,
                    document: doc,
                    exif: exif,
                    originalMetadata: entry.originalMetadata,
                    sourceFilename: entry.sourceFilename,
                    batchID: batchID
                )
                modelContext.insert(record)
            }
        }
        try? modelContext.save()

        #if os(macOS)
        let written = ExportDirectoryService.shared.saveExportedItems(exportItemsToSave)
        if !written.isEmpty {
            ExportDirectoryService.shared.revealInFinder(urls: written)
        }
        #else
        if !iosShareURLs.isEmpty {
            exportItems = iosShareURLs
            showingShareSheet = true
        }
        #endif
    }
}

private struct QuickImportMacInteractionsModifier: ViewModifier {
    let isBatchMode: Bool
    let canPrevious: Bool
    let canNext: Bool
    let showingFullEditor: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onExport: () -> Void
    let onDismiss: () -> Void

    #if os(macOS)
    @FocusState private var isFocused: Bool
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onAppear {
                isFocused = true
            }
            .onChange(of: showingFullEditor) { _, presented in
                if !presented {
                    isFocused = true
                }
            }
            .onKeyPress(.leftArrow) {
                guard !showingFullEditor, isBatchMode, canPrevious else { return .ignored }
                onPrevious()
                return .handled
            }
            .onKeyPress(.rightArrow) {
                guard !showingFullEditor, isBatchMode, canNext else { return .ignored }
                onNext()
                return .handled
            }
            .onKeyPress(.return) {
                guard !showingFullEditor else { return .ignored }
                onExport()
                return .handled
            }
            .onKeyPress(.escape) {
                guard !showingFullEditor else { return .ignored }
                onDismiss()
                return .handled
            }
        #else
        content
        #endif
    }
}
