import Foundation
import CoreGraphics
import SwiftData
#if canImport(AppKit)
import AppKit
#endif

/// 導出目錄管理服務（支援 macOS 預設導出資料夾、安全權限書籤 Security-Scoped Bookmark，以及直接在 Finder 顯示）
public final class ExportDirectoryService: @unchecked Sendable {
    public static let shared = ExportDirectoryService()
    
    private let bookmarkKey = "custom_export_directory_bookmark"
    private let pathDisplayKey = "custom_export_directory_path"
    
    private init() {}
    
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
        baseFilename: String = "PureAspectFrame"
    ) -> [URL] {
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
        
        var writtenURLs: [URL] = []
        let timestamp = Int(Date().timeIntervalSince1970)
        
        for (idx, image) in images.enumerated() {
            let name = images.count > 1 ? "\(baseFilename)_\(timestamp)_\(idx + 1).jpg" : "\(baseFilename)_\(timestamp).jpg"
            let fileURL = folderURL.appendingPathComponent(name)
            
            if let data = ColorSpaceService.exportImageWithMetadata(image: image, metadata: exif, compressionQuality: 0.95) {
                try? data.write(to: fileURL, options: .atomic)
                writtenURLs.append(fileURL)
            }
        }
        
        return writtenURLs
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
