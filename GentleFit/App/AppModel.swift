import SwiftUI
import AVFoundation

enum BoardBackground: String, CaseIterable, Identifiable {
    case light, neutral, dark, highContrast, linen, felt
    var id: String { rawValue }
    var label: String {
        switch self {
        case .light: return "Light"
        case .neutral: return "Neutral"
        case .dark: return "Dark"
        case .highContrast: return "High contrast"
        case .linen: return "Linen texture"
        case .felt: return "Felt texture"
        }
    }
}

/// UserDefaults keys used with @AppStorage.
enum SettingsKey {
    static let background = "boardBackground"
    static let sound = "soundOn"
    static let vibration = "vibrationOn"
    static let tapToPlace = "tapToPlace"
    static let lastPieceCount = "lastPieceCount"
}

struct GameRoute: Identifiable, Hashable {
    let puzzleID: String
    let pieceCount: Int
    let mystery: Bool
    var id: String { "\(puzzleID)-\(pieceCount)-\(mystery)" }
}

/// App-wide state and services. Lists are read straight from the store; the
/// `version` counter tells views to re-read after a change.
@MainActor
final class AppModel: ObservableObject {
    let store: Store
    let images: ImageStore
    let catalog: CatalogRepository
    let ads = AdsManager()
    let feedback = Feedback()

    @Published private(set) var balance = 0
    @Published private(set) var unlocked: Set<String> = []
    @Published private(set) var favorites: Set<String> = []
    @Published private(set) var downloads: [String: DownloadRecord] = [:]
    @Published private(set) var catalogMeta = CatalogMeta()
    @Published private(set) var version = 0
    @Published private(set) var refreshing = false
    @Published var activeGame: GameRoute?

    private var started = false

    /// `-GFScreenshot <scene>` launch argument: used by CI to capture App Store
    /// screenshots (gallery, game, complete, coins). Ads stay off in this mode.
    static let screenshotScene: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-GFScreenshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }()

    init() {
        let s = (try? Store(path: Store.defaultPath())) ?? (try! Store(path: ":memory:"))
        store = s
        images = ImageStore(store: s)
        catalog = CatalogRepository(store: s, source: CatalogRepository.makeSource())
    }

    var catalogDescription: String { catalog.source.description }
    var isSampleCatalog: Bool { catalog.source.isSample }

    func start() async {
        guard !started else { return }
        started = true
        // Built-in puzzles first so everything is playable offline immediately.
        try? await catalog.seedBundled()
        reload()
        await refresh()
    }

    /// Fills the store with a little play history so screenshots look lived-in.
    func prepareScreenshot(_ scene: String) async {
        let finished = ["nature-lake", "animals-koi", "art-glass"]
        for id in finished {
            if let p = store.puzzle(id) {
                let g = JigsawGame.newGame(pieceCount: 64, seed: 11)
                while !g.isComplete { g.hint() }
                _ = try? store.complete(puzzle: p, game: g, mystery: false, startedAt: 0)
            }
        }
        if let p = store.puzzle("colors-spectrum") {
            let g = JigsawGame.newGame(pieceCount: 144, seed: 5)
            for _ in 0..<60 { g.hint() }
            try? store.saveGame(puzzleID: p.id, pieceCount: 144, mystery: false, state: g.encode(), placed: g.placedCount, startedAt: 0)
        }
        store.setFavorite("flowers-bouquet", true)
        store.deleteSave(puzzleID: "flowers-meadow", pieceCount: 100, mystery: false)
        store.deleteSave(puzzleID: "landmarks-windmill", pieceCount: 64, mystery: false)
        reload()
    }

    func reload() {
        balance = store.balance()
        unlocked = store.unlockedIDs()
        favorites = store.favoriteIDs()
        downloads = Dictionary(store.downloads().map { ($0.puzzleID, $0) }, uniquingKeysWith: { a, _ in a })
        catalogMeta = catalog.meta()
        version += 1
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        await catalog.refresh()
        refreshing = false
        reload()
    }

    /// Re-check the catalog when coming back to the app after a long while.
    func refreshIfStale() async {
        if Date().timeIntervalSince1970 - catalogMeta.lastAttemptAt > 12 * 3600 { await refresh() }
    }

    func loadMore(category: String?) async -> Bool {
        let added = await catalog.loadMore(category: category)
        reload()
        return added
    }

    func daily() -> DailyPuzzle? { catalog.daily() }

    func isLocked(_ p: Puzzle) -> Bool { store.isLocked(p, unlocked: unlocked) }

    func toggleFavorite(_ id: String) {
        store.setFavorite(id, !favorites.contains(id))
        reload()
    }

    func redeem(_ collectionID: String) -> RedeemResult {
        let r = store.redeem(collectionID)
        reload()
        return r
    }

    // MARK: Downloads (removing one keeps saved progress — saves are keyed by puzzle id)

    func download(_ p: Puzzle) {
        guard !p.isBundled else { return }
        store.upsertDownload(DownloadRecord(puzzleID: p.id, status: .downloading, fileName: nil, bytes: 0,
                                            updatedAt: Date().timeIntervalSince1970, error: nil))
        reload()
        let store = self.store, images = self.images
        Task.detached(priority: .utility) {
            var record = DownloadRecord(puzzleID: p.id, status: .failed, fileName: nil, bytes: 0,
                                        updatedAt: Date().timeIntervalSince1970, error: nil)
            do {
                let data = try images.bytesForDownload(p)
                guard ImageStore.decodeSquare(data, maxPixels: 256) != nil else { throw ImageError.unreadable }
                let url = images.downloadURL(p.id)
                try data.write(to: url, options: .atomic)
                record.status = .done
                record.fileName = url.lastPathComponent
                record.bytes = data.count
            } catch {
                record.error = error.localizedDescription
            }
            record.updatedAt = Date().timeIntervalSince1970
            // Don't resurrect a download the player cancelled meanwhile.
            if store.download(p.id) != nil { store.upsertDownload(record) }
            await MainActor.run { self.reload() }
        }
    }

    func removeDownload(_ id: String) {
        try? FileManager.default.removeItem(at: images.downloadURL(id))
        store.deleteDownload(id)
        reload()
    }
}

/// Optional sound and vibration cues (both can be switched off in Settings).
final class Feedback {
    private var snapPlayer: AVAudioPlayer?
    private var completePlayer: AVAudioPlayer?
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private let success = UINotificationFeedbackGenerator()

    init() {
        // Ambient: respects the silent switch and mixes with the user's music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        func load(_ name: String) -> AVAudioPlayer? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds") else { return nil }
            let p = try? AVAudioPlayer(contentsOf: url)
            p?.prepareToPlay()
            return p
        }
        snapPlayer = load("snap")
        completePlayer = load("complete")
    }

    func snap(sound: Bool, vibrate: Bool) {
        if sound { snapPlayer?.currentTime = 0; snapPlayer?.play() }
        if vibrate { impact.impactOccurred() }
    }

    func complete(sound: Bool, vibrate: Bool) {
        if sound { completePlayer?.currentTime = 0; completePlayer?.play() }
        if vibrate { success.notificationOccurred(.success) }
    }
}
