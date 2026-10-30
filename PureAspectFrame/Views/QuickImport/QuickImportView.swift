import SwiftUI
import SwiftData

/// 快速導入模式視圖（選取照片後直接套用模板預覽，免顯示複雜編輯面板，一鍵快速導出）
public struct QuickImportView: View {
    @Binding var sourceImage: CGImage
    var exifMetadata: ExifMetadata
    
    @Query private var savedTemplates: [FrameTemplate]
    @State private var selectedTemplate: FrameTemplate?
    
    @State private var showingFullEditor: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var exportItems: [Any] = []
    @State private var previewImages: [CGImage] = []
    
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
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // 模板快速選擇列
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            selectedTemplate = nil
                        } label: {
                            Text("預設 4:5 白邊")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background {
                                    Capsule()
                                        .fill(selectedTemplate == nil ? Color.accentColor : Color.primary.opacity(0.06))
                                }
                                .foregroundStyle(selectedTemplate == nil ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                        
                        ForEach(savedTemplates) { template in
                            Button {
                                selectedTemplate = template
                            } label: {
                                Text(template.name)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background {
                                        Capsule()
                                            .fill(selectedTemplate?.id == template.id ? Color.accentColor : Color.primary.opacity(0.06))
                                    }
                                    .foregroundStyle(selectedTemplate?.id == template.id ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                }
                
                // 跟導出同一套成品。有切割時這裡就是切好的那幾張。
                Group {
                    if previewImages.isEmpty {
                        ProgressView("正在算輸出")
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(Array(previewImages.enumerated()), id: \.offset) { _, image in
                                    Image(decorative: image, scale: 1)
                                        .resizable()
                                        .scaledToFit()
                                        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 6)
                                }
                            }
                            .padding()
                            .frame(minHeight: 0, maxHeight: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(stageColor)
                
                ChromeGlassGroup(spacing: 12) {
                    quickImportBottomButtons(document: activeDocument)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .navigationTitle("快速導入預覽")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseToolbarButton { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showingFullEditor) {
                EditorView(sourceImage: $sourceImage, initialExif: exifMetadata)
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareActivityView(activityItems: exportItems)
            }
            .task(id: photoToken) {
                previewImages = QuickImportRendering.slices(
                    document: activeDocument,
                    photo: sourceImage,
                    exif: exifMetadata
                )
            }
        }
    }

    private var activeDocument: FrameDocument {
        QuickImportRendering.document(for: selectedTemplate)
    }

    /// 成品圖自己帶白邊。外圍用反差底，白框才看得清楚。
    private var stageColor: Color {
        let color = activeDocument.background.color
        let luminance = color.red * 0.299 + color.green * 0.587 + color.blue * 0.114
        return luminance > 0.6 ? BackgroundMode.stageDarkColor : BackgroundMode.stageLightColor
    }

    private var photoToken: String {
        "\(ObjectIdentifier(sourceImage))-\(selectedTemplate?.id.uuidString ?? "default")"
    }
    
    private func quickImportBottomButtons(document: FrameDocument) -> some View {
        HStack(spacing: ChromeMetrics.groupSpacing) {
            Button {
                showingFullEditor = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                    Text("進階微調")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .liquidGlassCapsule(height: ChromeMetrics.capsuleHeight, ink: .primary)
            }
            .buttonStyle(.plain)
            
            Button {
                performQuickExport(document: document)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: ChromeMetrics.iconPointSize, weight: .semibold))
                    Text("直接導出")
                        .font(.headline.bold())
                }
                .frame(maxWidth: .infinity)
                .liquidGlassCapsule(height: ChromeMetrics.capsuleHeight, ink: .primary)
            }
            .buttonStyle(.plain)
        }
    }
    
    private func performQuickExport(document: FrameDocument) {
        let slices = QuickImportRendering.slices(
            document: document,
            photo: sourceImage,
            exif: exifMetadata
        )
        let urls = slices.compactMap { image in
            try? ExportShareService.writeShareJPEG(image: image, exif: exifMetadata)
        }
        guard let first = urls.first, let data = try? Data(contentsOf: first) else { return }
        exportItems = urls
        let documentJSON = try? JSONEncoder().encode(document)
        let sourceData = ArtworkImageCacheService.makeJPEG(from: sourceImage, maxDimension: 2560, compressionQuality: 0.85)
        let record = ArtworkRecord(
            title: exifMetadata.cameraDisplayString.isEmpty ? "快速導出" : exifMetadata.cameraDisplayString,
            storagePolicy: .fullImage,
            thumbnailData: data,
            previewImageData: data,
            exportedImageData: data,
            sourceImageData: sourceData,
            documentJSON: documentJSON.flatMap { String(data: $0, encoding: .utf8) },
            diskSizeBytes: Int64(data.count + (sourceData?.count ?? 0))
        )
        modelContext.insert(record)
        showingShareSheet = true
    }
}
