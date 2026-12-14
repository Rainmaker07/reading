import SwiftUI
import SwiftData

@main
struct ConstellateApp: App {
    let container: ModelContainer

    init() {
        let isUITesting = ProcessInfo.processInfo.arguments.contains("-UITestSampleData")
        let configuration = ModelConfiguration(isStoredInMemoryOnly: isUITesting)
        do {
            container = try ModelContainer(for: Book.self, BookTag.self, configurations: configuration)
        } catch {
            fatalError("Could not open the library: \(error)")
        }
        if isUITesting {
            SampleData.insert(into: container.mainContext)
        }
        // Covers are big pictures: keep plenty on disk so they load fast and work offline.
        URLCache.shared = URLCache(memoryCapacity: 40_000_000, diskCapacity: 300_000_000)
        Theme.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
        }
        .modelContainer(container)
    }
}

enum AppTab: Hashable {
    case library
    case discover
    case map
    case stats
    case search
}

struct RootView: View {
    @State private var selection: AppTab = .library

    var body: some View {
        TabView(selection: $selection) {
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                LibraryView()
            }
            Tab("Discover", systemImage: "safari", value: AppTab.discover) {
                DiscoverView()
            }
            Tab("Map", systemImage: "sparkles", value: AppTab.map) {
                TasteMapView()
            }
            Tab("Stats", systemImage: "chart.bar", value: AppTab.stats) {
                StatsView()
            }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                SearchBooksView()
            }
        }
        .tint(Theme.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
