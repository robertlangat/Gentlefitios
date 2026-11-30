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
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { GalleryView() }
                .tabItem { Label("Gallery", systemImage: "photo.on.rectangle") }.tag(0)
            NavigationStack { MyPuzzlesView() }
                .tabItem { Label("My Puzzles", systemImage: "puzzlepiece") }.tag(1)
            NavigationStack { CoinsView() }
                .tabItem { Label("Coins", systemImage: "star.circle") }.tag(2)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .fullScreenCover(item: $model.activeGame) { route in
            GameView(route: route)
                .environmentObject(model)
        }
        .task {
            await model.start()
            if let scene = AppModel.screenshotScene {
                await model.prepareScreenshot(scene)
                switch scene {
                case "coins": tab = 2
                case "mypuzzles": tab = 1
                case "game": model.activeGame = GameRoute(puzzleID: "flowers-meadow", pieceCount: 100, mystery: false)
                case "complete": model.activeGame = GameRoute(puzzleID: "landmarks-windmill", pieceCount: 64, mystery: false)
                default: tab = 0
                }
                return
            }
            await model.ads.start()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await model.refreshIfStale() } }
        }
    }
}
