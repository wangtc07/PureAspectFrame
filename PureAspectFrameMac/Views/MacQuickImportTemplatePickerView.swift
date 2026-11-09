import SwiftUI
import SwiftData

#if os(macOS)
/// 快速導入前置模板選擇視窗（先選模板 -> 點選後直接叫出多選檔案選擇器）
public struct MacQuickImportTemplatePickerView: View {
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var savedTemplates: [FrameTemplate]
    @Environment(\.dismiss) private var dismiss
    
    var onSelectTemplate: (QuickImportPresetItem) -> Void
    
    public init(onSelectTemplate: @escaping (QuickImportPresetItem) -> Void) {
        self.onSelectTemplate = onSelectTemplate
    }
    
    private var availablePresets: [QuickImportPresetItem] {
        QuickImportPresetItem.availablePresets(savedTemplates: savedTemplates)
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("選擇畫布模板")
                        .font(.headline)
                    Text("選擇欲套用的模板，接著選取相片（可多選）進行快速導出")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            
            Divider()
            
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 220), spacing: 14)], spacing: 14) {
                    ForEach(availablePresets) { preset in
                        Button {
                            dismiss()
                            onSelectTemplate(preset)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                        .aspectRatio(4.0 / 5.0, contentMode: .fit)
                                    
                                    VStack(spacing: 6) {
                                        Image(systemName: preset.isOriginal ? "photo" : "square.inset.filled")
                                            .font(.system(size: 28))
                                            .foregroundStyle(Color.accentColor)
                                        Text(preset.name)
                                            .font(.subheadline.weight(.semibold))
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                    }
                                    .padding(8)
                                }
                                
                                Text(preset.name)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                            }
                            .padding(8)
                            .background(Color(nsColor: .windowBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .frame(minWidth: 540, minHeight: 400)
    }
}
#endif
