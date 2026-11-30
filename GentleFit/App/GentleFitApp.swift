import SwiftUI

@main
struct GentleFitApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Theme.sage)
        }
    }
}

enum Theme {
    static let sage = Color(red: 0.31, green: 0.435, blue: 0.322)
    static let cream = Color(red: 0.965, green: 0.945, blue: 0.906)
    static let terracotta = Color(red: 0.706, green: 0.349, blue: 0.227)
    static let highlight = Color(red: 1.0, green: 0.79, blue: 0.30)
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            NavigationStack { GalleryView() }
                .tabItem { Label("Gallery", systemImage: "photo.on.rectangle") }
            NavigationStack { MyPuzzlesView() }
                .tabItem { Label("My Puzzles", systemImage: "puzzlepiece") }
            NavigationStack { CoinsView() }
                .tabItem { Label("Coins", systemImage: "star.circle") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .fullScreenCover(item: $model.activeGame) { route in
            GameView(route: route)
                .environmentObject(model)
        }
        .task {
            await model.start()
            await model.ads.start()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await model.refreshIfStale() } }
        }
    }
}
