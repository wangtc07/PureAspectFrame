import SwiftUI
import SwiftData

/// 作品詳細資訊與導出設定面板（對齊 iOS / ChekiLens 原生相簿資訊面板）
public struct ArtworkInfoSheet: View {
    public let record: ArtworkRecord
    @Environment(\.dismiss) private var dismiss

    public init(record: ArtworkRecord) {
        self.record = record
    }

    public var body: some View {
        #if os(iOS)
        NavigationStack {
            infoListContent
                .navigationTitle("作品資訊")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseToolbarButton(accessibilityLabel: "關閉") {
                            dismiss()
                        }
                    }
                }
        }
        #else
        VStack(spacing: 0) {
            ChromeSheetHeader(title: "作品資訊") {
                dismiss()
            }

            Divider()

            infoListContent
        }
        .frame(minWidth: 420, minHeight: 480)
        .macDismissOnOutsideClick()
        #endif
    }

    private var infoListContent: some View {
        List {
                // 1. 照片拍攝基本資訊
                Section("拍攝基本資訊") {
                    let exif = record.exif

                    if !exif.cameraDisplayString.isEmpty {
                        infoRow(title: "相機", value: exif.cameraDisplayString, icon: "camera.fill")
                    } else if !record.title.isEmpty && record.title != "Untitled" {
                        infoRow(title: "相機 / 標題", value: record.title, icon: "camera.fill")
                    }

                    if let lens = exif.lensModel, !lens.isEmpty {
                        infoRow(title: "鏡頭", value: lens, icon: "camera.aperture")
                    }

                    if !exif.parametersDisplayString.isEmpty {
                        infoRow(title: "拍攝參數", value: exif.parametersDisplayString, icon: "slider.horizontal.2.square")
                    } else {
                        if let focal = exif.focalLength {
                            infoRow(title: "焦距", value: "\(Int(focal))mm", icon: "scope")
                        }
                        if let fNum = exif.fNumber {
                            infoRow(title: "光圈", value: String(format: "f/%.1f", fNum), icon: "circle.circle")
                        }
                        if let shutter = exif.shutterSpeed {
                            infoRow(title: "快門", value: "\(shutter)s", icon: "timer")
                        }
                        if let iso = exif.iso {
                            infoRow(title: "ISO", value: "\(iso)", icon: "gauge.medium")
                        }
                    }

                    infoRow(title: "拍攝時間", value: formattedDate(record.createdAt), icon: "calendar")

                    if record.diskSizeBytes > 0 {
                        infoRow(title: "佔用空間", value: formattedFileSize(record.diskSizeBytes), icon: "internaldrive")
                    }

                    infoRow(
                        title: "儲存模式",
                        value: record.storagePolicy == .fullImage ? "保留完整輸出圖" : "僅保留排版設定 (節省空間)",
                        icon: record.storagePolicy == .fullImage ? "photo.fill" : "slider.horizontal.3"
                    )

                    if let localID = record.assetLocalIdentifier {
                        infoRow(title: "相簿原圖 ID", value: String(localID.prefix(18)) + "...", icon: "link")
                    }
                }

                // 2. 導出時的排版設定
                Section("導出排版設定") {
                    let doc = record.document

                    // 相片比例與旋轉
                    infoRow(
                        title: "相片比例",
                        value: "\(doc.layers.photo.imageRatio.displayName(rotated: doc.layers.photo.ratioRotated))\(doc.layers.photo.ratioRotated ? " (橫直翻轉)" : "")",
                        icon: "aspectratio"
                    )

                    if doc.layers.photo.cornerRadius.value > 0 {
                        infoRow(
                            title: "相片圓角",
                            value: String(format: "%.1f%%", doc.layers.photo.cornerRadius.value),
                            icon: "circle"
                        )
                    }

                    // 邊框留白
                    if let firstBorder = doc.layers.borders.first {
                        let insets = firstBorder.sizing.convertedToPerSide()
                        let top = String(format: "%.1f", insets.top.value)
                        let bottom = String(format: "%.1f", insets.bottom.value)
                        let left = String(format: "%.1f", insets.left.value)
                        let right = String(format: "%.1f", insets.right.value)
                        infoRow(
                            title: "邊框留白",
                            value: "上 \(top)% · 下 \(bottom)% · 左 \(left)% · 右 \(right)%",
                            icon: "rectangle.inset.filled"
                        )

                        if doc.layers.borders.count > 1 {
                            infoRow(title: "邊框層數", value: "\(doc.layers.borders.count) 層邊框", icon: "square.3.layers.3d")
                        }
                    }

                    // 背景模式
                    infoRow(title: "背景模式", value: backgroundModeTitle(doc.background), icon: "paintpalette")

                    // 底欄配置
                    if !doc.layers.infos.isEmpty {
                        infoRow(title: "底欄配置", value: "\(doc.layers.infos.count) 個資訊標籤欄位", icon: "character.textbox")
                    }

                    // 膠片顆粒
                    let grain = doc.output.effectiveFilmGrain
                    if grain.isOn {
                        infoRow(title: "膠片顆粒", value: "強度 \(Int(grain.strength))% · 暗部 \(Int(grain.shadow))% · 亮部 \(Int(grain.highlight))%", icon: "sparkles")
                    }

                    // 橫向左右切割
                    if let split = doc.layers.split, split.count > 1 {
                        infoRow(title: "橫向切割", value: "\(split.count) 張切片", icon: "scissors")
                    }

                // 輸出解析度設定
                infoRow(title: "導出畫質", value: outputSizeTitle(doc.output.effectiveSize), icon: "arrow.down.circle")
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
    }

    private func infoRow(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Label(title, systemImage: icon)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .foregroundStyle(.primary)
                .fontWeight(.medium)
                .lineLimit(1)
        }
        .font(.subheadline)
    }

    private func backgroundModeTitle(_ bg: BackgroundSpec) -> String {
        if let frost = bg.frostRadius {
            return "原圖毛玻璃 (\(Int(frost.value))%)"
        } else if bg.color == .white {
            return "純白"
        } else if bg.color == .black {
            return "純黑"
        } else {
            let r = Int(bg.color.red * 255)
            let g = Int(bg.color.green * 255)
            let b = Int(bg.color.blue * 255)
            return String(format: "#%02X%02X%02X", r, g, b)
        }
    }

    private func outputSizeTitle(_ choice: OutputSizeChoice) -> String {
        switch choice {
        case .snsHigh: return "社群最佳化 (SNS High)"
        case .custom(let width): return "自訂寬度 (\(width)px)"
        case .originalPhoto: return "原始相片解析度"
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.dateFormat = "yyyy年M月d日 EEEE HH:mm"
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
