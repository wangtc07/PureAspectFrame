import SwiftUI
import SwiftData

private struct EditorBottomChromeHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
#if canImport(UIKit)
import UIKit
#endif

/// 把鍵盤通知裡的曲線原值放進 UIView 動畫選項。系統鍵盤用的是未公開的曲線 7，要原樣左移 16 位才跟按鍵同一段。
enum KeyboardMotion {
    static func animationOptions(curveRaw: Int) -> UInt {
        UInt(bitPattern: curveRaw) << 16
    }
}

/// 被新一輪鍵盤動畫打斷時，舊的 completion 不可再寫回上移量，否則卡片會停在半空。
enum KeyboardFollowEpoch {
    static func shouldCommit(finished: Bool, token: Int, current: Int) -> Bool {
        finished && token == current
    }
}

#if canImport(UIKit)
/// 用鍵盤通知的時間與曲線去推一根看不見的尺，編輯欄每幀跟著這根尺，不再另起一段比較慢的動畫。
final class KeyboardOverlapDriver: NSObject {
    var onOverlap: ((CGFloat) -> Void)?
    private let probe = UIView(frame: CGRect(x: -4, y: 0, width: 1, height: 0))
    private var link: CADisplayLink?
    private var target: CGFloat = 0
    private var epoch = 0

    func follow(overlap: CGFloat, duration: Double, curveRaw: Int) {
        attachProbeIfNeeded()
        link?.invalidate()
        link = nil
        epoch += 1
        let token = epoch
        let presented = probe.layer.presentation()?.frame.height ?? probe.frame.height
        probe.frame = CGRect(x: -4, y: 0, width: 1, height: presented)
        target = overlap
        guard duration > 0.001 else {
            probe.frame.size.height = overlap
            onOverlap?(overlap)
            return
        }
        let options = UIView.AnimationOptions(rawValue: KeyboardMotion.animationOptions(curveRaw: curveRaw))
            .union(.beginFromCurrentState)
            .union(.allowUserInteraction)
        UIView.animate(withDuration: duration, delay: 0, options: options, animations: {
            self.probe.frame.size.height = overlap
        }, completion: { finished in
            guard KeyboardFollowEpoch.shouldCommit(finished: finished, token: token, current: self.epoch) else {
                return
            }
            self.link?.invalidate()
            self.link = nil
            self.probe.frame.size.height = overlap
            self.onOverlap?(overlap)
        })
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func attachProbeIfNeeded() {
        guard probe.superview == nil else { return }
        probe.isUserInteractionEnabled = false
        probe.alpha = 0
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        window?.addSubview(probe)
    }

    @objc private func tick() {
        let height = probe.layer.presentation()?.frame.height ?? target
        onOverlap?(height)
    }
}
#endif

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
    /// 鍵盤收起鈕與按鍵之間的空隙。輸入列用這個距離貼在鍵盤上方。
    public static let keyboardDismissGap: CGFloat = 8
    /// 頂部按鈕上方多留的空隙，含在頂欄高度裡。
    public static let topBarExtraTopPadding: CGFloat = 4
    public static let topBarBottomPadding: CGFloat = 6

    /// 頂欄佔掉的高度。預覽從這裡下面開始，霧玻璃要再往上補滿。
    public static func topChromeHeight(safeTop: CGFloat) -> CGFloat {
        safeTop + topBarExtraTopPadding + ChromeMetrics.circle + topBarBottomPadding
    }

    /// 鍵盤從螢幕底往上佔的高度。收起時為 0。
    public static func keyboardOverlap(screenMaxY: CGFloat, keyboardMinY: CGFloat) -> CGFloat {
        max(0, screenMaxY - keyboardMinY)
    }

    /// 內容底緣貼在鍵盤上方，再留一段空隙。
    public static func keyboardContentInset(overlap: CGFloat) -> CGFloat {
        guard overlap > 0 else { return 0 }
        return overlap + keyboardDismissGap
    }

    /// 只有在進入「輸出設定」層級 (.output) 時才呈現成品預覽並計算噪點；
    /// 平常畫布與初始載入（包含再編輯）一律顯示向量畫布 Stage，以保證秒開畫布與流暢編輯。
    public static func shouldShowOutputPreview(level: EditorBottomLevel) -> Bool {
        level == .output
    }

    private var isShowingOutputPreview: Bool {
        Self.shouldShowOutputPreview(level: currentLevel)
    }

    @State public var session: EditSession
    @State private var currentLevel: EditorBottomLevel = .basic
    /// macOS：畫布舞台與成品預覽共用位置與縮放，開關成品預覽不會重置。
    @State private var stageTransform = StageTransform()
    @State private var isBottomPanelCollapsed: Bool = false

    // 彈出式面板
    @State private var showingLayerSheet: Bool = false
    @State private var showingTemplateSheet: Bool = false
    @State private var showingSNSPreview: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var showingLeaveConfirmation: Bool = false
    @State private var exportItems: [Any] = []
    @State private var isExporting: Bool = false
    @State private var isSaving: Bool = false
    @State private var keyboardOverlap: CGFloat = 0
    #if canImport(UIKit)
    @State private var keyboardFollow = KeyboardOverlapDriver()
    #endif
    @State private var bottomChromeHeight: CGFloat = 0
    @State private var outputIsCalculating = false
    @State private var newTemplateName: String = ""
    @State private var editingTemplateID: UUID?
    @State private var editingTemplateName: String = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var savedTemplates: [FrameTemplate]
    public var onDismiss: (() -> Void)?

    // MARK: - 主建構子
    public init(session: EditSession, onDismiss: (() -> Void)? = nil) {
        self._session = State(initialValue: session)
        self.onDismiss = onDismiss
    }

    // MARK: - 相容建構子 (供 HomeView, QuickImportView, ContentView 使用)
    public init(
        sourceImage: Binding<CGImage>,
        initialExif: ExifMetadata? = nil,
        assetLocalIdentifier: String? = nil
    ) {
        let entry = PhotoEntry(
            pixelSize: CGSize(width: sourceImage.wrappedValue.width, height: sourceImage.wrappedValue.height),
            exif: initialExif,
            assetLocalIdentifier: assetLocalIdentifier,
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
            #if os(iOS)
            let safeTop = max(rootGeo.safeAreaInsets.top, 54.0)
            let safeBottom = max(rootGeo.safeAreaInsets.bottom, 20.0)
            #else
            // macOS 內嵌於主視窗時不忽略頂部標題列安全區，從 contentLayoutRect（紅黃綠燈下方）起算，僅保留 12pt 頂邊間距
            let safeTop: CGFloat = 12.0
            let safeBottom = max(rootGeo.safeAreaInsets.bottom, 16.0)
            let isCompactMacWidth = rootGeo.size.width < 820
            let macInspectorWidth: CGFloat = isCompactMacWidth ? 280 : 320
            let macTopBarSpacing: CGFloat = isCompactMacWidth ? 8 : 12
            let macTopBarHPadding: CGFloat = isCompactMacWidth ? 12 : 16
            #endif
            let keyboardInset = Self.keyboardContentInset(overlap: keyboardOverlap)
            let bottomPadding = max(keyboardInset, safeBottom)
            let topExtension = Self.topChromeHeight(safeTop: safeTop)

            #if os(macOS)
            HStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Color(nsColor: .windowBackgroundColor)

                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: topExtension)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)

                        ZStack(alignment: .bottom) {
                            Group {
                                if isShowingOutputPreview {
                                    OutputPreviewView(
                                        session: session,
                                        reservedBottom: bottomChromeHeight + bottomPadding,
                                        showsCalculatingVeil: $outputIsCalculating,
                                        sharedTransform: stageTransform
                                    )
                                } else {
                                    CanvasStageView(
                                        session: session,
                                        currentLevel: currentLevel,
                                        isBottomPanelCollapsed: $isBottomPanelCollapsed,
                                        reservedBottom: bottomChromeHeight + bottomPadding,
                                        referenceLocked: false,
                                        sharedTransform: stageTransform,
                                        onConfirmCropOption: {
                                            session.confirmOption()
                                            currentLevel = .basic
                                        }
                                    )
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .zIndex(0)

                    if isShowingOutputPreview, outputIsCalculating {
                        OutputCalculatingVeil(
                            screen: rootGeo.size,
                            reservedBottom: bottomChromeHeight + bottomPadding
                        )
                        .zIndex(1)
                    }

                    VStack(spacing: 0) {
                        topNavigationBar(
                            safeTop: safeTop,
                            spacing: macTopBarSpacing,
                            horizontalPadding: macTopBarHPadding
                        )
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(2)

                        Spacer(minLength: 0)
                            .allowsHitTesting(false)

                        EditorFilmstripView(session: session)
                            .fixedSize(horizontal: false, vertical: true)
                            .background {
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: EditorBottomChromeHeightKey.self,
                                        value: proxy.size.height
                                    )
                                }
                            }
                            .padding(.bottom, bottomPadding)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .zIndex(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                MacEditorInspectorView(
                    session: session,
                    isCollapsed: $isBottomPanelCollapsed,
                    currentLevel: $currentLevel,
                    panelWidth: macInspectorWidth
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .onPreferenceChange(EditorBottomChromeHeightKey.self) { height in
                guard abs(height - bottomChromeHeight) > 0.5 else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    bottomChromeHeight = height
                }
            }
            #else
            ZStack(alignment: .top) {
                // 背景色 (深色/淺色自適應)
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // 頂欄改畫在最上面一層。這裡先空出同樣高度，照片與畫布的座標跟以前一樣。
                    Color.clear
                        .frame(height: topExtension)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    // 畫布座標固定。編輯欄疊在下方，鍵盤只推高欄位，圖片繞剩餘區域中心縮放。
                    ZStack(alignment: .bottom) {
                        Group {
                            if isShowingOutputPreview {
                                OutputPreviewView(
                                    session: session,
                                    reservedBottom: bottomChromeHeight + bottomPadding,
                                    showsCalculatingVeil: $outputIsCalculating
                                )
                            } else {
                                CanvasStageView(
                                    session: session,
                                    currentLevel: currentLevel,
                                    isBottomPanelCollapsed: $isBottomPanelCollapsed,
                                    reservedBottom: bottomChromeHeight + bottomPadding,
                                    referenceLocked: keyboardOverlap > 0 || bottomChromeHeight == 0,
                                    onConfirmCropOption: {
                                        session.confirmOption()
                                        currentLevel = .basic
                                    }
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .zIndex(0)

                if isShowingOutputPreview, outputIsCalculating {
                    OutputCalculatingVeil(
                        screen: rootGeo.size,
                        reservedBottom: bottomChromeHeight + bottomPadding
                    )
                    .zIndex(1)
                }

                // 按鈕與調整區畫在霧玻璃上面。中間空位不接點擊，手勢還是落到照片上。
                VStack(spacing: 0) {
                    topNavigationBar(safeTop: safeTop)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(2)

                    Spacer(minLength: 0)
                        .allowsHitTesting(false)

                    bottomChrome
                        .fixedSize(horizontal: false, vertical: true)
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: EditorBottomChromeHeightKey.self,
                                    value: proxy.size.height
                                )
                            }
                        }
                        .padding(.bottom, bottomPadding)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .zIndex(2)
            }
            .ignoresSafeArea()
            .onPreferenceChange(EditorBottomChromeHeightKey.self) { height in
                guard abs(height - bottomChromeHeight) > 0.5 else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    bottomChromeHeight = height
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                applyKeyboardFrameNotification(note)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
                applyKeyboardFrameNotification(note, forceOverlap: 0)
            }
            #endif
        }
        #if os(iOS)
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            #if os(iOS)
            if session.activeDraft == nil {
                session.enter(.photo)
            }
            #endif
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
            } onSelectOutput: {
                currentLevel = .output
            }
        }
        .sheet(isPresented: $showingSNSPreview) {
            let photo = currentPhotoCGImage ?? DemoImageProvider.makeDemoImage()
            let entry = session.entries.first { $0.id == session.selectedPhotoID } ?? session.entries.first
            let slices = PhotoFinish.slices(
                document: session.displayedDocument,
                photo: photo,
                crop: session.crop(for: entry?.id ?? UUID()),
                exif: entry?.exif
            )
            SNSPreviewView(
                renderedImage: slices.first ?? photo,
                slices: slices.isEmpty ? [photo] : slices,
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
                performDismiss()
            }
            Button("繼續編輯", role: .cancel) { }
        }
    }

    private func performDismiss() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    #if canImport(UIKit)
    private func applyKeyboardFrameNotification(
        _ note: Notification,
        forceOverlap: CGFloat? = nil
    ) {
        let overlap: CGFloat
        if let forceOverlap {
            overlap = forceOverlap
        } else {
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screen = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
                ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let screenMaxY = screen?.screen.bounds.maxY ?? UIScreen.main.bounds.maxY
            overlap = Self.keyboardOverlap(screenMaxY: screenMaxY, keyboardMinY: frame.minY)
        }
        let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let curveRaw = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? Int ?? 7
        keyboardFollow.onOverlap = { keyboardOverlap = $0 }
        keyboardFollow.follow(overlap: overlap, duration: duration, curveRaw: curveRaw)
    }
    #endif

    private var bottomChrome: some View {
        VStack(spacing: 0) {
            if !isBottomPanelCollapsed {
                EditorFilmstripView(session: session)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))

                EditorBottomBar(
                    session: session,
                    currentLevel: $currentLevel
                )
                .fixedSize(horizontal: false, vertical: true)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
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
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var currentPhotoCGImage: CGImage? {
        let entry = session.entries.first(where: { $0.id == session.selectedPhotoID }) ?? session.entries.first
        return entry?.cgImage
    }

    // MARK: - 頂部導覽列 (E18, E20, 嚴格避讓瀏海與狀態列)
    private func topNavigationBar(
        safeTop: CGFloat,
        spacing: CGFloat = 12,
        horizontalPadding: CGFloat = 16
    ) -> some View {
        HStack(spacing: spacing) {
            // 最左邊 X 按鈕：關閉，不儲存
            Button {
                if session.hasActiveToolDraft {
                    showingLeaveConfirmation = true
                } else {
                    session.leave()
                    performDismiss()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .accessibilityLabel("關閉，不儲存")
            .accessibilityIdentifier("editor_close_without_saving_button")

            // 還原按鈕 (草稿中停用)
            Button {
                session.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: session.canUndo ? .primary : .secondary)
            }
            .buttonStyle(.chromePressable)
            .disabled(!session.canUndo)
            .accessibilityLabel("還原")

            // 重做按鈕 (草稿中停用)
            Button {
                session.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 15, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: session.canRedo ? .primary : .secondary)
            }
            .buttonStyle(.chromePressable)
            .disabled(!session.canRedo)
            .accessibilityLabel("重做")

            Spacer()

            #if os(macOS)
            // macOS 頂部統一使用單層圓形玻璃按鈕（避免 Menu 與 Button 邊框與對齊不一致）
            Button {
                showingSNSPreview = true
            } label: {
                Image(systemName: "eye")
                    .font(.system(size: 16, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .help("SNS 貼文預覽")
            .accessibilityLabel("預覽")

            Button {
                showingTemplateSheet = true
            } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 16, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .help("模板管理")
            .accessibilityLabel("模板")

            Button {
                performExportAndShare()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .help("導出高畫質圖片")
            .accessibilityLabel("導出")
            #else
            // 圖層按鈕 (打開圖層管理)
            Button {
                showingLayerSheet = true
            } label: {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 17, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .accessibilityLabel("圖層")
            .accessibilityIdentifier("editor_layer_button")

            // 原本的漢堡菜單 (預覽～模板，放在圖層跟 V 之間)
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
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 17, weight: .semibold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更多選項")
            .accessibilityIdentifier("editor_menu_button")
            #endif

            // 最右邊 V 按鈕：確認關閉，儲存目前編輯，但不導出
            Button {
                performSaveAndDismiss()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .liquidGlassCircle(size: ChromeMetrics.circle, ink: .primary)
            }
            .buttonStyle(.chromePressable)
            .disabled(isSaving)
            .accessibilityLabel("儲存並關閉")
            .accessibilityIdentifier("editor_save_and_dismiss_button")
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, safeTop + Self.topBarExtraTopPadding)
        .padding(.bottom, Self.topBarBottomPadding)
    }

    // MARK: - 儲存並關閉
    private func performSaveAndDismiss() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            do {
                try await session.save(recordingIn: modelContext)
                session.leave()
                performDismiss()
            } catch {
                session.leave()
                performDismiss()
            }
            isSaving = false
        }
    }

    // MARK: - 匯出與分享
    private func performExportAndShare() {
        guard !isExporting else { return }
        isExporting = true
        Task {
            do {
                #if os(macOS)
                // macOS：依原檔名／同名後綴規則與完整中繼資料直接儲存至導出目錄
                let items = try await session.exportDirectoryItems(.sns, recordingIn: modelContext)
                let writtenURLs = ExportDirectoryService.shared.saveExportedItems(items)
                if !writtenURLs.isEmpty {
                    ExportDirectoryService.shared.revealInFinder(urls: writtenURLs)
                }
                #else
                let fileURLs = try await session.export(.sns, recordingIn: modelContext)
                exportItems = fileURLs
                showingShareSheet = true
                #endif
            } catch {
                // 匯出若有錯誤不崩潰
            }
            isExporting = false
        }
    }

    // MARK: - 模板管理
    private var templateManagementSheet: some View {
        #if os(iOS)
        NavigationStack {
            templateManagementListContent
                .navigationTitle("模板管理")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseToolbarButton(accessibilityLabel: "關閉") {
                            editingTemplateID = nil
                            showingTemplateSheet = false
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        #else
        VStack(spacing: 0) {
            ChromeSheetHeader(title: "模板管理") {
                editingTemplateID = nil
                showingTemplateSheet = false
            }

            Divider()

            templateManagementListContent
        }
        .presentationDetents([.medium, .large])
        .frame(minWidth: 460, minHeight: 460)
        .macDismissOnOutsideClick {
            editingTemplateID = nil
            showingTemplateSheet = false
        }
        #endif
    }

    private var templateManagementListContent: some View {
        #if os(macOS)
        let orderedTemplates = FrameTemplateOrder.sorted(savedTemplates)
        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("儲存目前設定為新模板")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 10) {
                        TextField("輸入模板名稱（選填，預設帶入時間）", text: $newTemplateName)
                            .textFieldStyle(.roundedBorder)

                        HStack {
                            Spacer()
                            CapsuleActionButton("另存為新模板", systemImage: "plus", style: .prominent) {
                                let trimmed = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
                                let finalName = trimmed.isEmpty
                                    ? "我的風格 \(Date().formatted(date: .numeric, time: .shortened))"
                                    : trimmed
                                let previewData = QuickImportRendering.generateTemplatePreviewData(
                                    document: session.displayedDocument,
                                    photo: session.currentEntry?.cgImage,
                                    exif: session.currentEntry?.exif
                                )
                                let template = FrameTemplate(
                                    name: finalName,
                                    documentJSON: try? String(data: JSONEncoder().encode(session.displayedDocument), encoding: .utf8),
                                    previewImageData: previewData,
                                    sortOrder: FrameTemplateOrder.topSortOrderForNewTemplate(existing: orderedTemplates)
                                )
                                modelContext.insert(template)
                                try? modelContext.save()
                                newTemplateName = ""
                            }
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                    )
                }

                if !orderedTemplates.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("已儲存的模板 (\(orderedTemplates.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if orderedTemplates.count > 1 {
                                Text("長按可拖動修改順序")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        MacTemplateReorderableList(
                            templates: orderedTemplates,
                            rowSpacing: 8,
                            cornerRadius: 10,
                            canReorderRow: { editingTemplateID != $0.id },
                            onCommitReorder: { source, destination in
                                _ = FrameTemplateOrder.applyMove(on: orderedTemplates, from: source, to: destination)
                                try? modelContext.save()
                            }
                        ) { template, isDragging in
                            HStack(spacing: 10) {
                                if editingTemplateID == template.id {
                                    TextField("模板名稱", text: $editingTemplateName)
                                        .textFieldStyle(.roundedBorder)
                                        .onSubmit {
                                            commitTemplateRename(template)
                                        }
                                    RowIconActionButton(systemName: "checkmark", tint: .accentColor, helpText: "儲存名稱") {
                                        commitTemplateRename(template)
                                    }
                                    RowIconActionButton(systemName: "xmark", helpText: "取消") {
                                        editingTemplateID = nil
                                    }
                                } else {
                                    if orderedTemplates.count > 1 {
                                        Image(systemName: "line.3.horizontal")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(isDragging ? Color.accentColor : Color.secondary.opacity(0.55))
                                    }

                                    TemplateListThumbnailView(
                                        template: template,
                                        maxEdge: 44,
                                        fallbackPhoto: session.currentEntry?.cgImage,
                                        fallbackExif: session.currentEntry?.exif
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(template.name)
                                            .font(.body.weight(.medium))
                                        Text(template.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    RowIconActionButton(systemName: "pencil", helpText: "修改模板名稱") {
                                        editingTemplateID = template.id
                                        editingTemplateName = template.name
                                    }

                                    CapsuleActionButton("套用", style: .prominent, height: 32) {
                                        session.edit { snapshot in
                                            snapshot.apply(template: template.document)
                                        }
                                        session.commit()
                                        showingTemplateSheet = false
                                    }

                                    RowIconActionButton(systemName: "trash", isDestructive: true, helpText: "刪除模板") {
                                        modelContext.delete(template)
                                        try? modelContext.save()
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isDragging ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.6)
                            )
                        }
                    }
                }
            }
            .padding(16)
        }
        #else
        List {
            Section("儲存目前設定為新模板") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("輸入模板名稱（選填，預設帶入時間）", text: $newTemplateName)
                        #if os(macOS)
                        .textFieldStyle(.roundedBorder)
                        #else
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                        )
                        #endif

                    HStack {
                        Spacer()
                        CapsuleActionButton("另存為新模板", systemImage: "plus", style: .prominent) {
                            let trimmed = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let finalName = trimmed.isEmpty
                                ? "我的風格 \(Date().formatted(date: .numeric, time: .shortened))"
                                : trimmed
                            let previewData = QuickImportRendering.generateTemplatePreviewData(
                                document: session.displayedDocument,
                                photo: session.currentEntry?.cgImage,
                                exif: session.currentEntry?.exif
                            )
                            let template = FrameTemplate(
                                name: finalName,
                                documentJSON: try? String(data: JSONEncoder().encode(session.displayedDocument), encoding: .utf8),
                                previewImageData: previewData
                            )
                            modelContext.insert(template)
                            try? modelContext.save()
                            newTemplateName = ""
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            if !savedTemplates.isEmpty {
                Section("已儲存的模板 (\(savedTemplates.count))") {
                    ForEach(savedTemplates) { template in
                        HStack(spacing: 10) {
                            if editingTemplateID == template.id {
                                TextField("模板名稱", text: $editingTemplateName)
                                    #if os(macOS)
                                    .textFieldStyle(.roundedBorder)
                                    #else
                                    .textFieldStyle(.plain)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(0.07))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                                    )
                                    #endif
                                    .onSubmit {
                                        commitTemplateRename(template)
                                    }
                                RowIconActionButton(systemName: "checkmark", tint: .accentColor, helpText: "儲存名稱") {
                                    commitTemplateRename(template)
                                }
                                RowIconActionButton(systemName: "xmark", helpText: "取消") {
                                    editingTemplateID = nil
                                }
                            } else {
                                TemplateListThumbnailView(
                                    template: template,
                                    maxEdge: 44,
                                    fallbackPhoto: session.currentEntry?.cgImage,
                                    fallbackExif: session.currentEntry?.exif
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(template.name)
                                        .font(.body.weight(.medium))
                                    Text(template.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                RowIconActionButton(systemName: "pencil", helpText: "修改模板名稱") {
                                    editingTemplateID = template.id
                                    editingTemplateName = template.name
                                }

                                CapsuleActionButton("套用", style: .prominent, height: 32) {
                                    session.edit { snapshot in
                                        snapshot.apply(template: template.document)
                                    }
                                    session.commit()
                                    showingTemplateSheet = false
                                }

                                RowIconActionButton(systemName: "trash", isDestructive: true, helpText: "刪除模板") {
                                    modelContext.delete(template)
                                    try? modelContext.save()
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            modelContext.delete(savedTemplates[index])
                        }
                        try? modelContext.save()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        #endif
    }

    private func commitTemplateRename(_ template: FrameTemplate) {
        let trimmed = editingTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            template.name = trimmed
            try? modelContext.save()
        }
        editingTemplateID = nil
    }
}
