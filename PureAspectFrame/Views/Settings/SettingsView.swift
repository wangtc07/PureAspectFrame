import SwiftUI
import SwiftData

/// 設定頁面（參照 Apple iOS 系統設定風格：Inset Grouped、左側彩色圓角方塊圖示、明確 2 種儲存方式選擇）
public struct SettingsView: View {
    @AppStorage(StoragePolicy.defaultStoragePolicyKey) private var defaultStoragePolicyRaw: String = StoragePolicy.settingsOnly.rawValue
    @AppStorage(EditorGestureTips.developerModeKey) private var developerModeEnabled = false
    @AppStorage(EditorGestureTips.tipSeenKey) private var hasSeenGestureTip = false

    @Query(sort: \ManualLens.createdAt, order: .reverse) private var manualLenses: [ManualLens]
    @Query private var allArtworks: [ArtworkRecord]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @State private var showingAddLens: Bool = false
    @State private var lensName: String = ""
    @State private var lensFocal: String = "50"
    @State private var lensAperture: String = "1.4"
    @State private var lensBrand: String = ""
    @State private var didResetGestureTip = false
    #if os(macOS)
    @State private var exportDirectoryPath: String? = ExportDirectoryService.shared.currentExportDirectoryPath
    @AppStorage(ExportDirectoryService.exportFilenameModeKey) private var exportFilenameModeRaw: String = MacExportFilenameMode.appendSuffix.rawValue
    #endif

    public init() {}
    
    public var body: some View {
        #if os(iOS)
        NavigationStack {
            settingsListContent
                .navigationTitle("設定")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseToolbarButton(accessibilityLabel: "關閉") {
                            dismiss()
                        }
                    }
                }
        }
        .sheet(isPresented: $showingAddLens) {
            NavigationStack {
                addLensForm
                    .navigationTitle("新增手動老鏡")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            CloseToolbarButton(accessibilityLabel: "關閉") {
                                showingAddLens = false
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            ConfirmToolbarButton(accessibilityLabel: "儲存") {
                                saveNewManualLens()
                            }
                            .disabled(lensName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
            }
            .presentationDetents([.medium])
        }
        #else
        VStack(spacing: 0) {
            ChromeSheetHeader(title: "設定") {
                dismiss()
            }

            Divider()

            settingsListContent
        }
        .sheet(isPresented: $showingAddLens) {
            VStack(spacing: 0) {
                ChromeSheetHeader(title: "新增手動老鏡") {
                    showingAddLens = false
                } trailing: {
                    CapsuleActionButton("儲存", style: .prominent, height: 32, isDisabled: lensName.trimmingCharacters(in: .whitespaces).isEmpty) {
                        saveNewManualLens()
                    }
                }

                Divider()

                addLensForm
            }
            .presentationDetents([.medium])
            .frame(minWidth: 400, minHeight: 300)
            .macDismissOnOutsideClick {
                showingAddLens = false
            }
        }
        .frame(minWidth: 480, minHeight: 540)
        .macDismissOnOutsideClick()
        #endif
    }

    private var settingsListContent: some View {
        List {
                // 1. 預設儲存方式（明確 2 種單選選項，Section Header 標註說明，徹底避免產生第 3 個無效選項列）
                Section {
                    Button {
                        defaultStoragePolicyRaw = StoragePolicy.fullImage.rawValue
                    } label: {
                        HStack {
                            SettingsRowLabel(
                                title: "保留輸出圖片",
                                subtitle: "完整寫入高解析點陣圖，不依賴原圖參照",
                                systemImage: "photo.fill",
                                iconColor: .blue
                            )
                            Spacer()
                            if defaultStoragePolicyRaw == StoragePolicy.fullImage.rawValue {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    
                    Button {
                        defaultStoragePolicyRaw = StoragePolicy.settingsOnly.rawValue
                    } label: {
                        HStack {
                            SettingsRowLabel(
                                title: "僅保留設定",
                                subtitle: "僅記錄畫布與相片參照，節省 98% 空間",
                                systemImage: "slider.horizontal.3",
                                iconColor: .purple
                            )
                            Spacer()
                            if defaultStoragePolicyRaw == StoragePolicy.settingsOnly.rawValue {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("儲存方式")
                } footer: {
                    Text("「僅保留設定」只儲存相片參照與編輯設定，瀏覽或導出時即時重繪，可節省大幅設備儲存空間。")
                }
                
                // 2. 本機空間佔用統計
                Section {
                    let totalBytes = allArtworks.reduce(0) { $0 + $1.diskSizeBytes }
                    let totalMB = Double(totalBytes) / (1024 * 1024)
                    let fullImageCount = allArtworks.filter { $0.storagePolicy == .fullImage }.count
                    let settingsOnlyCount = allArtworks.filter { $0.storagePolicy == .settingsOnly }.count
                    
                    HStack {
                        SettingsRowLabel(
                            title: "歷史作品總數",
                            subtitle: nil,
                            systemImage: "square.stack.fill",
                            iconColor: .orange
                        )
                        Spacer()
                        Text("\(allArtworks.count) 件")
                            .foregroundStyle(.secondary)
                    }
                    
                    HStack {
                        SettingsRowLabel(
                            title: "完整存圖 / 僅存設定",
                            subtitle: nil,
                            systemImage: "internaldrive.fill",
                            iconColor: .indigo
                        )
                        Spacer()
                        Text("\(fullImageCount) / \(settingsOnlyCount)")
                            .foregroundStyle(.secondary)
                    }
                    
                    HStack {
                        SettingsRowLabel(
                            title: "估計已佔用空間",
                            subtitle: nil,
                            systemImage: "chart.pie.fill",
                            iconColor: .teal
                        )
                        Spacer()
                        Text(String(format: "%.1f MB", totalMB))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("本機空間佔用")
                }
                
                #if os(macOS)
                // 3. macOS 預設導出資料夾與檔名覆蓋規則設定
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            SettingsRowLabel(
                                title: "預設導出目錄",
                                subtitle: exportDirectoryPath ?? "未設定（導出時自動彈出 Finder 選擇）",
                                systemImage: "folder.badge.gearshape",
                                iconColor: .blue
                            )
                            Spacer()
                        }
                        
                        HStack(spacing: 10) {
                            CapsuleActionButton("選擇資料夾…", systemImage: "folder.badge.plus", style: .prominent, height: 32) {
                                if let selected = ExportDirectoryService.shared.chooseExportDirectory() {
                                    ExportDirectoryService.shared.setExportDirectory(selected)
                                    exportDirectoryPath = selected.path
                                }
                            }
                            
                            if exportDirectoryPath != nil {
                                CapsuleActionButton("在 Finder 中顯示", systemImage: "magnifyingglass", style: .secondary, height: 32) {
                                    ExportDirectoryService.shared.openCurrentFolderInFinder()
                                }
                                
                                CapsuleActionButton("清除預設", systemImage: "trash", style: .destructive, height: 32) {
                                    ExportDirectoryService.shared.clearExportDirectory()
                                    exportDirectoryPath = nil
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)

                    ForEach([MacExportFilenameMode.appendSuffix, .preserveOriginal], id: \.rawValue) { mode in
                        Button {
                            exportFilenameModeRaw = mode.rawValue
                        } label: {
                            HStack {
                                SettingsRowLabel(
                                    title: mode.title,
                                    subtitle: mode.subtitle,
                                    systemImage: mode == .preserveOriginal ? "arrow.triangle.2.circlepath.doc.on.clipboard" : "doc.badge.plus",
                                    iconColor: mode == .preserveOriginal ? .orange : .teal
                                )
                                Spacer()
                                if exportFilenameModeRaw == mode.rawValue {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("導出設定")
                } footer: {
                    Text("設定預設目錄後快速導出將直接儲存至此資料夾；多張橫向切割切片會自動加上 _1、_2 編號避免互相覆蓋。")
                }
                #endif
                
                // 手動老鏡設備庫
                Section {
                    if manualLenses.isEmpty {
                        Text("尚未建立任何手動鏡頭")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(manualLenses) { lens in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lens.name)
                                        .font(.body.weight(.medium))
                                    Text("\(lens.brand.isEmpty ? "手動老鏡" : lens.brand) · \(Int(lens.focalLength))mm f/\(String(format: "%.1f", lens.maxAperture))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                RowIconActionButton(systemName: "trash", isDestructive: true, helpText: "刪除鏡頭") {
                                    modelContext.delete(lens)
                                    try? modelContext.save()
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                modelContext.delete(manualLenses[index])
                            }
                        }
                    }
                    
                    Button {
                        showingAddLens = true
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.green.gradient)
                                    .frame(width: 28, height: 28)
                                Image(systemName: "plus")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text("新增手動鏡頭")
                                .font(.body)
                                .foregroundStyle(Color.accentColor)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.chromePressable)
                } header: {
                    Text("手動老鏡設備庫")
                } footer: {
                    Text("手動鏡頭可在編輯器底欄長按鏡頭積木隨時切換與標註。")
                }

                Section {
                    Toggle(isOn: $developerModeEnabled) {
                        SettingsRowLabel(
                            title: "開發模式",
                            subtitle: "顯示除錯與引導重設選項",
                            systemImage: "hammer.fill",
                            iconColor: .gray
                        )
                    }
                    .tint(Color.accentColor)

                    if developerModeEnabled {
                        Button {
                            EditorGestureTips.resetPreviewGesturesTip()
                            hasSeenGestureTip = false
                            didResetGestureTip = true
                        } label: {
                            HStack {
                                SettingsRowLabel(
                                    title: "重設預覽手勢說明",
                                    subtitle: "下次進入編輯器會再顯示初次使用提示",
                                    systemImage: "arrow.counterclockwise",
                                    iconColor: .orange
                                )
                                Spacer()
                                if didResetGestureTip {
                                    Text("已重設")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.chromePressable)
                    }
                } header: {
                    Text("進階")
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #else
            .listStyle(.inset)
            #endif
    }

    private var addLensForm: some View {
        Form {
            Section("老鏡資訊") {
                TextField("鏡頭名稱 (如 Summicron 35/2)", text: $lensName)
                TextField("焦距 (mm)", text: $lensFocal)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                TextField("最大光圈 (如 2.0)", text: $lensAperture)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField("品牌 / 卡口 (選填)", text: $lensBrand)
            }
        }
        .formStyle(.grouped)
    }

    private func saveNewManualLens() {
        let trimmedName = lensName.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else { return }
        let f = Double(lensFocal) ?? 50
        let a = Double(lensAperture) ?? 1.4
        let lens = ManualLens(name: trimmedName, focalLength: f, maxAperture: a, brand: lensBrand)
        modelContext.insert(lens)
        try? modelContext.save()
        lensName = ""
        lensBrand = ""
        showingAddLens = false
    }
}
