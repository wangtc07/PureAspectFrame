import Foundation
import SwiftData

/// 負責在資料庫初始無模板時，自動寫入官方內建預設模板（如「預設 4:5 白邊」）
public final class FrameTemplateSeedService: Sendable {
    
    @MainActor
    public static func seedBuiltInTemplatesIfNeeded(in context: ModelContext) {
        let descriptor = FetchDescriptor<FrameTemplate>()
        guard let existing = try? context.fetch(descriptor) else { return }
        
        let hasDefault4x5 = existing.contains { $0.name == "預設 4:5 白邊" }
        if !hasDefault4x5 {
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
        }
    }
}
