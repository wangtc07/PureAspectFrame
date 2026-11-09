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
    var image: CGImage
    var exif: ExifMetadata
    var preset: QuickImportPresetItem? = nil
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
        .onAppear {
            FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: modelContext)
        }
        .sheet(item: $activeEditSession) { session in
            EditorView(session: session)
                .frame(minWidth: 980, idealWidth: 1120, minHeight: 700, idealHeight: 780)
        }
        .sheet(item: $quickImportPayload) { payload in
            QuickImportView(
                sourceImage: payload.image,
                exifMetadata: payload.exif,
                initialPreset: payload.preset
            )
            .frame(minWidth: 860, idealWidth: 980, minHeight: 640, idealHeight: 720)
        }
        .sheet(isPresented: $showingQuickImportTemplatePicker) {
            MacQuickImportTemplatePickerView { selectedPreset in
                openFilePickerForQuickImport(with: selectedPreset)
            }
        }
        .sheet(item: $previewingArtwork) { record in
            ArtworkDetailPreviewView(
                record: record,
                onDismiss: { previewingArtwork = nil },
                onDelete: { target in
                    deleteSingleArtwork(target)
                    previewingArtwork = nil
                }
            )
            .frame(minWidth: 900, idealWidth: 1040, minHeight: 660, idealHeight: 760)
        }
        .sheet(item: $infoArtwork) { record in
            ArtworkInfoSheet(record: record)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareActivityView(activityItems: exportItems)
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
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 16)], spacing: 16) {
                            ForEach(filteredArtworks) { record in
                                artworkCard(record)
                            }
                        }
                        .padding(20)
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
            Button(isAllSelected ? "取消全選" : "全選") {
                selectionState.toggleSelectAll(from: allIDs)
            }
            .buttonStyle(.bordered)

            Text("已選取 \(selectionState.selectedIDs.count) 項")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                exportSelectedArtworks()
            } label: {
                Label("批次導出", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectionState.selectedIDs.isEmpty)

            Button(role: .destructive) {
                deleteSelectedArtworks()
            } label: {
                Label("批次刪除", systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .disabled(selectionState.selectedIDs.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private func artworkCard(_ record: ArtworkRecord) -> some View {
        let isSelected = selectionState.isSelected(record.id)
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .aspectRatio(1, contentMode: .fit)

                    if let thumb = record.displayPreviewData, let nsImg = NSImage(data: thumb) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .padding(8)
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    if record.isFavorite {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                            .padding(6)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    if isSelectMode {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            .padding(6)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(record.title.isEmpty ? "未命名作品" : record.title)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        infoArtwork = record
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("作品資訊")

                    Button {
                        openEditor(for: record)
                    } label: {
                        Label("編輯", systemImage: "slider.horizontal.3")
                            .font(.caption)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                HStack {
                    Text(record.storagePolicy == .fullImage ? "已存圖" : "僅設定")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(record.storagePolicy == .fullImage ? Color.blue.opacity(0.15) : Color.orange.opacity(0.15))
                        .foregroundStyle(record.storagePolicy == .fullImage ? Color.blue : Color.orange)
                        .clipShape(Capsule())

                    Spacer()

                    Text(record.createdAt, style: .date)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected && isSelectMode ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 10))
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
        if let img = ArtworkExportHelper.exportImage(for: record), let cg = img.cgImage {
            let written = ExportDirectoryService.shared.saveExportedImages([cg], exif: nil, baseFilename: record.title)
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
        let images = ArtworkExportHelper.exportImages(for: selectedRecords)
        let cgImages = images.compactMap(\.cgImage)
        if !cgImages.isEmpty {
            let written = ExportDirectoryService.shared.saveExportedImages(cgImages, exif: nil, baseFilename: "BatchExport")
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
                Button("快速導入預覽") {
                    showingQuickImportTemplatePicker = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("選擇相片編輯") {
                    openFilePicker(quickImport: false)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Templates Management (Task 8.7)
    private var templatesListView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("已儲存的畫布模板 (\(templates.count))")
                    .font(.headline)
                Spacer()
                TextField("輸入新模板名稱（選填）", text: $newTemplateName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .onSubmit {
                        createDefaultMacTemplate()
                    }
                Button {
                    createDefaultMacTemplate()
                } label: {
                    Label("新增預設模板", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)

            Divider()

            List {
                ForEach(templates) { template in
                    HStack(spacing: 10) {
                        if editingTemplateID == template.id {
                            TextField("模板名稱", text: $editingTemplateName)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 280)
                                .onSubmit {
                                    commitMacTemplateRename(template)
                                }
                            Button("儲存") {
                                commitMacTemplateRename(template)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            Button("取消") {
                                editingTemplateID = nil
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Spacer()
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(template.name)
                                    .font(.headline)
                                Text("建立時間：\(template.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                editingTemplateID = template.id
                                editingTemplateName = template.name
                            } label: {
                                Image(systemName: "pencil")
                            }
                            .buttonStyle(.borderless)
                            .help("修改模板名稱")

                            Button(role: .destructive) {
                                modelContext.delete(template)
                                try? modelContext.save()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("刪除模板")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .overlay {
                if templates.isEmpty {
                    Text("尚無儲存的模板（可在編輯器右側面板或頂部選單將當前排版另存為新模板）")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func createDefaultMacTemplate() {
        let trimmed = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "新畫布模板 \(templates.count + 1)" : trimmed
        let defaultDoc = FrameDocument()
        let json = (try? JSONEncoder().encode(defaultDoc)).flatMap { String(data: $0, encoding: .utf8) }
        let tpl = FrameTemplate(
            name: finalName,
            documentJSON: json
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
                Button {
                    showingAddLens = true
                } label: {
                    Label("新增手動鏡頭", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)

            Divider()

            List {
                ForEach(lenses) { lens in
                    HStack(spacing: 12) {
                        Button {
                            lens.isFavorite.toggle()
                            try? modelContext.save()
                        } label: {
                            Image(systemName: lens.isFavorite ? "star.fill" : "star")
                                .foregroundStyle(lens.isFavorite ? .yellow : .secondary)
                        }
                        .buttonStyle(.borderless)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(lens.name)
                                .font(.headline)
                            Text("\(lens.brand.isEmpty ? "手動老鏡" : lens.brand) · \(Int(lens.focalLength))mm f/\(String(format: "%.1f", lens.maxAperture))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            modelContext.delete(lens)
                            try? modelContext.save()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("刪除鏡頭")
                    }
                    .padding(.vertical, 4)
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
            VStack(alignment: .leading, spacing: 14) {
                Text("新增手動老鏡")
                    .font(.headline)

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

                HStack {
                    Spacer()
                    Button("取消") {
                        showingAddLens = false
                    }
                    Button("新增") {
                        let f = Double(newLensFocal) ?? 50
                        let a = Double(newLensAperture) ?? 1.4
                        let lens = ManualLens(name: newLensName, focalLength: f, maxAperture: a, brand: newLensBrand)
                        modelContext.insert(lens)
                        try? modelContext.save()
                        newLensName = ""
                        newLensBrand = ""
                        showingAddLens = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newLensName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 360)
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
            if panel.urls.count == 1, let singleURL = panel.urls.first {
                guard let data = try? Data(contentsOf: singleURL),
                      let cg = ImageDecodingService.createOrientedCGImage(from: data) else { return }
                let exif = ExifParserService.parse(imageData: data)
                quickImportPayload = QuickImportPayload(image: cg, exif: exif, preset: preset)
            } else {
                // 多選相片：建立批次 ArtworkEditSession 並直接套用該模板打開工作台
                var entries: [PhotoEntry] = []
                for url in panel.urls {
                    guard let data = try? Data(contentsOf: url),
                          let cg = ImageDecodingService.createOrientedCGImage(from: data) else { continue }
                    let exif = ExifParserService.parse(imageData: data)
                    let entry = PhotoEntry(
                        pixelSize: CGSize(width: cg.width, height: cg.height),
                        exif: exif,
                        cgImage: cg
                    )
                    entries.append(entry)
                }
                guard !entries.isEmpty else { return }
                let doc = preset.document ?? FrameDocument()
                let session = EditSession(entries: entries, document: doc)
                activeEditSession = session
            }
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
                let exif = ExifParserService.parse(imageData: data)
                quickImportPayload = QuickImportPayload(image: cg, exif: exif)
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
                        DispatchQueue.main.async {
                            importImage(from: url)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    if let data = data {
                        DispatchQueue.main.async {
                            importImageData(data)
                        }
                    }
                }
            }
        }
        return true
    }

    private func importImage(from url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        importImageData(data, title: url.deletingPathExtension().lastPathComponent)
    }

    private func importImageData(_ data: Data, title: String = "未命名相片") {
        let exif = ExifParserService.parse(imageData: data)
        let record = ArtworkRecord(
            title: title,
            storagePolicy: .settingsOnly,
            sourceImageData: data
        )
        record.exifJSON = (try? JSONEncoder().encode(exif)).flatMap { String(data: $0, encoding: .utf8) }
        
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
