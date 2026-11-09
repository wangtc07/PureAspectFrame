import SwiftUI
import SwiftData

/// 快速導入模式視圖（選取照片後直接預覽，支援無預設秒開、雙階段噪點非同步預覽、自由縮放拖曳、純圖示工具列與下方膠卷縮圖）
public struct QuickImportView: View {
    @Binding var sourceImage: CGImage
    var exifMetadata: ExifMetadata
    
    @Query private var savedTemplates: [FrameTemplate]
    
    // 預設選擇：初始為「原圖 (無預設)」，秒開無延遲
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
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    public init(sourceImage: Binding<CGImage>, exifMetadata: ExifMetadata, initialPreset: QuickImportPresetItem? = nil) {
        self._sourceImage = sourceImage
        self.exifMetadata = exifMetadata
        self.initialPreset = initialPreset
        if let initialPreset {
            self._selectedPresetItem = State(initialValue: initialPreset)
        }
    }
    
    public init(sourceImage: CGImage, exifMetadata: ExifMetadata, initialPreset: QuickImportPresetItem? = nil) {
        self._sourceImage = .constant(sourceImage)
        self.exifMetadata = exifMetadata
        self.initialPreset = initialPreset
        if let initialPreset {
            self._selectedPresetItem = State(initialValue: initialPreset)
        }
    }
    
    /// 當前是否處於放大狀態
    private var isStageZoomed: Bool {
        stageZoomScale > 1.02 || stageZoomScale < 0.98 || stageZoomOffset != .zero
    }
    
    /// 可用預設項目清單（首項為原圖，次項為預設 4:5，後續為使用者自訂模板）
    private var availablePresets: [QuickImportPresetItem] {
        QuickImportPresetItem.availablePresets(savedTemplates: savedTemplates)
    }
    
    public var body: some View {
        ZStack(alignment: .top) {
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

                Text("快速導出")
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
                    showingFullEditor = true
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
                .accessibilityLabel("直接導出")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
            #if os(iOS)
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
            #else
            .sheet(isPresented: $showingFullEditor) {
                Group {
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
                .frame(minWidth: 980, idealWidth: 1120, minHeight: 700, idealHeight: 780)
            }
            #endif
            .sheet(isPresented: $showingShareSheet) {
                ShareActivityView(activityItems: exportItems)
            }
            .onAppear {
                if let initial = initialPreset, initial != .original {
                    selectPreset(initial)
                } else if previewImages.isEmpty {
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
                        ForEach(Array(previewImages.enumerated()), id: \.offset) { _, image in
                            Image(decorative: image, scale: 1)
                                .resizable()
                                .scaledToFit()
                                .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 6)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: max(10, geo.size.width - 32), maxHeight: max(10, geo.size.height - 32))
                    .scaleEffect(stageZoomScale, anchor: .center)
                    .offset(stageZoomOffset)
                    .simultaneousGesture(stageZoomGesture)
                    .onTapGesture(count: 2) {
                        resetStageZoom()
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
    
    // MARK: - 整體預覽縮放與拖曳手勢（對齊編輯時 CanvasStageView 手感）
    private var stageZoomGesture: some Gesture {
        SimultaneousGesture(
            MagnificationGesture()
                .onChanged { val in
                    let newScale = stageBaseScale * val
                    stageZoomScale = max(0.4, min(5.0, newScale))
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
                        #if canImport(UIKit)
                        .fill(Color(uiColor: .secondarySystemBackground))
                        #else
                        .fill(Color(nsColor: .controlBackgroundColor))
                        #endif
                    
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
            stageZoomScale = 1.0
            stageBaseScale = 1.0
            stageZoomOffset = .zero
            stageBaseOffset = .zero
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
                        // 僅更新影像，嚴格保留使用者當前縮放與平移位置 (stageZoomScale & stageZoomOffset)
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

        #if os(macOS)
        // macOS：直接寫入預設導出目錄或彈出 Finder 選擇，徹底刪除 ShareActivityView 彈窗
        let written = ExportDirectoryService.shared.saveExportedImages(slices, exif: exifMetadata)
        if !written.isEmpty {
            ExportDirectoryService.shared.revealInFinder(urls: written)
        }
        #else
        showingShareSheet = true
        #endif
    }
}
