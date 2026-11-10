import Foundation
import CoreGraphics
import SwiftData
#if canImport(AppKit)
import AppKit
#endif

/// macOS 導出檔案命名規則
public nonisolated enum MacExportFilenameMode: String, CaseIterable, Codable, Sendable {
    /// 不覆蓋原檔，同名自動加上序號後綴（_2、_3…）
    case appendSuffix = "appendSuffix"
    /// 保留原始檔名，目標位置已有同名原檔時直接覆蓋
    case preserveOriginal = "preserveOriginal"

    public var title: String {
        switch self {
        case .appendSuffix:
            return "同名加後綴（不覆蓋原檔）"
        case .preserveOriginal:
            return "保留原始檔名（覆蓋原檔）"
        }
    }

    public var subtitle: String {
        switch self {
        case .appendSuffix:
            return "使用原檔名並自動加上 _2、_3… 序號避免覆蓋原檔"
        case .preserveOriginal:
            return "直接以原始檔名儲存，目標資料夾已有同名檔案時直接覆蓋"
        }
    }
}

/// 導出目錄管理服務（支援 macOS 預設導出資料夾、安全權限書籤 Security-Scoped Bookmark，以及直接在 Finder 顯示）
public final class ExportDirectoryService: @unchecked Sendable {
    public static let shared = ExportDirectoryService()
    public nonisolated static let exportFilenameModeKey = "mac_export_filename_mode"

    public nonisolated struct ExportItem: Sendable {
        public var slices: [CGImage]
        public var exif: ExifMetadata?
        public var originalMetadata: OriginalImageMetadata?
        public var sourceFilename: String?
        public var fallbackBaseFilename: String

        public init(
            slices: [CGImage],
            exif: ExifMetadata? = nil,
            originalMetadata: OriginalImageMetadata? = nil,
            sourceFilename: String? = nil,
            fallbackBaseFilename: String = "PureAspectFrame"
        ) {
            self.slices = slices
            self.exif = exif
            self.originalMetadata = originalMetadata
            self.sourceFilename = sourceFilename
            self.fallbackBaseFilename = fallbackBaseFilename
        }
    }

    private let bookmarkKey = "custom_export_directory_bookmark"
    private let pathDisplayKey = "custom_export_directory_path"

    private init() {}

    public nonisolated static func filenameMode(userDefaults: UserDefaults = .standard) -> MacExportFilenameMode {
        guard let raw = userDefaults.string(forKey: exportFilenameModeKey),
              let mode = MacExportFilenameMode(rawValue: raw) else {
            return .appendSuffix
        }
        return mode
    }

    public nonisolated static func setFilenameMode(
        _ mode: MacExportFilenameMode,
        userDefaults: UserDefaults = .standard
    ) {
        userDefaults.set(mode.rawValue, forKey: exportFilenameModeKey)
    }

    /// 依設定計算各切片的輸出路徑（支援保留原始檔名覆蓋、或自動加序號 _2 防撞名）
    public nonisolated static func resolveSliceURLs(
        in folderURL: URL,
        sourceFilename: String?,
        fallbackBaseFilename: String,
        sliceCount: Int,
        mode: MacExportFilenameMode,
        reservedLowercasedPaths: inout Set<String>,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> [URL] {
        guard sliceCount > 0 else { return [] }

        let (stem, ext) = sanitizedStemAndExtension(
            sourceFilename: sourceFilename,
            fallbackBaseFilename: fallbackBaseFilename
        )
        let hasExplicitSourceName = !(sourceFilename?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        switch mode {
        case .preserveOriginal:
            if sliceCount == 1 {
                let directURL = folderURL.appendingPathComponent("\(stem).\(ext)")
                if hasExplicitSourceName || !reservedLowercasedPaths.contains(directURL.path.lowercased()) {
                    reservedLowercasedPaths.insert(directURL.path.lowercased())
                    return [directURL]
                }
                // 同批次無原始檔名的備援項目避免在同一批次內自我覆蓋
                return nextAvailableGroupURLs(
                    in: folderURL,
                    stem: stem,
                    ext: ext,
                    sliceCount: 1,
                    startIndex: 2,
                    reservedLowercasedPaths: &reservedLowercasedPaths,
                    fileExists: fileExists
                )
            } else {
                let urls = (1...sliceCount).map { idx in
                    folderURL.appendingPathComponent("\(stem)_\(idx).\(ext)")
                }
                for url in urls {
                    reservedLowercasedPaths.insert(url.path.lowercased())
                }
                return urls
            }

        case .appendSuffix:
            return nextAvailableGroupURLs(
                in: folderURL,
                stem: stem,
                ext: ext,
                sliceCount: sliceCount,
                startIndex: 2,
                reservedLowercasedPaths: &reservedLowercasedPaths,
                fileExists: fileExists
            )
        }
    }

    private nonisolated static func nextAvailableGroupURLs(
        in folderURL: URL,
        stem: String,
        ext: String,
        sliceCount: Int,
        startIndex: Int,
        reservedLowercasedPaths: inout Set<String>,
        fileExists: (URL) -> Bool
    ) -> [URL] {
        var seq = startIndex
        while true {
            let candidates: [URL]
            if sliceCount == 1 {
                candidates = [folderURL.appendingPathComponent("\(stem)_\(seq).\(ext)")]
            } else {
                candidates = (1...sliceCount).map { idx in
                    folderURL.appendingPathComponent("\(stem)_\(seq)_\(idx).\(ext)")
                }
            }
            let hasCollision = candidates.contains { url in
                reservedLowercasedPaths.contains(url.path.lowercased()) || fileExists(url)
            }
            if !hasCollision {
                for url in candidates {
                    reservedLowercasedPaths.insert(url.path.lowercased())
                }
                return candidates
            }
            seq += 1
        }
    }

    private nonisolated static func sanitizedStemAndExtension(
        sourceFilename: String?,
        fallbackBaseFilename: String
    ) -> (stem: String, ext: String) {
        let cleanedFallback = sanitizeFilenameComponent(fallbackBaseFilename)
        let effectiveFallback = cleanedFallback.isEmpty ? "PureAspectFrame" : cleanedFallback

        guard let rawName = sourceFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawName.isEmpty else {
            return (effectiveFallback, "jpg")
        }

        let lastComponent = (rawName as NSString).lastPathComponent
        let rawExt = (lastComponent as NSString).pathExtension
        let rawStem = (lastComponent as NSString).deletingPathExtension

        let cleanedStem = sanitizeFilenameComponent(rawStem)
        let stem = cleanedStem.isEmpty ? effectiveFallback : cleanedStem
        let lowerExt = rawExt.lowercased()
        let ext = (lowerExt == "jpg" || lowerExt == "jpeg") ? rawExt : "jpg"
        return (stem, ext)
    }

    private nonisolated static func sanitizeFilenameComponent(_ raw: String) -> String {
        raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
    }

    /// 將多組 ExportItem 依檔名規則實際寫入目標資料夾（可於單元測試與 macOS 導出共用）
    @discardableResult
    public nonisolated static func writeExportedItems(
        _ items: [ExportItem],
        to folderURL: URL,
        mode: MacExportFilenameMode,
        compressionQuality: Double = 0.95
    ) -> [URL] {
        guard !items.isEmpty else { return [] }
        var reservedPaths = Set<String>()
        var writtenURLs: [URL] = []

        for item in items where !item.slices.isEmpty {
            let destURLs = resolveSliceURLs(
                in: folderURL,
                sourceFilename: item.sourceFilename,
                fallbackBaseFilename: item.fallbackBaseFilename,
                sliceCount: item.slices.count,
                mode: mode,
                reservedLowercasedPaths: &reservedPaths
            )
            for (slice, fileURL) in zip(item.slices, destURLs) {
                if let data = ColorSpaceService.exportImageWithMetadata(
                    image: slice,
                    metadata: item.exif,
                    originalMetadata: item.originalMetadata,
                    compressionQuality: compressionQuality
                ) {
                    do {
                        try data.write(to: fileURL, options: .atomic)
                        writtenURLs.append(fileURL)
                    } catch {
                        continue
                    }
                }
            }
        }
        return writtenURLs
    }
    
    /// 取得目前設定的自訂導出目錄 URL（如果有設定且書籤有效）
    public var customExportDirectoryURL: URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else {
            return nil
        }
        var isStale = false
        do {
            #if os(macOS)
            let url = try URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            if isStale {
                if let refreshed = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(refreshed, forKey: bookmarkKey)
                }
            }
            return url
            #else
            return nil
            #endif
        } catch {
            return nil
        }
    }
    
    /// 取得目前設定的自訂導出目錄顯示文字
    public var currentExportDirectoryPath: String? {
        if let custom = customExportDirectoryURL {
            return custom.path
        }
        return UserDefaults.standard.string(forKey: pathDisplayKey)
    }
    
    /// 設定自訂導出目錄（產生 Security-Scoped Bookmark）
    public func setExportDirectory(_ url: URL) {
        #if os(macOS)
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        if let bookmarkData = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(bookmarkData, forKey: bookmarkKey)
            UserDefaults.standard.set(url.path, forKey: pathDisplayKey)
        }
        #endif
    }
    
    /// 清除自訂導出目錄設定
    public func clearExportDirectory() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: pathDisplayKey)
    }
    
    #if os(macOS)
    /// 選擇資料夾（透過 NSOpenPanel）
    public func chooseExportDirectory(prompt: String = "設為預設導出資料夾") -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = prompt
        if panel.runModal() == .OK {
            return panel.url
        }
        return nil
    }
    
    /// 將圖片寫入指定目錄（若無指定則嘗試使用自訂目錄，再沒有則彈出 Finder 讓使用者選擇）
    public func saveExportedImages(
        _ images: [CGImage],
        exif: ExifMetadata? = nil,
        originalMetadata: OriginalImageMetadata? = nil,
        sourceFilename: String? = nil,
        baseFilename: String = "PureAspectFrame"
    ) -> [URL] {
        guard !images.isEmpty else { return [] }
        return saveExportedItems([
            ExportItem(
                slices: images,
                exif: exif,
                originalMetadata: originalMetadata,
                sourceFilename: sourceFilename,
                fallbackBaseFilename: baseFilename
            )
        ])
    }

    /// 依各自原圖資訊與檔名設定批次導出多組切片至指定或選擇之資料夾
    public func saveExportedItems(
        _ items: [ExportItem],
        userDefaults: UserDefaults = .standard
    ) -> [URL] {
        guard !items.isEmpty else { return [] }
        var targetFolderURL: URL? = customExportDirectoryURL
        var isSecurityScoped = false

        if let folder = targetFolderURL {
            isSecurityScoped = folder.startAccessingSecurityScopedResource()
        } else {
            targetFolderURL = chooseExportDirectory(prompt: "導出至此資料夾")
            if targetFolderURL == nil { return [] }
        }

        defer {
            if isSecurityScoped, let folder = targetFolderURL {
                folder.stopAccessingSecurityScopedResource()
            }
        }

        guard let folderURL = targetFolderURL else { return [] }

        let mode = Self.filenameMode(userDefaults: userDefaults)
        return Self.writeExportedItems(items, to: folderURL, mode: mode, compressionQuality: 0.95)
    }
    
    /// 在 Finder 中顯示例項
    public func revealInFinder(urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
    
    /// 在 Finder 中打開目前設定的資料夾
    public func openCurrentFolderInFinder() {
        if let folder = customExportDirectoryURL {
            let hasAccess = folder.startAccessingSecurityScopedResource()
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder.path)
            if hasAccess {
                folder.stopAccessingSecurityScopedResource()
            }
        }
    }
    #endif
}
