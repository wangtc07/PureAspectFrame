import SwiftUI

/// 圖層面板 (E20)
/// 依 ordered 列出圖層：照片列不可刪，邊框可排序可刪，資訊與切割可刪。
/// 點選任一圖層：回到該工具的選項列（照片回到基礎控制 A），不新建圖層。
public struct EditorLayerSheet: View {
    @Bindable var session: EditSession
    var onSelectLayer: (LayerRef) -> Void
    var onSelectOutput: () -> Void
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    public init(
        session: EditSession,
        onSelectLayer: @escaping (LayerRef) -> Void,
        onSelectOutput: @escaping () -> Void = {}
    ) {
        self.session = session
        self.onSelectLayer = onSelectLayer
        self.onSelectOutput = onSelectOutput
    }

    public var body: some View {
        #if os(iOS)
        NavigationStack {
            layerListContent
                .navigationTitle("圖層")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseToolbarButton(accessibilityLabel: "關閉") {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editMode == .active ? "完成排序" : "編輯排序") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                editMode = (editMode == .active) ? .inactive : .active
                            }
                        }
                        .fontWeight(editMode == .active ? .semibold : .regular)
                    }
                }
        }
        .presentationDetents([.medium, .large])
        #else
        VStack(spacing: 0) {
            ChromeSheetHeader(title: "圖層") {
                dismiss()
            }

            Divider()

            layerListContent
        }
        .presentationDetents([.medium, .large])
        .frame(minWidth: 380, minHeight: 360)
        .macDismissOnOutsideClick()
        #endif
    }

    private var layerListContent: some View {
        List {
                if session.displayedDocument.output.isAdded {
                    HStack(spacing: 12) {
                        Image(systemName: "square.arrow.up")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 28)
                        Text("導出")
                            .font(.body)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismiss()
                        onSelectOutput()
                    }
                }
                ForEach(session.displayedDocument.layers.ordered, id: \.self) { ref in
                    HStack(spacing: 12) {
                        Image(systemName: iconName(for: ref))
                            .font(.system(size: 18))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 28)

                        Text(displayName(for: ref))
                            .font(.body)

                        Spacer()

                        #if os(macOS)
                        if ref != .photo {
                            RowIconActionButton(systemName: "trash", isDestructive: true, helpText: "移除此圖層") {
                                deleteLayer(ref)
                            }
                        }
                        #endif

                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismiss()
                        onSelectLayer(ref)
                    }
                }
                .onDelete { indexSet in
                    deleteLayers(at: indexSet)
                }
                .onMove { source, destination in
                    moveLayers(from: source, to: destination)
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            .environment(\.editMode, $editMode)
            #else
            .listStyle(.inset)
            #endif
    }

    private func deleteLayer(_ ref: LayerRef) {
        switch ref {
        case .photo:
            break
        case .border(let id):
            session.edit { snapshot in
                snapshot.document.layers.removeBorder(id)
            }
            session.commit()
        case .info(let slot):
            session.edit { snapshot in
                snapshot.document.layers.removeInfo(slot)
            }
            session.commit()
        case .split:
            session.edit { snapshot in
                snapshot.document.layers.setSplit(nil)
            }
            session.commit()
        }
    }

    private func iconName(for ref: LayerRef) -> String {
        switch ref {
        case .photo:
            return "photo"
        case .border:
            return "square.inset.filled"
        case .info:
            return "info.circle"
        case .split:
            return "rectangle.split.2x1"
        }
    }

    private func displayName(for ref: LayerRef) -> String {
        switch ref {
        case .photo:
            return "照片主體"
        case .border(let id):
            if let ring = session.displayedDocument.layers.border(id) {
                switch ring.sizing {
                case .equal(let p):
                    return "邊框 (等距 \(BorderWidthStep.label(p.value))%)"
                case .perSide:
                    return "邊框 (逐邊)"
                case .ratio(let r):
                    return "邊框 (\(r.aspect.displayName(rotated: r.rotated)))"
                }
            }
            return "邊框"
        case .info(let slot):
            switch slot {
            case .photoTop: return "資訊 (照片內上)"
            case .photoBottom: return "資訊 (照片內下)"
            case .photoLeft: return "資訊 (照片內左)"
            case .photoRight: return "資訊 (照片內右)"
            case .frameTop: return "資訊 (邊框上)"
            case .frameBottom: return "資訊 (邊框下)"
            case .frameLeft: return "資訊 (邊框左)"
            case .frameRight: return "資訊 (邊框右)"
            }
        case .split:
            let count = session.displayedDocument.layers.split?.count ?? 2
            return "切割 (\(count) 張)"
        }
    }

    private func deleteLayers(at offsets: IndexSet) {
        let refs = session.displayedDocument.layers.ordered
        for index in offsets {
            guard index < refs.count else { continue }
            let ref = refs[index]
            switch ref {
            case .photo:
                // 照片不可刪
                break
            case .border(let id):
                session.edit { snapshot in
                    snapshot.document.layers.removeBorder(id)
                }
                session.commit()
            case .info(let slot):
                session.edit { snapshot in
                    snapshot.document.layers.removeInfo(slot)
                }
                session.commit()
            case .split:
                session.edit { snapshot in
                    snapshot.document.layers.setSplit(nil)
                }
                session.commit()
            }
        }
    }

    private func moveLayers(from source: IndexSet, to destination: Int) {
        guard let sourceIndex = source.first else { return }
        let refs = session.displayedDocument.layers.ordered
        guard sourceIndex < refs.count, destination <= refs.count else { return }
        
        // 僅邊框之間支援重新排序
        if case .border(let id) = refs[sourceIndex] {
            let borders = session.displayedDocument.layers.borders
            if borders.contains(where: { $0.id == id }) {
                let borderTarget = max(0, min(borders.count - 1, destination - 1))
                session.edit { snapshot in
                    snapshot.document.layers.moveBorder(id, to: borderTarget)
                }
                session.commit()
            }
        }
    }
}
