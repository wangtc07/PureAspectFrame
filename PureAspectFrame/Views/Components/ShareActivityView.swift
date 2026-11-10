import SwiftUI
#if canImport(UIKit)
import UIKit

public struct ShareActivityView: UIViewControllerRepresentable {
    public var activityItems: [Any]
    public var applicationActivities: [UIActivity]?

    public init(activityItems: [Any], applicationActivities: [UIActivity]? = nil) {
        self.activityItems = activityItems
        self.applicationActivities = applicationActivities
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#elseif canImport(AppKit)
import AppKit
import UniformTypeIdentifiers

public struct ShareActivityView: View {
    public var activityItems: [Any]
    public var applicationActivities: [Any]?
    @Environment(\.dismiss) private var dismiss
    @State private var savedURLs: [URL] = []
    @State private var statusMessage: String?

    public init(activityItems: [Any], applicationActivities: [Any]? = nil) {
        self.activityItems = activityItems
        self.applicationActivities = applicationActivities
    }

    private var fileURLs: [URL] {
        activityItems.compactMap { $0 as? URL }
    }

    private var images: [NSImage] {
        var result: [NSImage] = []
        for item in activityItems {
            if let img = item as? NSImage {
                result.append(img)
            } else if let url = item as? URL, let img = NSImage(contentsOf: url) {
                result.append(img)
            }
        }
        return result
    }

    public var body: some View {
        VStack(spacing: 0) {
            ChromeSheetHeader(title: "導出作品 (\(max(fileURLs.count, images.count)) 張)") {
                dismiss()
            }

            Divider()

            VStack(spacing: 16) {
                if !images.isEmpty {
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 12) {
                            ForEach(Array(images.enumerated()), id: \.offset) { _, img in
                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 220)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let msg = statusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    CapsuleActionButton("儲存至資料夾…", systemImage: "folder.badge.plus", style: .prominent, height: 34) {
                        saveToFolder()
                    }

                    if !savedURLs.isEmpty || !fileURLs.isEmpty {
                        CapsuleActionButton("在 Finder 中顯示", systemImage: "magnifyingglass", style: .secondary, height: 34) {
                            let urls = savedURLs.isEmpty ? fileURLs : savedURLs
                            NSWorkspace.shared.activateFileViewerSelecting(urls)
                        }
                    }

                    if let firstImg = images.first {
                        CapsuleActionButton("複製圖片", systemImage: "doc.on.doc", style: .secondary, height: 34) {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.writeObjects([firstImg])
                            statusMessage = "已複製至剪貼簿"
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 480, minHeight: 370)
        .macDismissOnOutsideClick()
    }

    private func saveToFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "儲存至此資料夾"

        guard panel.runModal() == .OK, let folderURL = panel.url else { return }
        var written: [URL] = []
        let mode = ExportDirectoryService.filenameMode()
        var reservedPaths = Set<String>()

        if !fileURLs.isEmpty {
            for srcURL in fileURLs {
                let destURLs = ExportDirectoryService.resolveSliceURLs(
                    in: folderURL,
                    sourceFilename: srcURL.lastPathComponent,
                    fallbackBaseFilename: "PureAspectFrame",
                    sliceCount: 1,
                    mode: mode,
                    reservedLowercasedPaths: &reservedPaths
                )
                if let destURL = destURLs.first {
                    try? FileManager.default.removeItem(at: destURL)
                    if (try? FileManager.default.copyItem(at: srcURL, to: destURL)) != nil {
                        written.append(destURL)
                    }
                }
            }
        } else {
            for img in images {
                let destURLs = ExportDirectoryService.resolveSliceURLs(
                    in: folderURL,
                    sourceFilename: nil,
                    fallbackBaseFilename: "PureAspectFrame",
                    sliceCount: 1,
                    mode: mode,
                    reservedLowercasedPaths: &reservedPaths
                )
                if let destURL = destURLs.first, let data = img.jpegData(compressionQuality: 0.95) {
                    try? data.write(to: destURL, options: .atomic)
                    written.append(destURL)
                }
            }
        }
        savedURLs = written
        statusMessage = "已成功儲存 \(written.count) 個檔案至 \(folderURL.lastPathComponent)"
    }
}
#endif
