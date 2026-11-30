import Foundation

enum PuzzleSource {
    /// Bundled, free, playable offline from first launch.
    static let starter = "STARTER"
    /// Bundled mystery pictures; never shown as thumbnails before completion.
    static let mystery = "MYSTERY"
    /// Bundled pictures inside coin-unlockable collections.
    static let bonus = "BONUS"
    /// From the paginated remote catalog.
    static let remote = "REMOTE"
}

struct Puzzle: Identifiable, Hashable {
    let id: String
    var title: String
    var category: String
    var source: String
    /// asset:///…, https://… or gen://style/seed
    var imageURL: String
    var thumbnailURL: String
    var author: String
    var license: String
    var licenseURL: String
    var sourceURL: String
    var collectionID: String?
    var mysteryEligible: Bool
    var sortKey: Int

    var isMystery: Bool { source == PuzzleSource.mystery || mysteryEligible }
    var isBundled: Bool { imageURL.hasPrefix("asset:///") }
}

struct PuzzleCollection: Identifiable, Hashable {
    let id: String
    var title: String
    var cost: Int
    var sortKey: Int
}

enum DownloadStatus: String {
    case queued = "QUEUED", downloading = "DOWNLOADING", done = "DONE", failed = "FAILED"
}

struct DownloadRecord: Hashable {
    let puzzleID: String
    var status: DownloadStatus
    /// File name inside the app's downloads folder (the container path can change between updates).
    var fileName: String?
    var bytes: Int
    var updatedAt: Double
    var error: String?
}

struct GameSave: Hashable {
    let puzzleID: String
    let pieceCount: Int
    let mystery: Bool
    var state: String
    var placedCount: Int
    var startedAt: Double
    var updatedAt: Double
    var completedAt: Double?
}

struct Completion: Hashable {
    let puzzleID: String
    let pieceCount: Int
    let mystery: Bool
    var firstCompletedAt: Double
    var lastCompletedAt: Double
    var timesCompleted: Int
}

struct CoinTransaction: Identifiable, Hashable {
    let id: Int
    let ledgerKey: String
    let amount: Int
    let note: String
    let createdAt: Double
}

enum RedeemResult { case success, alreadyUnlocked, notEnoughCoins, unknownCollection }

struct CompletionReward: Equatable {
    let coinsEarned: Int
    let coinsPossible: Int
    var alreadyRewarded: Bool { coinsEarned == 0 && coinsPossible > 0 }
}

let galleryCategories = ["Flowers", "Nature", "Animals", "Art", "Landmarks", "Colors", "Challenging Images"]
