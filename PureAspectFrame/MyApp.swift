#if os(iOS)
import SwiftUI
import SwiftData

@MainActor
@main
struct MyApp: App {
    let sharedModelContainer: ModelContainer

    init() {
        let schema = Schema([
            ManualLens.self,
            FrameTemplate.self,
            ArtworkRecord.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            let container = try ModelContainer(for: schema, configurations: [modelConfiguration])
            LegacyArtworkMigrationService.purgeLegacyArtworksIfNeeded(in: container.mainContext)
            FrameTemplateSeedService.seedBuiltInTemplatesIfNeeded(in: container.mainContext)
            self.sharedModelContainer = container
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}
#endif
