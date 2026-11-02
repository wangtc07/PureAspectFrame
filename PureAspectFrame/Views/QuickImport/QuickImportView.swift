import SwiftUI
import SwiftData

/// 快速導入模式視圖（選取照片後直接預覽，支援無預設秒開、雙階段噪點非同步預覽、自由縮放拖曳、純圖示工具列與下方膠卷縮圖）
public struct QuickImportView: View {
    @Binding var sourceImage: CGImage
    var exifMetadata: ExifMetadata
    
    @Query private var savedTemplates: [FrameTemplate]
    
    // 預設選擇：初始為「原圖 (無預設)」，秒開無延遲
    @State private var selectedPresetItem: QuickImportPresetItem = .original
    
    // 預覽影像清單（支援單張與左右切割多張）
    @State private var previewImages: [CGImage] = []
    
    // 雙階段噪點非同步渲染狀態
    @State private var isCalculatingGrain: Bool = false
    @State private var grainTask: Task<Void, Never>? = nil
    
    // 下方膠卷小縮圖快取 (preset.id -> CGImage)
    @State private var thumbnailCache: [String: CGImage] = [:]
    
    // 主預覽自由縮放與拖曳平移手勢狀態
    @State private var zoomScale: CGFloat = 1.0
    @State private var activePinchScale: CGFloat = 1.0
    @State private var zoomPanOffset: CGSize = .zero
    @State private var activeZoomPanDelta: CGSize = .zero
    
    // 導出與進階微調面板狀態
    @State private var showingFullEditor: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var exportItems: [Any] = []
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    public init(sourceImage: Binding<CGImage>, exifMetadata: ExifMetadata) {
        self._sourceImage = sourceImage
        self.exifMetadata = exifMetadata
    }
    
    public init(sourceImage: CGImage, exifMetadata: ExifMetadata) {
        self._sourceImage = .constant(sourceImage)
        self.exifMetadata = exifMetadata
    }
    
    /// 當前是否處於放大狀態
    private var isImageZoomed: Bool {
        (zoomScale * activePinchScale) > 1.02
    }
    
    /// 可用預設項目清單（首項為原圖，次項為預設 4:5，後續為使用者自訂模板）
    private var availablePresets: [QuickImportPresetItem] {
        QuickImportPresetItem.availablePresets(savedTemplates: savedTemplates)
    }
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // MARK: - 1. 主預覽區（支援自由雙指縮放、雙擊放大與拖曳平移）
                mainPreviewStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(stageColor)
                
                // MARK: - 2. 下方膠卷預覽小圖列（左右滑動選擇，長按查看匯出設定）
                bottomFilmstripBar
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .background(.ultraThinMaterial)
            }
            .navigationTitle("快速導出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 左側：關閉 / 返回圖示按鈕
                ToolbarItem(placement: .cancellationAction) {
                    CloseToolbarButton { dismiss() }
                }
                
                // 右側：噪點計算中 Loading + 進階微調 Icon + 直接導出 Icon
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isCalculatingGrain {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.primary)
                            .padding(.trailing, 2)
                    }
                    
                    Button {
                        showingFullEditor = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("進階微調")
                    
                    Button {
                        performQuickExport()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("直接導出")
                }
            }
            .fullScreenCover(isPresented: $showingFullEditor) {
                if let doc = selectedPresetItem.document {
                    let entry = PhotoEntry(
                        pixelSize: CGSize(width: sourceImage.width, height: sourceImage.height),
                        exif: exifMetadata,
                        cgImage: sourceImage
                    )
                    EditorView(session: EditSession(entries: [entry], document: doc))
                } else {
                    EditorView(sourceImage: $sourceImage, initialExif: exifMetadata)
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareActivityView(activityItems: exportItems)
            }
            .onAppear {
                // 初始不套用任何預設，直接載入原圖
                if previewImages.isEmpty {
                    previewImages = [sourceImage]
                }
            }
            .task(id: "\(ObjectIdentifier(sourceImage))") {
                // 非同步產生下方膠卷小縮圖（長邊 160px 極速渲染）
                for preset in availablePresets {
                    if thumbnailCache[preset.id] == nil {
                        if let thumb = QuickImportRendering.thumbnail(for: preset, photo: sourceImage, exif: exifMetadata, maxDimension: 160) {
                            thumbnailCache[preset.id] = thumb
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - 主預覽舞台（自由縮放與拖曳手勢）
    private var mainPreviewStage: some View {
        GeometryReader { geo in
            ZStack {
                // 背景透明點擊區，雙擊還原/放大
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            if isImageZoomed {
                                zoomScale = 1.0
                                activePinchScale = 1.0
                                zoomPanOffset = .zero
                                activeZoomPanDelta = .zero
                            } else {
                                zoomScale = 2.5
                                activePinchScale = 1.0
                            }
                        }
                    }
                
                if previewImages.isEmpty {
                    ProgressView()
                } else {
                    let effectiveScale = zoomScale * activePinchScale
                    let effectiveOffset = CGSize(
                        width: zoomPanOffset.width + activeZoomPanDelta.width,
                        height: zoomPanOffset.height + activeZoomPanDelta.height
                    )
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(previewImages.enumerated()), id: \.offset) { _, image in
                                Image(decorative: image, scale: 1)
                                    .resizable()
                                    .scaledToFit()
                                    .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 6)
                            }
                        }
                        .padding(16)
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                    }
                    .scaleEffect(effectiveScale)
                    .offset(effectiveOffset)
                    .gesture(magnifyGesture())
                    .simultaneousGesture(dragGesture())
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
    
    // MARK: - 縮放與拖曳手勢
    private func magnifyGesture() -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                activePinchScale = max(0.8, min(4.5, value.magnification))
            }
            .onEnded { value in
                let rawFinal = zoomScale * value.magnification
                if rawFinal <= 1.05 {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        zoomScale = 1.0
                        activePinchScale = 1.0
                        zoomPanOffset = .zero
                        activeZoomPanDelta = .zero
                    }
                } else {
                    let finalScale = min(4.0, rawFinal)
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        zoomScale = finalScale
                        activePinchScale = 1.0
                    }
                }
            }
    }
    
    private func dragGesture() -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                if isImageZoomed {
                    activeZoomPanDelta = value.translation
                }
            }
            .onEnded { value in
                if isImageZoomed {
                    zoomPanOffset = CGSize(
                        width: zoomPanOffset.width + value.translation.width,
                        height: zoomPanOffset.height + value.translation.height
                    )
                    activeZoomPanDelta = .zero
                }
            }
    }
    
    // MARK: - 下方膠卷滾動列 (Filmstrip Bar)
    private var bottomFilmstripBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(availablePresets) { preset in
                    presetThumbnailCard(preset)
                }
            }
            .padding(.horizontal, 16)
        }
    }
    
    // MARK: - 預設縮圖卡片（包含長按 ContextMenu 查看匯出設定）
    @ViewBuilder
    private func presetThumbnailCard(_ preset: QuickImportPresetItem) -> some View {
        let isSelected = selectedPresetItem.id == preset.id
        
        Button {
            selectPreset(preset)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemBackground))
                    
                    if let thumb = thumbnailCache[preset.id] {
                        Image(decorative: thumb, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .padding(6)
                    } else {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
                .frame(width: 64, height: 78)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                            lineWidth: isSelected ? 2.5 : 0.6
                        )
                }
                .shadow(
                    color: isSelected ? Color.accentColor.opacity(0.35) : Color.clear,
                    radius: 5, x: 0, y: 2
                )
                
                Text(preset.name)
                    .font(.caption2)
                    .fontWeight(isSelected ? .bold : .medium)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .frame(width: 68)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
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
    
    // MARK: - 切換預設與雙階段漸進式渲染邏輯
    private func selectPreset(_ preset: QuickImportPresetItem) {
        guard preset.id != selectedPresetItem.id else { return }
        
        selectedPresetItem = preset
        grainTask?.cancel()
        
        // 切換預設時還原主預覽縮放位置
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            zoomScale = 1.0
            activePinchScale = 1.0
            zoomPanOffset = .zero
            activeZoomPanDelta = .zero
        }
        
        if preset.isOriginal {
            previewImages = [sourceImage]
            isCalculatingGrain = false
            return
        }
        
        guard let doc = preset.document else { return }
        
        // 階段 1：秒開快速幾何切片（無噪點，10ms 內完成）
        previewImages = QuickImportRendering.fastSlices(
            document: doc,
            photo: sourceImage,
            exif: exifMetadata
        )
        
        // 階段 2：若有開啟噪點，啟動背景任務計算，完成後平滑替換且絕不重設縮放位置
        let grain = doc.output.effectiveFilmGrain
        if grain.isOn && grain.strength > 0.5 {
            isCalculatingGrain = true
            let photo = sourceImage
            let exif = exifMetadata
            
            grainTask = Task.detached(priority: .userInitiated) {
                let grainedSlices = QuickImportRendering.slices(
                    document: doc,
                    photo: photo,
                    exif: exif
                )
                
                if !Task.isCancelled {
                    await MainActor.run {
                        // 僅更新影像，嚴格保留使用者當前縮放與平移位置 (zoomScale & zoomPanOffset)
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
    private var stageColor: Color {
        guard let doc = selectedPresetItem.document else {
            return BackgroundMode.stageLightColor
        }
        let color = doc.background.color
        let luminance = color.red * 0.299 + color.green * 0.587 + color.blue * 0.114
        return luminance > 0.6 ? BackgroundMode.stageDarkColor : BackgroundMode.stageLightColor
    }
    
    // MARK: - 快速導出動作 (Quick Export)
    private func performQuickExport() {
        let slices: [CGImage]
        if selectedPresetItem.isOriginal {
            slices = [sourceImage]
        } else if let doc = selectedPresetItem.document {
            // 若背景噪點仍在計算中或尚未產出，同步取得最終成品質感
            if isCalculatingGrain || previewImages.isEmpty {
                slices = QuickImportRendering.slices(document: doc, photo: sourceImage, exif: exifMetadata)
            } else {
                slices = previewImages
            }
        } else {
            slices = [sourceImage]
        }
        
        let urls = slices.compactMap { image in
            try? ExportShareService.writeShareJPEG(image: image, exif: exifMetadata)
        }
        guard let first = urls.first, let fullData = try? Data(contentsOf: first) else { return }
        exportItems = urls
        
        let sourceData = ArtworkImageCacheService.makeJPEG(from: sourceImage, maxDimension: 2560, compressionQuality: 0.85)
        let thumbData = ArtworkImageCacheService.makeJPEG(from: slices.first ?? sourceImage, maxDimension: 512, compressionQuality: 0.8) ?? fullData
        let previewData = ArtworkImageCacheService.makeJPEG(from: slices.first ?? sourceImage, maxDimension: 2048, compressionQuality: 0.85) ?? fullData
        
        let docJSON: String?
        if let doc = selectedPresetItem.document, let data = try? JSONEncoder().encode(doc) {
            docJSON = String(data: data, encoding: .utf8)
        } else {
            docJSON = nil
        }
        
        let exifJSON: String?
        if let data = try? JSONEncoder().encode(exifMetadata) {
            exifJSON = String(data: data, encoding: .utf8)
        } else {
            exifJSON = nil
        }
        
        let record = ArtworkRecord(
            title: exifMetadata.cameraDisplayString.isEmpty ? "快速導出" : exifMetadata.cameraDisplayString,
            storagePolicy: .fullImage,
            thumbnailData: thumbData,
            previewImageData: previewData,
            exportedImageData: fullData,
            sourceImageData: sourceData,
            documentJSON: docJSON,
            diskSizeBytes: Int64(fullData.count + (sourceData?.count ?? 0) + thumbData.count)
        )
        record.exifJSON = exifJSON
        
        modelContext.insert(record)
        showingShareSheet = true
    }
}
