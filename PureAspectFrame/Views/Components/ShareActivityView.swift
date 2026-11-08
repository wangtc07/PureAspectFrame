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
        VStack(spacing: 16) {
            HStack {
                Text("導出作品 (\(max(fileURLs.count, images.count)) 張)")
                    .font(.headline)
                Spacer()
                Button("關閉") {
                    dismiss()
                }
            }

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
                Button {
                    saveToFolder()
                } label: {
                    Label("儲存至資料夾…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)

                if !savedURLs.isEmpty || !fileURLs.isEmpty {
                    Button {
                        let urls = savedURLs.isEmpty ? fileURLs : savedURLs
                        NSWorkspace.shared.activateFileViewerSelecting(urls)
                    } label: {
                        Label("在 Finder 中顯示", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                }

                if let firstImg = images.first {
                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.writeObjects([firstImg])
                        statusMessage = "已複製至剪貼簿"
                    } label: {
                        Label("複製圖片", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 340)
    }

    private func saveToFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "儲存至此資料夾"

        guard panel.runModal() == .OK, let folderURL = panel.url else { return }
        var written: [URL] = []
        let timestamp = Int(Date().timeIntervalSince1970)

        if !fileURLs.isEmpty {
            for (idx, srcURL) in fileURLs.enumerated() {
                let destName = fileURLs.count > 1
                    ? "PureAspectFrame_\(timestamp)_\(idx + 1).\(srcURL.pathExtension.isEmpty ? "jpg" : srcURL.pathExtension)"
                    : "PureAspectFrame_\(timestamp).\(srcURL.pathExtension.isEmpty ? "jpg" : srcURL.pathExtension)"
                let destURL = folderURL.appendingPathComponent(destName)
                try? FileManager.default.removeItem(at: destURL)
                if (try? FileManager.default.copyItem(at: srcURL, to: destURL)) != nil {
                    written.append(destURL)
                }
            }
        } else {
            for (idx, img) in images.enumerated() {
                let destName = images.count > 1
                    ? "PureAspectFrame_\(timestamp)_\(idx + 1).jpg"
                    : "PureAspectFrame_\(timestamp).jpg"
                let destURL = folderURL.appendingPathComponent(destName)
                if let data = img.jpegData(compressionQuality: 0.95) {
                    try? data.write(to: destURL)
                    written.append(destURL)
                }
            }
        }
        savedURLs = written
        statusMessage = "已成功儲存 \(written.count) 個檔案至 \(folderURL.lastPathComponent)"
    }
}
#endif
