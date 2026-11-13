#if os(macOS)
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

public enum MacSidebarSection: String, CaseIterable, Identifiable {
    case allArtworks = "所有作品"
    case favorites = "我的最愛"
    case savedImages = "已存圖"
    case settingsOnly = "僅設定"
    case templates = "模板庫"
    case lenses = "手動鏡頭"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .allArtworks: return "photo.stack"
        case .favorites: return "heart.fill"
        case .savedImages: return "photo"
        case .settingsOnly: return "slider.horizontal.3"
        case .templates: return "square.grid.2x2"
        case .lenses: return "camera.aperture"
        }
    }
}

private struct QuickImportPayload: Identifiable {
    let id = UUID()
    var entries: [PhotoEntry]
    var preset: QuickImportPresetItem? = nil

    init(entries: [PhotoEntry], preset: QuickImportPresetItem? = nil) {
        self.entries = entries
        self.preset = preset
    }

    init(
        image: CGImage,
        exif: ExifMetadata,
        originalMetadata: OriginalImageMetadata? = nil,
        sourceFilename: String? = nil,
        preset: QuickImportPresetItem? = nil
    ) {
        let entry = PhotoEntry(
            pixelSize: CGSize(width: image.width, height: image.height),
            exif: exif,
            cgImage: image,
            originalMetadata: originalMetadata,
            sourceFilename: sourceFilename
        )
        self.entries = [entry]
        self.preset = preset
    }
}

public struct MacHomeView: View {
    @Query(sort: \ArtworkRecord.createdAt, order: .reverse) private var artworks: [ArtworkRecord]
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var templates: [FrameTemplate]
    @Query(sort: \ManualLens.name) private var lenses: [ManualLens]
    @Environment(\.modelContext) private var modelContext

    @State private var selectedSection: MacSidebarSection = .allArtworks
    @State private var activeEditSession: EditSession?
    @State private var previewingArtwork: ArtworkRecord?
    @State private var infoArtwork: ArtworkRecord?
    @State private var quickImportPayload: QuickImportPayload?
    @State private var isQuickExportFullScreen: Bool = false
    @State private var isPreviewFullScreen: Bool = false
    @State private var showingQuickImportTemplatePicker: Bool = false
    @State private var showingSettings: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var exportItems: [Any] = []

    // 多選與批次操作狀態
    @State private var isSelectMode: Bool = false
    @State private var selectionState = ArtworkSelectionState()

    // 手動老鏡新增表單狀態
    @State private var showingAddLens: Bool = false
    @State private var newLensName: String = ""
    @State private var newLensBrand: String = ""
    @State private var newLensFocal: String = "50"
    @State private var newLensAperture: String = "1.4"

    // 畫布模板新增與改名狀態
    @State private var newTemplateName: String = ""
    @State private var editingTemplateID: UUID?
    @State private var editingTemplateName: String = ""

    @State private var isTargetedForDrop: Bool = false
    @State private var hoveredArtworkID: UUID? = nil
    @State private var hoveredTemplateID: UUID? = nil
    @State private var hoveredLensID: UUID? = nil
    @State private var windowContentSize: CGSize = .zero

    public static let showsArtworkCardTextLabels: Bool = false

    public static func floatingSheetSize(
        for windowSize: CGSize,
        idealSize: CGSize,
        minSize: CGSize,
        margin: CGFloat = 72
    ) -> CGSize {
        MacFloatingSheetLayoutPolicy.size(
            for: windowSize,
            idealSize: idealSize,
            minSize: minSize,
            margin: margin
        )
    }

    public init() {}

    private var filteredArtworks: [ArtworkRecord] {
        switch selectedSection {
        case .allArtworks:
            return artworks
        case .favorites:
            return artworks.filter { $0.isFavorite }
        case .savedImages:
            return artworks.filter { $0.storagePolicy == .fullImage }
        case .settingsOnly:
            return artworks.filter { $0.storagePolicy == .settingsOnly }
        case .templates, .lenses:
            return artworks
        }
    }

    private var totalStorageBytes: Int64 {
        artworks.reduce(0) { total, record in
            let exportedSize = Int64(record.exportedImageData?.count ?? 0)
            let sourceSize = Int64(record.sourceImageData?.count ?? 0)
            let thumbSize = Int64(record.thumbnailData?.count ?? 0)
            let previewSize = Int64(record.previewImageData?.count ?? 0)
            return total + exportedSize + sourceSize + thumbSize + previewSize
        }
    }

    public var body: some View {
        let quickSheetSize = Self.floatingSheetSize(
            for: windowContentSize,
            idealSize: CGSize(width: 980, height: 720),
            minSize: CGSize(width: 540, height: 460)
        )
        let previewSheetSize = Self.floatingSheetSize(
            for: windowContentSize,
            idealSize: CGSize(width: 1040, height: 760),
            minSize: CGSize(width: 540, height: 460)
        )

        Group {
            if let session = activeEditSession {
                EditorView(session: session) {
                    activeEditSession = nil
                    ArtworkPreviewImageCache.clear()
                }
                .id(session.id)
            } else {
                homeSplitView
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
            windowContentSize = newSize
        }
        .onAppear {
            FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: modelContext)
        }
        .sheet(item: Binding(
            get: { isQuickExportFullScreen ? nil : quickImportPayload },
            set: { quickImportPayload = $0 }
        )) { payload in
            QuickImportView(
                entries: payload.entries,
                initialPreset: payload.preset,
                isFullScreen: $isQuickExportFullScreen,
                onOpenFullEditor: { session in
                    quickImportPayload = nil
                    activeEditSession = session
                },
                onDismiss: {
                    quickImportPayload = nil
                    isQuickExportFullScreen = false
                }
            )
            .frame(width: quickSheetSize.width, height: quickSheetSize.height)
        }
        .onChange(of: isQuickExportFullScreen) { _, isFS in
            if isFS, let payload = quickImportPayload {
                MacFullScreenPresenter.shared.present(
                    modelContainer: modelContext.container,
                    onDismiss: {
                        isQuickExportFullScreen = false
                    }
                ) {
                    QuickImportView(
                        entries: payload.entries,
                        initialPreset: payload.preset,
                        isFullScreen: Binding(
                            get: { isQuickExportFullScreen },
                            set: { newValue in
                                isQuickExportFullScreen = newValue
                                if !newValue {
                                    MacFullScreenPresenter.shared.dismiss()
                                }
                            }
                        ),
                        onOpenFullEditor: { session in
                            MacFullScreenPresenter.shared.dismiss()
                            isQuickExportFullScreen = false
                            quickImportPayload = nil
                            activeEditSession = session
                        },
                        onDismiss: {
                            MacFullScreenPresenter.shared.dismiss()
                            isQuickExportFullScreen = false
                            quickImportPayload = nil
                        }
                    )
                }
            } else if !isFS {
                MacFullScreenPresenter.shared.dismiss()
            }
        }
        .onChange(of: quickImportPayload == nil) { _, isNil in
            if isNil {
                isQuickExportFullScreen = false
                MacFullScreenPresenter.shared.dismiss()
            }
        }
        .sheet(isPresented: $showingQuickImportTemplatePicker) {
            MacQuickImportTemplatePickerView { selectedPreset in
                openFilePickerForQuickImport(with: selectedPreset)
            }
        }
        .sheet(item: Binding(
            get: { isPreviewFullScreen ? nil : previewingArtwork },
            set: { previewingArtwork = $0 }
        )) { record in
            ArtworkDetailPreviewView(
                record: record,
                isFullScreen: $isPreviewFullScreen,
                onDismiss: {
                    isPreviewFullScreen = false
                    previewingArtwork = nil
                },
                onOpenEditor: { session, _ in
                    isPreviewFullScreen = false
                    previewingArtwork = nil
                    activeEditSession = session
                },
                onDelete: { target in
                    deleteSingleArtwork(target)
                    isPreviewFullScreen = false
                    previewingArtwork = nil
                }
            )
            .frame(width: previewSheetSize.width, height: previewSheetSize.height)
        }
        .onChange(of: isPreviewFullScreen) { _, isFS in
            if isFS, let record = previewingArtwork {
                MacFullScreenPresenter.shared.present(
                    modelContainer: modelContext.container,
                    onDismiss: {
                        isPreviewFullScreen = false
                    }
                ) {
                    ArtworkDetailPreviewView(
                        record: record,
                        isFullScreen: Binding(
                            get: { isPreviewFullScreen },
                            set: { newValue in
                                isPreviewFullScreen = newValue
                                if !newValue {
                                    MacFullScreenPresenter.shared.dismiss()
                                }
                            }
                        ),
                        onDismiss: {
                            MacFullScreenPresenter.shared.dismiss()
                            isPreviewFullScreen = false
                            previewingArtwork = nil
                        },
                        onOpenEditor: { session, _ in
                            MacFullScreenPresenter.shared.dismiss()
                            isPreviewFullScreen = false
                            previewingArtwork = nil
                            activeEditSession = session
                        },
                        onDelete: { target in
                            MacFullScreenPresenter.shared.dismiss()
                            deleteSingleArtwork(target)
                            isPreviewFullScreen = false
                            previewingArtwork = nil
                        }
                    )
                }
            } else if !isFS {
                MacFullScreenPresenter.shared.dismiss()
            }
        }
        .onChange(of: previewingArtwork == nil) { _, isNil in
            if isNil {
                isPreviewFullScreen = false
                MacFullScreenPresenter.shared.dismiss()
            }
        }
        .sheet(item: $infoArtwork) { record in
            ArtworkInfoSheet(record: record)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareActivityView(activityItems: exportItems)
                .macDismissOnOutsideClick {
                    showingShareSheet = false
                }
        }
    }

    private var homeSplitView: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            detailContent
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showingQuickImportTemplatePicker = true
                } label: {
                    Label("快速導入", systemImage: "bolt.fill")
                }
                .help("先選擇畫布模板，再多選相片快速導入並導出")

                Button {
                    openFilePicker(quickImport: false)
                } label: {
                    Label("導入照片", systemImage: "plus")
                }
                .help("導入照片並進入畫布工作台")

                if !filteredArtworks.isEmpty && (selectedSection != .templates && selectedSection != .lenses) {
                    Button {
                        isSelectMode.toggle()
                        if !isSelectMode {
                            selectionState.deselectAll()
                        }
                    } label: {
                        Label(isSelectMode ? "完成選擇" : "批次選擇", systemImage: isSelectMode ? "checkmark.circle.fill" : "checkmark.circle")
                    }
                }

                Button {
                    showingSettings = true
                } label: {
                    Label("設定", systemImage: "gearshape")
                }
            }
        }
    }

    // MARK: - Sidebar
    private var sidebarContent: some View {
        List(selection: $selectedSection) {
            Section("作品庫") {
                ForEach([MacSidebarSection.allArtworks, .favorites, .savedImages, .settingsOnly]) { section in
                    NavigationLink(value: section) {
                        Label(section.rawValue, systemImage: section.icon)
                            .badge(badgeCount(for: section))
                    }
                }
            }

            Section("設定與庫") {
                ForEach([MacSidebarSection.templates, .lenses]) { section in
                    NavigationLink(value: section) {
                        Label(section.rawValue, systemImage: section.icon)
                            .badge(badgeCount(for: section))
                    }
                }
            }

            Section("空間佔用") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本機快取空間")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: totalStorageBytes, countStyle: .file))
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.sidebar)
    }

    private func badgeCount(for section: MacSidebarSection) -> Int {
        switch section {
        case .allArtworks: return artworks.count
        case .favorites: return artworks.filter { $0.isFavorite }.count
        case .savedImages: return artworks.filter { $0.storagePolicy == .fullImage }.count
        case .settingsOnly: return artworks.filter { $0.storagePolicy == .settingsOnly }.count
        case .templates: return templates.count
        case .lenses: return lenses.count
        }
    }

    // MARK: - Detail Content
    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .allArtworks, .favorites, .savedImages, .settingsOnly:
            artworksGridView
        case .templates:
            templatesListView
        case .lenses:
            lensesListView
        }
    }

    private var artworksGridView: some View {
        VStack(spacing: 0) {
            if isSelectMode {
                selectionActionBar
                Divider()
            }

            Group {
                if filteredArtworks.isEmpty {
                    emptyStateDropView
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 12)], spacing: 12) {
                            ForEach(filteredArtworks) { record in
                                artworkCard(record)
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .onDrop(of: [.image, .fileURL], isTargeted: $isTargetedForDrop) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if isTargetedForDrop {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .background(Color.accentColor.opacity(0.1))
                    .ignoresSafeArea()
            }
        }
    }

    private var selectionActionBar: some View {
        let allIDs = filteredArtworks.map(\.id)
        let isAllSelected = selectionState.isAllSelected(of: allIDs)
        return HStack(spacing: 12) {
            CapsuleActionButton(isAllSelected ? "取消全選" : "全選", style: .secondary, height: 32) {
                selectionState.toggleSelectAll(from: allIDs)
            }

            Text("已選取 \(selectionState.selectedIDs.count) 項")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            CapsuleActionButton(
                "批次導出",
                systemImage: "square.and.arrow.up",
                style: .prominent,
                height: 32,
                isDisabled: selectionState.selectedIDs.isEmpty
            ) {
                exportSelectedArtworks()
            }

            CapsuleActionButton(
                "批次刪除",
                systemImage: "trash",
                style: .destructive,
                height: 32,
                isDisabled: selectionState.selectedIDs.isEmpty
            ) {
                deleteSelectedArtworks()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private func artworkCard(_ record: ArtworkRecord) -> some View {
        let isSelected = selectionState.isSelected(record.id)
        let isHovered = (hoveredArtworkID == record.id)
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let thumb = record.displayPreviewData, let nsImg = NSImage(data: thumb) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFit()
                        .overlay(
                            Rectangle()
                                .strokeBorder(
                                    (isSelected && isSelectMode)
                                        ? Color.accentColor
                                        : (isHovered ? Color.primary.opacity(0.28) : Color.primary.opacity(0.10)),
                                    lineWidth: (isSelected && isSelectMode) ? 2.5 : (isHovered ? 1.0 : 0.5)
                                )
                        )
                        .shadow(
                            color: .black.opacity(isHovered ? 0.16 : 0.08),
                            radius: isHovered ? 8 : 3,
                            x: 0,
                            y: isHovered ? 3 : 1
                        )
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                        .overlay {
                            Image(systemName: "photo")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .overlay(alignment: .topTrailing) {
                if record.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.pink)
                        .padding(6)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(6)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelectMode {
                    if isSelected {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 24, height: 24)
                            Circle()
                                .strokeBorder(Color.white, lineWidth: 1.8)
                                .frame(width: 24, height: 24)
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.white)
                        }
                        .padding(8)
                    } else {
                        Circle()
                            .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.6)
                            .background(Circle().fill(Color.black.opacity(0.25)))
                            .frame(width: 24, height: 24)
                            .padding(8)
                    }
                }
            }
            .scaleEffect(isHovered ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .contentShape(Rectangle())
            .accessibilityLabel(record.title.isEmpty ? "作品" : record.title)
            .onHover { hovering in
                hoveredArtworkID = hovering ? record.id : (hoveredArtworkID == record.id ? nil : hoveredArtworkID)
            }
            .onTapGesture {
                if isSelectMode {
                    selectionState.toggle(record.id)
                } else {
                    previewingArtwork = record
                }
            }
            .contextMenu {
                Button {
                    openEditor(for: record)
                } label: {
                    Label("編輯作品", systemImage: "slider.horizontal.3")
                }

                Button {
                    previewingArtwork = record
                    isPreviewFullScreen = true
                } label: {
                    Label("全螢幕預覽", systemImage: "eye")
                }

                Button {
                    infoArtwork = record
                } label: {
                    Label("作品資訊", systemImage: "info.circle")
                }

                Button {
                    exportSingleArtwork(record)
                } label: {
                    Label("導出圖片", systemImage: "square.and.arrow.up")
                }

                Button {
                    record.isFavorite.toggle()
                    try? modelContext.save()
                } label: {
                    Label(record.isFavorite ? "取消最愛" : "加入最愛", systemImage: record.isFavorite ? "heart.slash" : "heart")
                }

                Divider()

                Button(role: .destructive) {
                    deleteSingleArtwork(record)
                } label: {
                    Label("刪除作品", systemImage: "trash")
                }
            }
    }

    private func openEditor(for record: ArtworkRecord) {
        activeEditSession = ArtworkEditSessionBuilder.makeSession(for: record)
    }

    private func exportSingleArtwork(_ record: ArtworkRecord) {
        let items = ArtworkExportHelper.exportDirectoryItems(for: [record])
        if !items.isEmpty {
            let written = ExportDirectoryService.shared.saveExportedItems(items)
            if !written.isEmpty {
                ExportDirectoryService.shared.revealInFinder(urls: written)
            }
        }
    }

    private func deleteSingleArtwork(_ record: ArtworkRecord) {
        selectionState.deselect(record.id)
        modelContext.delete(record)
        try? modelContext.save()
    }

    private func exportSelectedArtworks() {
        let selectedRecords = filteredArtworks.filter { selectionState.isSelected($0.id) }
        let items = ArtworkExportHelper.exportDirectoryItems(for: selectedRecords)
        if !items.isEmpty {
            let written = ExportDirectoryService.shared.saveExportedItems(items)
            if !written.isEmpty {
                ExportDirectoryService.shared.revealInFinder(urls: written)
            }
        }
    }

    private func deleteSelectedArtworks() {
        for record in filteredArtworks where selectionState.isSelected(record.id) {
            modelContext.delete(record)
        }
        try? modelContext.save()
        selectionState.deselectAll()
        isSelectMode = false
    }

    private var emptyStateDropView: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)

            Text("尚無作品紀錄")
                .font(.title2)
                .fontWeight(.medium)

            Text("拖曳相片至此視窗，或點選右上角「+」開始製作 PureAspectFrame 畫布")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 12) {
                CapsuleActionButton("快速導入預覽", systemImage: "bolt.fill", style: .secondary, height: 36) {
                    showingQuickImportTemplatePicker = true
                }

                CapsuleActionButton("選擇相片編輯", systemImage: "plus", style: .prominent, height: 36) {
                    openFilePicker(quickImport: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Templates Management (Task 8.7)
    private var orderedTemplates: [FrameTemplate] {
        FrameTemplateOrder.sorted(templates)
    }

    private var templatesListView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("已儲存的畫布模板 (\(orderedTemplates.count))")
                    .font(.headline)
                if orderedTemplates.count > 1 {
                    Text("長按可拖動調整順序")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("輸入新模板名稱（選填）", text: $newTemplateName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .onSubmit {
                        createDefaultMacTemplate()
                    }
                CapsuleActionButton("新增預設模板", systemImage: "plus", style: .prominent, height: 32) {
                    createDefaultMacTemplate()
                }
            }
            .padding(16)

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                MacTemplateReorderableList(
                    templates: orderedTemplates,
                    rowSpacing: 8,
                    cornerRadius: 8,
                    canReorderRow: { editingTemplateID != $0.id },
                    onCommitReorder: { source, destination in
                        _ = FrameTemplateOrder.applyMove(on: orderedTemplates, from: source, to: destination)
                        try? modelContext.save()
                    }
                ) { template, isDragging in
                    let isHovered = (hoveredTemplateID == template.id)
                    HStack(spacing: 12) {
                        if editingTemplateID == template.id {
                            TextField("模板名稱", text: $editingTemplateName)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 280)
                                .onSubmit {
                                    commitMacTemplateRename(template)
                                }
                            RowIconActionButton(systemName: "checkmark", tint: .accentColor, helpText: "儲存名稱") {
                                commitMacTemplateRename(template)
                            }
                            RowIconActionButton(systemName: "xmark", helpText: "取消") {
                                editingTemplateID = nil
                            }
                            Spacer()
                        } else {
                            if orderedTemplates.count > 1 {
                                Image(systemName: "line.3.horizontal")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(isDragging ? Color.accentColor : Color.secondary.opacity(isHovered ? 0.9 : 0.45))
                                    .frame(width: 16)
                            }

                            TemplateListThumbnailView(
                                template: template,
                                maxEdge: 44,
                                artworks: artworks
                            )

                            VStack(alignment: .leading, spacing: 4) {
                                Text(template.name)
                                    .font(.headline)
                                Text("建立時間：\(template.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            RowIconActionButton(systemName: "pencil", helpText: "修改模板名稱") {
                                editingTemplateID = template.id
                                editingTemplateName = template.name
                            }

                            RowIconActionButton(systemName: "trash", isDestructive: true, helpText: "刪除模板") {
                                modelContext.delete(template)
                                try? modelContext.save()
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                isDragging
                                    ? Color.accentColor.opacity(0.12)
                                    : (isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03))
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.6)
                    )
                    .onHover { hovering in
                        hoveredTemplateID = hovering ? template.id : (hoveredTemplateID == template.id ? nil : hoveredTemplateID)
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if orderedTemplates.isEmpty {
                    Text("尚無儲存的模板（可在編輯器右側面板或頂部選單將當前排版另存為新模板）")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func createDefaultMacTemplate() {
        let trimmed = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "新畫布模板 \(orderedTemplates.count + 1)" : trimmed
        let defaultDoc = FrameDocument()
        let json = (try? JSONEncoder().encode(defaultDoc)).flatMap { String(data: $0, encoding: .utf8) }
        let imported = QuickImportRendering.firstImportedPhoto(from: artworks)
        let previewData = QuickImportRendering.generateTemplatePreviewData(
            document: defaultDoc,
            photo: imported?.image,
            exif: imported?.exif
        )
        let tpl = FrameTemplate(
            name: finalName,
            documentJSON: json,
            previewImageData: previewData,
            sortOrder: FrameTemplateOrder.topSortOrderForNewTemplate(existing: orderedTemplates)
        )
        modelContext.insert(tpl)
        try? modelContext.save()
        newTemplateName = ""
    }

    private func commitMacTemplateRename(_ template: FrameTemplate) {
        let trimmed = editingTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            template.name = trimmed
            try? modelContext.save()
        }
        editingTemplateID = nil
    }

    // MARK: - Manual Lenses Management (Task 8.7)
    private var lensesListView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("手動老鏡設備庫 (\(lenses.count))")
                    .font(.headline)
                Spacer()
                CapsuleActionButton("新增手動鏡頭", systemImage: "plus", style: .prominent, height: 32) {
                    showingAddLens = true
                }
            }
            .padding(16)

            Divider()

            List {
                ForEach(lenses) { lens in
                    let isHovered = (hoveredLensID == lens.id)
                    HStack(spacing: 12) {
                        RowIconActionButton(
                            systemName: lens.isFavorite ? "star.fill" : "star",
                            tint: lens.isFavorite ? .yellow : nil,
                            helpText: lens.isFavorite ? "取消最愛" : "設為最愛"
                        ) {
                            lens.isFavorite.toggle()
                            try? modelContext.save()
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(lens.name)
                                .font(.headline)
                            Text("\(lens.brand.isEmpty ? "手動老鏡" : lens.brand) · \(Int(lens.focalLength))mm f/\(String(format: "%.1f", lens.maxAperture))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        RowIconActionButton(systemName: "trash", isDestructive: true, helpText: "刪除鏡頭") {
                            modelContext.delete(lens)
                            try? modelContext.save()
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isHovered ? Color.primary.opacity(0.04) : Color.clear)
                    )
                    .onHover { hovering in
                        hoveredLensID = hovering ? lens.id : (hoveredLensID == lens.id ? nil : hoveredLensID)
                    }
                }
            }
            .overlay {
                if lenses.isEmpty {
                    Text("尚無手動鏡頭，點選右上角「新增手動鏡頭」建立常用老鏡參數")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $showingAddLens) {
            VStack(spacing: 0) {
                ChromeSheetHeader(title: "新增手動老鏡") {
                    showingAddLens = false
                } trailing: {
                    CapsuleActionButton(
                        "新增",
                        style: .prominent,
                        height: 32,
                        isDisabled: newLensName.trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        let f = Double(newLensFocal) ?? 50
                        let a = Double(newLensAperture) ?? 1.4
                        let lens = ManualLens(name: newLensName, focalLength: f, maxAperture: a, brand: newLensBrand)
                        modelContext.insert(lens)
                        try? modelContext.save()
                        newLensName = ""
                        newLensBrand = ""
                        showingAddLens = false
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    TextField("鏡頭名稱 (如 Summicron 35mm)", text: $newLensName)
                        .textFieldStyle(.roundedBorder)
                    TextField("品牌 / 卡口 (如 Leica M)", text: $newLensBrand)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField("焦距 (mm)", text: $newLensFocal)
                            .textFieldStyle(.roundedBorder)
                        TextField("最大光圈 (如 2.0)", text: $newLensAperture)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(20)
            }
            .frame(width: 380)
            .macDismissOnOutsideClick {
                showingAddLens = false
            }
        }
    }

    // MARK: - Actions
    private func openFilePickerForQuickImport(with preset: QuickImportPresetItem) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        panel.prompt = "選擇相片導入"

        if panel.runModal() == .OK {
            guard !panel.urls.isEmpty else { return }
            var entries: [PhotoEntry] = []
            for url in panel.urls {
                guard let data = try? Data(contentsOf: url),
                      let cg = ImageDecodingService.createOrientedCGImage(from: data) else { continue }
                let parsed = ExifParserService.parseComplete(imageData: data)
                let entry = PhotoEntry(
                    pixelSize: CGSize(width: cg.width, height: cg.height),
                    exif: parsed.exif,
                    cgImage: cg,
                    originalMetadata: parsed.originalMetadata,
                    sourceFilename: url.lastPathComponent
                )
                entries.append(entry)
            }
            guard !entries.isEmpty else { return }
            // 無論單張或多張：一律先進入快速導入預覽介面，使用者滿意直接導出，需要才點「進階微調」進入工作台
            quickImportPayload = QuickImportPayload(entries: entries, preset: preset)
        }
    }

    private func openFilePicker(quickImport: Bool) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = !quickImport
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]

        if panel.runModal() == .OK {
            if quickImport, let firstURL = panel.urls.first {
                guard let data = try? Data(contentsOf: firstURL),
                      let cg = ImageDecodingService.createOrientedCGImage(from: data) else { return }
                let parsed = ExifParserService.parseComplete(imageData: data)
                quickImportPayload = QuickImportPayload(
                    image: cg,
                    exif: parsed.exif,
                    originalMetadata: parsed.originalMetadata,
                    sourceFilename: firstURL.lastPathComponent
                )
            } else {
                for url in panel.urls {
                    importImage(from: url)
                }
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url = url {
                        let hasAccess = url.startAccessingSecurityScopedResource()
                        let fileData = try? Data(contentsOf: url)
                        if hasAccess {
                            url.stopAccessingSecurityScopedResource()
                        }
                        if let fileData {
                            DispatchQueue.main.async {
                                importImageData(
                                    fileData,
                                    title: url.deletingPathExtension().lastPathComponent,
                                    sourceFilename: url.lastPathComponent
                                )
                            }
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                let suggestedName = provider.suggestedName
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    if let data = data {
                        DispatchQueue.main.async {
                            let baseTitle = (suggestedName?.isEmpty == false) ? suggestedName! : "未命名相片"
                            importImageData(data, title: baseTitle, sourceFilename: suggestedName)
                        }
                    }
                }
            }
        }
        return true
    }

    private func importImage(from url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else { return }
        importImageData(
            data,
            title: url.deletingPathExtension().lastPathComponent,
            sourceFilename: url.lastPathComponent
        )
    }

    private func importImageData(
        _ data: Data,
        title: String = "未命名相片",
        sourceFilename: String? = nil
    ) {
        let parsed = ExifParserService.parseComplete(imageData: data)
        let record = ArtworkRecord(
            title: title,
            storagePolicy: StoragePolicy.currentDefault(),
            sourceImageData: data,
            originalMetadataData: parsed.originalMetadata?.encodedJSONData(),
            sourceFilename: sourceFilename
        )
        record.exifJSON = (try? JSONEncoder().encode(parsed.exif)).flatMap { String(data: $0, encoding: .utf8) }
        
        // 生成縮圖
        if let cg = ImageDecodingService.createOrientedCGImage(from: data, maxPixelSize: 512),
           let thumbData = ArtworkImageCacheService.makeJPEG(from: cg, maxDimension: 512) {
            record.thumbnailData = thumbData
        }
        modelContext.insert(record)
        try? modelContext.save()
        openEditor(for: record)
    }
}
#endif
