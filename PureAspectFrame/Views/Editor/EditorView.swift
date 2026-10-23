import SwiftUI
import SwiftData

/// 編輯器核心視圖 (E18, E19, E20, E21, E22, E23, §16.10, §16.11)
/// 採用四層底部導覽 (A 基礎控制、B 工具、C 工具選項、D 選項調整)
/// 頂部左漢堡 (預覽、導出、模板、離開) 與還原/重做、右圖層鈕
public struct EditorView: View {
    public static let topActionInnerSpacing: CGFloat = 12.0
    public static let topActionHorizontalPadding: CGFloat = 18.0
    public static let topBarHorizontalMargin: CGFloat = 20.0
    /// 畫布只吃剩餘空間。底部面板優先保住自己的高度，資訊列變高時面板跟著變高。
    public static let canvasLayoutPriority: Double = 0
    public static let bottomPanelLayoutPriority: Double = 1

    @State public var session: EditSession
    @State private var currentLevel: EditorBottomLevel = .basic
    @State private var isBottomPanelCollapsed: Bool = false

    // 彈出式面板
    @State private var showingLayerSheet: Bool = false
    @State private var showingTemplateSheet: Bool = false
    @State private var showingSNSPreview: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var showingLeaveConfirmation: Bool = false
    @State private var exportItems: [Any] = []
    @State private var isExporting: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var savedTemplates: [FrameTemplate]

    // MARK: - 主建構子
    public init(session: EditSession) {
        self._session = State(initialValue: session)
    }

    // MARK: - 相容建構子 (供 HomeView, QuickImportView, ContentView 使用)
    public init(
        sourceImage: Binding<CGImage>,
        initialExif: ExifMetadata? = nil
    ) {
        let entry = PhotoEntry(
            pixelSize: CGSize(width: sourceImage.wrappedValue.width, height: sourceImage.wrappedValue.height),
            exif: initialExif,
            cgImage: sourceImage.wrappedValue
        )
        self.init(session: EditSession(entries: [entry]))
    }

    public enum LegacyEditorPane: Sendable {
        case ratio, border, footer, split
    }

    public init(
        sourceImage: CGImage,
        initialExif: ExifMetadata? = nil,
        initialTab: LegacyEditorPane? = nil,
        initialBorderSettings: Any? = nil,
        initialFooterSettings: Any? = nil,
        initialSplitSettings: Any? = nil,
        initialShowDistanceMarkers: Bool = false,
        initialOffset: CGSize = .zero,
        initialScale: CGFloat = 1.0,
        initialIsAdjustingImage: Bool = false,
        initialCanvasRatio: Any? = nil,
        initialIsLandscape: Bool = false,
        initialInternalRatio: Any? = nil
    ) {
        let entry = PhotoEntry(
            pixelSize: CGSize(width: sourceImage.width, height: sourceImage.height),
            exif: initialExif,
            cgImage: sourceImage
        )
        self.init(session: EditSession(entries: [entry]))
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let safeTop = max(rootGeo.safeAreaInsets.top, 54.0)
            let safeBottom = max(rootGeo.safeAreaInsets.bottom, 20.0)

            ZStack {
                // 背景色 (深色/淺色自適應)
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // 1. 頂部操作列 (E18: 左上漢堡與還原重做，右上圖層鈕，避開 Safe Area / Status Bar / 瀏海)
                    topNavigationBar(safeTop: safeTop)

                    // 2. 主畫布舞台視圖 (L10, E21: 手勢隔離，點空白收合)
                    CanvasStageView(
                        session: session,
                        currentLevel: currentLevel,
                        isBottomPanelCollapsed: $isBottomPanelCollapsed
                    )
                    .layoutPriority(Self.canvasLayoutPriority)

                    // 3. 多圖底片列 (Filmstrip: 位於底部面板上方)
                    if !isBottomPanelCollapsed {
                        EditorFilmstripView(session: session)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 6)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // 4. 底部導覽面板 (四層結構 A, B, C, D，避開 Home Indicator)
                    // 高度跟內容走，不讓畫布把資訊列擠出玻璃框。
                    if !isBottomPanelCollapsed {
                        EditorBottomBar(
                            session: session,
                            currentLevel: $currentLevel
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(Self.bottomPanelLayoutPriority)
                        .padding(.bottom, safeBottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        // 收合把手
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                isBottomPanelCollapsed = false
                            }
                        } label: {
                            Image(systemName: "chevron.compact.up")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, safeBottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if session.activeDraft == nil {
                session.enter(.photo)
            }
        }
        .sheet(isPresented: $showingLayerSheet) {
            EditorLayerSheet(session: session) { ref in
                if session.hasActiveToolDraft {
                    session.commit()
                }
                switch ref {
                case .photo:
                    session.enter(.photo)
                    currentLevel = .basic
                case .border, .info, .split:
                    session.enter(.existing(ref))
                    currentLevel = .options(.existing(ref))
                }
            }
        }
        .sheet(isPresented: $showingSNSPreview) {
            let rendered = ImageRendererService.render(
                document: session.displayedDocument,
                photo: currentPhotoCGImage ?? DemoImageProvider.makeDemoImage(),
                crop: session.crop(for: session.selectedPhotoID ?? UUID()),
                format: .sns
            ) ?? DemoImageProvider.makeDemoImage()
            let slices = ImageRendererService.renderSlices(
                document: session.displayedDocument,
                photo: currentPhotoCGImage ?? DemoImageProvider.makeDemoImage(),
                crop: session.crop(for: session.selectedPhotoID ?? UUID()),
                format: .sns
            )
            SNSPreviewView(
                renderedImage: rendered,
                slices: slices,
                initialPlatform: .instagram
            )
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareActivityView(activityItems: exportItems)
        }
        .sheet(isPresented: $showingTemplateSheet) {
            templateManagementSheet
        }
        .confirmationDialog(
            "確定要放棄未儲存的變更嗎？",
            isPresented: $showingLeaveConfirmation,
            titleVisibility: .visible
        ) {
            Button("放棄變更並離開", role: .destructive) {
                session.leave()
                dismiss()
            }
            Button("繼續編輯", role: .cancel) { }
        }
    }

    private var currentPhotoCGImage: CGImage? {
        let entry = session.entries.first(where: { $0.id == session.selectedPhotoID }) ?? session.entries.first
        return entry?.cgImage
    }

    // MARK: - 頂部導覽列 (E18, E20, 嚴格避讓瀏海與狀態列)
    private func topNavigationBar(safeTop: CGFloat) -> some View {
        HStack(spacing: 12) {
            // 左上漢堡選單 (預覽、導出、模板、離開)
            Menu {
                Button {
                    showingSNSPreview = true
                } label: {
                    Label("預覽", systemImage: "eye")
                }

                Button {
                    performExportAndShare()
                } label: {
                    Label("導出", systemImage: "square.and.arrow.up")
                }

                Button {
                    showingTemplateSheet = true
                } label: {
                    Label("模板", systemImage: "square.grid.2x2")
                }

                Divider()

                Button(role: .destructive) {
                    if session.hasActiveToolDraft {
                        showingLeaveConfirmation = true
                    } else {
                        session.leave()
                        dismiss()
                    }
                } label: {
                    Label("離開", systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 17, weight: .semibold))
            }
            .liquidGlassCircle(size: 44, ink: .primary)

            // 還原按鈕 (草稿中停用)
            Button {
                session.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold))
            }
            .liquidGlassCircle(size: 44, ink: session.canUndo ? .primary : .secondary)
            .disabled(!session.canUndo)

            // 重做按鈕 (草稿中停用)
            Button {
                session.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 15, weight: .semibold))
            }
            .liquidGlassCircle(size: 44, ink: session.canRedo ? .primary : .secondary)
            .disabled(!session.canRedo)

            Spacer()

            // 右上圖層按鈕 (打開圖層管理)
            Button {
                showingLayerSheet = true
            } label: {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 17, weight: .semibold))
            }
            .liquidGlassCircle(size: 44, ink: .primary)
        }
        .padding(.horizontal, 16)
        .padding(.top, safeTop + 4)
        .padding(.bottom, 6)
    }

    // MARK: - 匯出與分享
    private func performExportAndShare() {
        guard !isExporting else { return }
        isExporting = true
        Task {
            do {
                let fileURLs = try await session.export(.sns, recordingIn: modelContext)
                exportItems = fileURLs
                showingShareSheet = true
            } catch {
                // 匯出若有錯誤不崩潰
            }
            isExporting = false
        }
    }

    // MARK: - 模板管理
    private var templateManagementSheet: some View {
        NavigationStack {
            List {
                Section("儲存目前設定") {
                    Button("另存為新模板") {
                        let template = FrameTemplate(
                            name: "我的風格 \(Date().formatted(date: .numeric, time: .shortened))",
                            documentJSON: try? String(data: JSONEncoder().encode(session.displayedDocument), encoding: .utf8)
                        )
                        modelContext.insert(template)
                        try? modelContext.save()
                        showingTemplateSheet = false
                    }
                }

                if !savedTemplates.isEmpty {
                    Section("已儲存的模板") {
                        ForEach(savedTemplates) { template in
                            HStack {
                                Text(template.name)
                                Spacer()
                                Button("套用") {
                                    session.edit { snapshot in
                                        snapshot.apply(template: template.document)
                                    }
                                    session.commit()
                                    showingTemplateSheet = false
                                }
                                .buttonStyle(.borderedProminent)
                                .font(.footnote)
                            }
                        }
                    }
                }
            }
            .navigationTitle("模板管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("關閉") { showingTemplateSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
