import SwiftUI
import SwiftData

#if os(macOS)
/// 快速導入前置模板選擇視窗（List 模式：支援上下切換、真實相片縮圖預覽、雙擊或確認按鈕選取）
public struct MacQuickImportTemplatePickerView: View {
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var savedTemplates: [FrameTemplate]
    @Environment(\.dismiss) private var dismiss
    
    var onSelectTemplate: (QuickImportPresetItem) -> Void
    
    @State private var selectedIndex: Int = 0
    @State private var hoveredIndex: Int? = nil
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
            // MARK: - 統一頂部導覽列（左上 X 關閉 + 標題 + 右側上下快速切換按鈕）
            ChromeSheetHeader(
                title: "選擇畫布模板",
                subtitle: "選擇欲套用的模板，接著選取相片（可多選）進行快速導出與預覽"
            ) {
                dismiss()
            } trailing: {
                HStack(spacing: 6) {
                    RowIconActionButton(systemName: "chevron.up", size: 30, helpText: "上一個模板 (↑)") {
                        moveSelection(delta: -1)
                    }
                    .disabled(selectedIndex <= 0)
                    .opacity(selectedIndex <= 0 ? 0.4 : 1.0)

                    RowIconActionButton(systemName: "chevron.down", size: 30, helpText: "下一個模板 (↓)") {
                        moveSelection(delta: 1)
                    }
                    .disabled(selectedIndex >= availablePresets.count - 1)
                    .opacity(selectedIndex >= availablePresets.count - 1 ? 0.4 : 1.0)
                }
            }
            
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
                        let isSelected = (selectedIndex == index)
                        let isHovered = (hoveredIndex == index)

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
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                                    .font(.system(size: 16))
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isHovered && !isSelected ? Color.primary.opacity(0.05) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .tag(index)
                        .id(index)
                        .onHover { hovering in
                            hoveredIndex = hovering ? index : (hoveredIndex == index ? nil : hoveredIndex)
                        }
                        .onTapGesture {
                            selectedIndex = index
                        }
                        .simultaneousGesture(TapGesture(count: 2).onEnded {
                            confirmSelection()
                        })
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .onChange(of: selectedIndex) { _, newValue in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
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
                
                CapsuleActionButton("選擇相片並預覽...", systemImage: "photo.on.rectangle.angled", style: .prominent, height: 34) {
                    confirmSelection()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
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
        .onKeyPress(.return) {
            confirmSelection()
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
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