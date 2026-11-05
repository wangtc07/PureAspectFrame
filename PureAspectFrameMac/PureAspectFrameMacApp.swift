#if os(macOS)
import SwiftUI
import SwiftData

@main
struct PureAspectFrameMacApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            ManualLens.self,
            FrameTemplate.self,
            ArtworkRecord.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            MacHomeView()
        }
        .modelContainer(sharedModelContainer)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
    }
}
#endif
