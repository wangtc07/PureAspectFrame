#if os(macOS)
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

public enum MacSidebarSection: String, CaseIterable, Identifiable {
    case allArtworks = "所有作品"
    case savedImages = "已存圖"
    case settingsOnly = "僅設定"
    case templates = "模板庫"
    case lenses = "手動鏡頭"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .allArtworks: return "photo.stack"
        case .savedImages: return "photo"
        case .settingsOnly: return "slider.horizontal.3"
        case .templates: return "square.grid.2x2"
        case .lenses: return "camera.aperture"
        }
    }
}

public struct MacHomeView: View {
    @Query(sort: \ArtworkRecord.createdAt, order: .reverse) private var artworks: [ArtworkRecord]
    @Query(sort: \FrameTemplate.createdAt, order: .reverse) private var templates: [FrameTemplate]
    @Query(sort: \ManualLens.name) private var lenses: [ManualLens]
    @Environment(\.modelContext) private var modelContext

    @State private var selectedSection: MacSidebarSection = .allArtworks
    @State private var selectedArtworkID: UUID?
    @State private var isTargetedForDrop: Bool = false
    @State private var isImporting: Bool = false
    @State private var statusMessage: String?

    public init() {}

    private var filteredArtworks: [ArtworkRecord] {
        switch selectedSection {
        case .allArtworks:
            return artworks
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
                    openFilePicker()
                } label: {
                    Label("導入照片", systemImage: "plus")
                }

                Button {
                    // 重新整理或設定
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
                ForEach([MacSidebarSection.allArtworks, .savedImages, .settingsOnly]) { section in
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
        case .allArtworks, .savedImages, .settingsOnly:
            artworksGridView
        case .templates:
            templatesListView
        case .lenses:
            lensesListView
        }
    }

    private var artworksGridView: some View {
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

    private func artworkCard(_ record: ArtworkRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .aspectRatio(1, contentMode: .fit)

                if let thumb = record.thumbnailData, let nsImg = NSImage(data: thumb) {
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

            VStack(alignment: .leading, spacing: 2) {
                Text(record.title.isEmpty ? "未命名作品" : record.title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)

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
        .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)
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

            Button("選擇相片匯入") {
                openFilePicker()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var templatesListView: some View {
        List(templates) { template in
            HStack {
                VStack(alignment: .leading) {
                    Text(template.name)
                        .font(.headline)
                    Text("畫布比例: \(template.canvasRatioRaw)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(template.createdAt, style: .date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .overlay {
            if templates.isEmpty {
                Text("尚無儲存的模板")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var lensesListView: some View {
        List(lenses) { lens in
            HStack {
                VStack(alignment: .leading) {
                    Text(lens.name)
                        .font(.headline)
                    Text(lens.displayTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if lens.isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                }
            }
            .padding(.vertical, 4)
        }
        .overlay {
            if lenses.isEmpty {
                Text("尚無手動鏡頭")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions
    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]

        if panel.runModal() == .OK {
            for url in panel.urls {
                importImage(from: url)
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
    }
}
#endif
