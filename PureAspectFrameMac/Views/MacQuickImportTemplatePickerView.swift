import SwiftUI
import SwiftData

#if os(macOS)
/// 快速導入前置模板選擇視窗（List 模式：支援上下切換、真實相片縮圖預覽、雙擊或確認按鈕選取）
public struct MacQuickImportTemplatePickerView: View {
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var savedTemplates: [FrameTemplate]
    @Environment(\.dismiss) private var dismiss
    
    var onSelectTemplate: (QuickImportPresetItem) -> Void
    
    @State private var selectedIndex: Int = 0
    @State private var fallbackPreviews: [String: NSImage] = [:]
    
    public init(onSelectTemplate: @escaping (QuickImportPresetItem) -> Void) {
        self.onSelectTemplate = onSelectTemplate
    }
    
    private var availablePresets: [QuickImportPresetItem] {
        QuickImportPresetItem.availablePresets(savedTemplates: savedTemplates)
    }
    
    private var currentSelection: QuickImportPresetItem? {
        guard !availablePresets.isEmpty,
              selectedIndex >= 0,
              selectedIndex < availablePresets.count else { return nil }
        return availablePresets[selectedIndex]
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 頂部標題列與上下切換按鈕
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("選擇畫布模板")
                        .font(.headline)
                    Text("選擇欲套用的模板，接著選取相片進行快速導出與預覽")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                // 上下切換按鈕
                HStack(spacing: 4) {
                    Button {
                        moveSelection(delta: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedIndex <= 0)
                    .help("上一個模板 (↑)")
                    
                    Button {
                        moveSelection(delta: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedIndex >= availablePresets.count - 1)
                    .help("下一個模板 (↓)")
                }
                .padding(2)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                
                Divider()
                    .frame(height: 20)
                
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            
            Divider()
            
            // MARK: - List 清單本體
            ScrollViewReader { proxy in
                List(selection: Binding(
                    get: { selectedIndex },
                    set: { newIndex in
                        if let newIndex { selectedIndex = newIndex }
                    }
                )) {
                    ForEach(Array(availablePresets.enumerated()), id: \.offset) { index, preset in
                        HStack(spacing: 14) {
                            // 左側：真實相片效果小縮圖
                            templateThumbnailView(for: preset)
                                .frame(width: 60, height: 60)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                )
                            
                            // 中間：模板文字資訊
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(preset.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    
                                    if preset.isOriginal {
                                        Text("原始尺寸")
                                            .font(.system(size: 10, weight: .medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.secondary.opacity(0.15))
                                            .clipShape(Capsule())
                                    } else if preset.document != nil {
                                        let summary = QuickImportPresetSettings.summary(for: preset)
                                        Text(summary.canvasRatioTitle)
                                            .font(.system(size: 10, weight: .medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.15))
                                            .foregroundStyle(Color.accentColor)
                                            .clipShape(Capsule())
                                    }
                                }
                                
                                Text(presetDescription(for: preset))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            
                            Spacer()
                            
                            // 右側選中狀態標記
                            if selectedIndex == index {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                                    .font(.system(size: 16))
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                        .tag(index)
                        .onTapGesture {
                            selectedIndex = index
                        }
                        .simultaneousGesture(TapGesture(count: 2).onEnded {
                            confirmSelection()
                        })
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
            
            Divider()
            
            // MARK: - 底部操作列
            HStack {
                if let sel = currentSelection {
                    Text("已選取：\(sel.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                
                Button("選擇相片並預覽...") {
                    confirmSelection()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 440, idealHeight: 500)
        .onKeyPress(.upArrow) {
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(delta: 1)
            return .handled
        }
    }
    
    // MARK: - 輔助方法
    private func moveSelection(delta: Int) {
        let newIndex = selectedIndex + delta
        if newIndex >= 0 && newIndex < availablePresets.count {
            selectedIndex = newIndex
        }
    }
    
    private func confirmSelection() {
        guard let sel = currentSelection else { return }
        dismiss()
        onSelectTemplate(sel)
    }
    
    private func presetDescription(for preset: QuickImportPresetItem) -> String {
        if preset.isOriginal {
            return "不套用邊框與留白，維持原圖尺寸快速導出"
        }
        let summary = QuickImportPresetSettings.summary(for: preset)
        var parts: [String] = []
        if !summary.canvasRatioTitle.isEmpty {
            parts.append(summary.canvasRatioTitle)
        }
        if summary.borderDescription != "無邊框" {
            parts.append(summary.borderDescription)
        }
        if summary.splitDescription != "無切割" {
            parts.append(summary.splitDescription)
        }
        return parts.isEmpty ? "自訂畫布排版風格" : parts.joined(separator: " · ")
    }
    
    @ViewBuilder
    private func templateThumbnailView(for preset: QuickImportPresetItem) -> some View {
        if let previewData = preset.template?.previewImageData,
           let nsImage = NSImage(data: previewData) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFit()
        } else if let cached = fallbackPreviews[preset.id] {
            Image(nsImage: cached)
                .resizable()
                .scaledToFit()
        } else {
            // 即時以 Demo 照片生成預覽圖
            ZStack {
                Color(nsColor: .controlBackgroundColor)
                Image(systemName: preset.isOriginal ? "photo" : "square.inset.filled")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.accentColor.opacity(0.8))
            }
            .task {
                generateFallbackPreview(for: preset)
            }
        }
    }
    
    private func generateFallbackPreview(for preset: QuickImportPresetItem) {
        if fallbackPreviews[preset.id] != nil { return }
        let doc = preset.document ?? QuickImportRendering.document(for: nil)
        if let data = QuickImportRendering.generateTemplatePreviewData(document: doc),
           let img = NSImage(data: data) {
            DispatchQueue.main.async {
                self.fallbackPreviews[preset.id] = img
            }
        }
    }
}
#endif