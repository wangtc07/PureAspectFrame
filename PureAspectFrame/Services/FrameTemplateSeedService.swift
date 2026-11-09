import Foundation
import SwiftData

/// 負責在資料庫初始無模板時，自動寫入官方內建預設模板（如「預設 4:5 白邊」）
public final class FrameTemplateSeedService: Sendable {
    
    private static let seedKey = "has_seeded_builtin_templates_v1"
    
    @MainActor
    public static func seedBuiltInTemplatesIfNeeded(in context: ModelContext, userDefaults: UserDefaults = .standard) {
        // 遵守使用者意願：僅在首次啟動時播種一次，若使用者日後刪除模板，絕不死而復生
        if userDefaults.bool(forKey: seedKey) {
            return
        }
        
        let descriptor = FetchDescriptor<FrameTemplate>()
        if let existing = try? context.fetch(descriptor), !existing.isEmpty {
            // 資料庫中已有任何模板，標記已播種過並退出
            userDefaults.set(true, forKey: seedKey)
            return
        }
        
        let defaultDoc = QuickImportRendering.document(for: nil)
        let json = (try? JSONEncoder().encode(defaultDoc)).flatMap { String(data: $0, encoding: .utf8) }
        let builtIn = FrameTemplate(
            name: "預設 4:5 白邊",
            canvasRatio: .ig4x5,
            internalRatio: .square1x1,
            borderSettings: BorderSettings(),
            backgroundMode: .white,
            footerSettings: FooterSettings(),
            splitSettings: SplitSettings(),
            documentJSON: json,
            document: defaultDoc,
            isBuiltIn: true
        )
        context.insert(builtIn)
        try? context.save()
        userDefaults.set(true, forKey: seedKey)
    }
}
