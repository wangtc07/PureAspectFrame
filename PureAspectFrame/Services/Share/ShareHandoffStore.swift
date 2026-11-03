import Foundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

public struct ShareHandoffPayload: Codable, Sendable {
    public let imageData: Data
    public let exif: ExifMetadata?
    public let createdAt: Date

    public init(imageData: Data, exif: ExifMetadata? = nil, createdAt: Date = Date()) {
        self.imageData = imageData
        self.exif = exif
        self.createdAt = createdAt
    }
}

public final class ShareHandoffStore: @unchecked Sendable {
    public static let shared = ShareHandoffStore()

    public static let appGroupIdentifier = "group.wangtc07.PureAspectFrame"
    public static let urlScheme = "pureaspectframe"
    public static let quickImportHost = "quick-import"
    public static let quickImportURL = URL(string: "pureaspectframe://quick-import")!

    private static let pasteboardImageDataKey = "wangtc07.PureAspectFrame.shareImageData"
    private static let pasteboardExifDataKey = "wangtc07.PureAspectFrame.shareExifData"

    private let imageFileName = "handoff_image.bin"
    private let exifFileName = "handoff_exif.json"
    private let lock = NSLock()

    private init() {}

    /// 取得檔案存放目錄（優先使用 App Group，降級使用 tmp）
    public var storageDirectoryURL: URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier) {
            let dir = groupURL.appendingPathComponent("ShareHandoff", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("ShareHandoff", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    private var imageFileURL: URL {
        storageDirectoryURL.appendingPathComponent(imageFileName)
    }

    private var exifFileURL: URL {
        storageDirectoryURL.appendingPathComponent(exifFileName)
    }

    /// 儲存來自相簿分享的相片資料與 EXIF
    @discardableResult
    public func save(payload: ShareHandoffPayload) throws -> URL {
        lock.lock()
        defer { lock.unlock() }

        // 1. 寫入檔案系統（App Group 或 Temp 目錄）
        try payload.imageData.write(to: imageFileURL, options: .atomic)
        if let exif = payload.exif {
            let exifData = try JSONEncoder().encode(exif)
            try exifData.write(to: exifFileURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: exifFileURL)
        }

        // 2. 同步雙重備份至 UIPasteboard（跨沙盒免 App Group 權限備援）
        #if canImport(UIKit)
        UIPasteboard.general.setData(payload.imageData, forPasteboardType: Self.pasteboardImageDataKey)
        if let exif = payload.exif, let exifData = try? JSONEncoder().encode(exif) {
            UIPasteboard.general.setData(exifData, forPasteboardType: Self.pasteboardExifDataKey)
        } else {
            UIPasteboard.general.setData(Data(), forPasteboardType: Self.pasteboardExifDataKey)
        }
        #endif

        return imageFileURL
    }

    /// 是否有待處理的相片分享 payload
    public var hasPendingPayload: Bool {
        lock.lock()
        defer { lock.unlock() }

        if FileManager.default.fileExists(atPath: imageFileURL.path) {
            return true
        }

        #if canImport(UIKit)
        if let data = UIPasteboard.general.data(forPasteboardType: Self.pasteboardImageDataKey), !data.isEmpty {
            return true
        }
        #endif

        return false
    }

    /// 讀取並消費（立即清除，避免重複觸發）暫存的分享相片
    public func consumePendingPayload() -> ShareHandoffPayload? {
        lock.lock()
        defer { lock.unlock() }

        var imgData: Data? = nil
        var exif: ExifMetadata? = nil

        // 1. 優先嘗試讀取檔案系統
        if FileManager.default.fileExists(atPath: imageFileURL.path) {
            imgData = try? Data(contentsOf: imageFileURL)
            try? FileManager.default.removeItem(at: imageFileURL)

            if FileManager.default.fileExists(atPath: exifFileURL.path) {
                if let data = try? Data(contentsOf: exifFileURL) {
                    exif = try? JSONDecoder().decode(ExifMetadata.self, from: data)
                }
                try? FileManager.default.removeItem(at: exifFileURL)
            }
        }

        // 2. 若檔案系統為空，嘗試讀取 UIPasteboard 備援
        #if canImport(UIKit)
        if imgData == nil, let pbData = UIPasteboard.general.data(forPasteboardType: Self.pasteboardImageDataKey), !pbData.isEmpty {
            imgData = pbData
            UIPasteboard.general.setData(Data(), forPasteboardType: Self.pasteboardImageDataKey)

            if let pbExifData = UIPasteboard.general.data(forPasteboardType: Self.pasteboardExifDataKey), !pbExifData.isEmpty {
                exif = try? JSONDecoder().decode(ExifMetadata.self, from: pbExifData)
                UIPasteboard.general.setData(Data(), forPasteboardType: Self.pasteboardExifDataKey)
            }
        }
        #endif

        guard let validData = imgData, !validData.isEmpty else {
            return nil
        }

        return ShareHandoffPayload(imageData: validData, exif: exif)
    }

    /// 驗證 URL 是否為喚起「快速導出」的自訂 Scheme
    public static func isQuickImportDeepLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == urlScheme else {
            return false
        }
        let host = url.host?.lowercased()
        return host == quickImportHost || url.pathComponents.contains(quickImportHost)
    }
}
