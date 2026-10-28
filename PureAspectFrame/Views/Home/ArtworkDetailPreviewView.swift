import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Photos)
import Photos
#endif

/// 歷史作品全螢幕高畫質放大預覽檢視器 (支援雙指縮放、雙擊放大、拖曳平移、重新編輯與分享)
public struct ArtworkDetailPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    public let record: ArtworkRecord
    public var onReEdit: ((ArtworkRecord, UIImage?) -> Void)?
    public var onDelete: ((ArtworkRecord) -> Void)?

    @State private var previewImage: UIImage?
    @State private var isLoadingImage: Bool = false

    // 手勢縮放與平移狀態
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    // 控制列顯示/隱藏 (沉浸式看圖)
    @State private var showControls: Bool = true
    @State private var showingDeleteAlert: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var shareItems: [Any] = []

    public init(
        record: ArtworkRecord,
        onReEdit: ((ArtworkRecord, UIImage?) -> Void)? = nil,
        onDelete: ((ArtworkRecord) -> Void)? = nil
    ) {
        self.record = record
        self.onReEdit = onReEdit
        self.onDelete = onDelete
    }

    public var body: some View {
        ZStack {
            // 背景底色：深色沉浸式
            Color.black
                .ignoresSafeArea()

            // 1. 核心圖片縮放檢視區
            GeometryReader { proxy in
                ZStack {
                    if let image = previewImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(scale)
                            .offset(offset)
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        let delta = value / lastScale
                                        lastScale = value
                                        let newScale = scale * delta
                                        scale = min(max(newScale, 1.0), 4.0)
                                    }
                                    .onEnded { _ in
                                        lastScale = 1.0
                                        if scale < 1.0 {
                                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                                scale = 1.0
                                                offset = .zero
                                            }
                                        }
                                    }
                                    .simultaneously(
                                        with: DragGesture()
                                            .onChanged { value in
                                                guard scale > 1.0 else { return }
                                                offset = CGSize(
                                                    width: lastOffset.width + value.translation.width,
                                                    height: lastOffset.height + value.translation.height
                                                )
                                            }
                                            .onEnded { _ in
                                                lastOffset = offset
                                            }
                                    )
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                    if scale > 1.2 {
                                        scale = 1.0
                                        offset = .zero
                                        lastOffset = .zero
                                    } else {
                                        scale = 2.5
                                    }
                                }
                            }
                            .onTapGesture(count: 1) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showControls.toggle()
                                }
                            }
                    } else if isLoadingImage {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "photo")
                                .font(.system(size: 48, weight: .light))
                                .foregroundStyle(.white.opacity(0.5))
                            Text("無法載入預覽圖")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }

            // 2. 頂部工具列 (Liquid Glass 關閉按鈕與作品標題)
            if showControls {
                VStack {
                    topFloatingBar
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Spacer()
                    bottomFloatingBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .onAppear {
            loadImage()
        }
        .sheet(isPresented: $showingShareSheet) {
            ShareActivityView(activityItems: shareItems)
        }
        .confirmationDialog(
            "確定要刪除此作品嗎？",
            isPresented: $showingDeleteAlert,
            titleVisibility: .visible
        ) {
            Button("刪除作品", role: .destructive) {
                onDelete?(record)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("刪除後將無法復原。")
        }
    }

    // MARK: - 頂部控制列
    private var topFloatingBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.2))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("關閉預覽")
            .accessibilityIdentifier("artwork_preview_close_button")

            Spacer()

            VStack(spacing: 2) {
                Text(record.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(formattedDate(record.createdAt))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }

            Spacer()

            // 保持平衡的空空間
            Color.clear
                .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .background(Color.black.opacity(0.5).ignoresSafeArea(edges: .top))
    }

    // MARK: - 底部控制列
    private var bottomFloatingBar: some View {
        VStack(spacing: 12) {
            // 標籤列
            HStack(spacing: 8) {
                Label(
                    record.storagePolicy == .fullImage ? "已存高畫質圖" : "僅保留設定",
                    systemImage: record.storagePolicy == .fullImage ? "photo.fill" : "slider.horizontal.3"
                )
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.15))
                .clipShape(Capsule())

                if record.diskSizeBytes > 0 {
                    Text(formattedFileSize(record.diskSizeBytes))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.1))
                        .clipShape(Capsule())
                }
            }

            // 功能按鈕組
            HStack(spacing: 24) {
                // 再次編輯按鈕
                Button {
                    onReEdit?(record, previewImage)
                    dismiss()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 20, weight: .semibold))
                        Text("再次編輯")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(minWidth: 64)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("artwork_preview_reedit_button")

                // 導出/分享按鈕
                Button {
                    exportArtwork()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 20, weight: .semibold))
                        Text("分享導出")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(minWidth: 64)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("artwork_preview_share_button")

                // 刪除按鈕
                Button {
                    showingDeleteAlert = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 20, weight: .semibold))
                        Text("刪除")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.red.opacity(0.9))
                    .frame(minWidth: 64)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("artwork_preview_delete_button")
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 24)
            .background(Color.white.opacity(0.18))
            .clipShape(Capsule())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .background(Color.black.opacity(0.5).ignoresSafeArea(edges: .bottom))
    }

    // MARK: - 圖片載入邏輯
    private func loadImage() {
        if let data = record.displayPreviewData, let img = UIImage(data: data) {
            self.previewImage = img
            return
        }

        // 若無直接快取，嘗試透過 PHAsset 異步載入
        guard let localId = record.assetLocalIdentifier else { return }
        isLoadingImage = true
        Task {
            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
            guard let asset = fetchResult.firstObject else {
                isLoadingImage = false
                return
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 2048, height: 2048),
                contentMode: .aspectFit,
                options: options
            ) { uiImg, _ in
                if let uiImg {
                    self.previewImage = uiImg
                }
                self.isLoadingImage = false
            }
        }
    }

    // MARK: - 導出與分享
    private func exportArtwork() {
        if let img = previewImage ?? ArtworkExportHelper.exportImage(for: record) {
            shareItems = [img]
            showingShareSheet = true
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func formattedFileSize(_ bytes: Int64) -> String {
        let kb = Double(bytes) / 1024.0
        if kb < 1000 {
            return String(format: "%.0f KB", kb)
        }
        let mb = kb / 1024.0
        return String(format: "%.1f MB", mb)
    }
}
