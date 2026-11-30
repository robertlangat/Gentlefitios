import Foundation

/// Puzzles, saves, completions, the coin ledger and unlocks. Rewards and
/// redemptions run in single transactions keyed in the ledger, so they can't
/// be applied twice — not by replays, reopening the app, or a crash mid-way.
final class Store: @unchecked Sendable {
    let db: Database

    init(path: String) throws {
        db = try Database(path: path)
        try migrate()
    }

    static func defaultPath() -> String {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("gentlefit.sqlite").path
    }

    private func migrate() throws {
        let version = try db.scalarInt("PRAGMA user_version")
        if version < 1 {
            try db.transaction {
                try db.execute("""
                CREATE TABLE IF NOT EXISTS puzzles(
                  id TEXT PRIMARY KEY, title TEXT NOT NULL, category TEXT NOT NULL, source TEXT NOT NULL,
                  imageUrl TEXT NOT NULL, thumbnailUrl TEXT NOT NULL, author TEXT NOT NULL, license TEXT NOT NULL,
                  licenseUrl TEXT NOT NULL, sourceUrl TEXT NOT NULL, collectionId TEXT,
                  mysteryEligible INTEGER NOT NULL DEFAULT 0, sortKey INTEGER NOT NULL DEFAULT 0)
                """)
                try db.execute("CREATE INDEX IF NOT EXISTS idx_puzzles_category ON puzzles(category)")
                try db.execute("CREATE INDEX IF NOT EXISTS idx_puzzles_source ON puzzles(source)")
                try db.execute("CREATE TABLE IF NOT EXISTS collections(id TEXT PRIMARY KEY, title TEXT NOT NULL, cost INTEGER NOT NULL, sortKey INTEGER NOT NULL DEFAULT 0)")
                try db.execute("CREATE TABLE IF NOT EXISTS favorites(puzzleId TEXT PRIMARY KEY, addedAt REAL NOT NULL)")
                try db.execute("CREATE TABLE IF NOT EXISTS downloads(puzzleId TEXT PRIMARY KEY, status TEXT NOT NULL, fileName TEXT, bytes INTEGER NOT NULL DEFAULT 0, updatedAt REAL NOT NULL, error TEXT)")
                try db.execute("""
                CREATE TABLE IF NOT EXISTS game_saves(
                  puzzleId TEXT NOT NULL, pieceCount INTEGER NOT NULL, mystery INTEGER NOT NULL, state TEXT NOT NULL,
                  placedCount INTEGER NOT NULL, startedAt REAL NOT NULL, updatedAt REAL NOT NULL, completedAt REAL,
                  PRIMARY KEY(puzzleId, pieceCount, mystery))
                """)
                try db.execute("""
                CREATE TABLE IF NOT EXISTS completions(
                  puzzleId TEXT NOT NULL, pieceCount INTEGER NOT NULL, mystery INTEGER NOT NULL,
                  firstCompletedAt REAL NOT NULL, lastCompletedAt REAL NOT NULL, timesCompleted INTEGER NOT NULL,
                  PRIMARY KEY(puzzleId, pieceCount, mystery))
                """)
                try db.execute("""
                CREATE TABLE IF NOT EXISTS coin_transactions(
                  id INTEGER PRIMARY KEY AUTOINCREMENT, ledgerKey TEXT NOT NULL UNIQUE,
                  amount INTEGER NOT NULL, note TEXT NOT NULL, createdAt REAL NOT NULL)
                """)
                try db.execute("CREATE TABLE IF NOT EXISTS unlocks(collectionId TEXT PRIMARY KEY, cost INTEGER NOT NULL, unlockedAt REAL NOT NULL)")
                try db.execute("CREATE TABLE IF NOT EXISTS daily_puzzles(date TEXT PRIMARY KEY, puzzleId TEXT NOT NULL)")
                try db.execute("CREATE TABLE IF NOT EXISTS catalog_pages(categoryId TEXT NOT NULL, page INTEGER NOT NULL, fetchedAt REAL NOT NULL, PRIMARY KEY(categoryId, page))")
                try db.execute("CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT)")
                try db.execute("PRAGMA user_version = 1")
            }
        }
    }

    private var now: Double { Date().timeIntervalSince1970 }

    // MARK: - Puzzles

    private func puzzle(from r: Row) -> Puzzle {
        Puzzle(id: r["id"]?.text ?? "", title: r["title"]?.text ?? "", category: r["category"]?.text ?? "",
               source: r["source"]?.text ?? "", imageURL: r["imageUrl"]?.text ?? "",
               thumbnailURL: r["thumbnailUrl"]?.text ?? "", author: r["author"]?.text ?? "",
               license: r["license"]?.text ?? "", licenseURL: r["licenseUrl"]?.text ?? "",
               sourceURL: r["sourceUrl"]?.text ?? "", collectionID: r["collectionId"]?.text,
               mysteryEligible: r["mysteryEligible"]?.bool ?? false, sortKey: r["sortKey"]?.int ?? 0)
    }

    func upsertPuzzles(_ items: [Puzzle]) throws {
        try db.transaction {
            for p in items {
                try db.execute("""
                INSERT INTO puzzles(id,title,category,source,imageUrl,thumbnailUrl,author,license,licenseUrl,sourceUrl,collectionId,mysteryEligible,sortKey)
                VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(id) DO UPDATE SET title=excluded.title, category=excluded.category, source=excluded.source,
                  imageUrl=excluded.imageUrl, thumbnailUrl=excluded.thumbnailUrl, author=excluded.author,
                  license=excluded.license, licenseUrl=excluded.licenseUrl, sourceUrl=excluded.sourceUrl,
                  collectionId=excluded.collectionId, mysteryEligible=excluded.mysteryEligible, sortKey=excluded.sortKey
                """, [.text(p.id), .text(p.title), .text(p.category), .text(p.source), .text(p.imageURL),
                      .text(p.thumbnailURL), .text(p.author), .text(p.license), .text(p.licenseURL), .text(p.sourceURL),
                      p.collectionID.map { .text($0) } ?? .null, .int(p.mysteryEligible ? 1 : 0), .int(Int64(p.sortKey))])
            }
        }
    }

    func puzzle(_ id: String) -> Puzzle? {
        (try? db.query("SELECT * FROM puzzles WHERE id = ?", [.text(id)]))?.first.map(puzzle(from:))
    }

    func puzzles(_ ids: [String]) -> [String: Puzzle] {
        guard !ids.isEmpty else { return [:] }
        let marks = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let rows = (try? db.query("SELECT * FROM puzzles WHERE id IN (\(marks))", ids.map { .text($0) })) ?? []
        return Dictionary(rows.map(puzzle(from:)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private let galleryWhere = "source IN ('STARTER','REMOTE') AND mysteryEligible = 0 AND (? IS NULL OR category = ?)"

    /// Free gallery: bundled starters first, then the remote catalog. Mystery pictures are left out.
    func gallery(category: String?, limit: Int) -> [Puzzle] {
        let c: SQLValue = category.map { .text($0) } ?? .null
        return ((try? db.query("""
            SELECT * FROM puzzles WHERE \(galleryWhere)
            ORDER BY CASE source WHEN 'STARTER' THEN 0 ELSE 1 END, category, sortKey LIMIT ?
            """, [c, c, .int(Int64(limit))])) ?? []).map(puzzle(from:))
    }

    func galleryCount(category: String?) -> Int {
        let c: SQLValue = category.map { .text($0) } ?? .null
        return (try? db.scalarInt("SELECT COUNT(*) FROM puzzles WHERE \(galleryWhere)", [c, c])) ?? 0
    }

    func bundledCount() -> Int {
        (try? db.scalarInt("SELECT COUNT(*) FROM puzzles WHERE source IN ('STARTER','MYSTERY','BONUS')")) ?? 0
    }

    func mysteryPuzzles() -> [Puzzle] {
        ((try? db.query("""
            SELECT * FROM puzzles WHERE source = 'MYSTERY' OR (source = 'REMOTE' AND mysteryEligible = 1)
            ORDER BY CASE source WHEN 'MYSTERY' THEN 0 ELSE 1 END, sortKey
            """)) ?? []).map(puzzle(from:))
    }

    func starterPuzzles() -> [Puzzle] {
        ((try? db.query("SELECT * FROM puzzles WHERE source = 'STARTER' ORDER BY category, sortKey")) ?? []).map(puzzle(from:))
    }

    func collectionPuzzles(_ id: String) -> [Puzzle] {
        ((try? db.query("SELECT * FROM puzzles WHERE collectionId = ? ORDER BY sortKey", [.text(id)])) ?? []).map(puzzle(from:))
    }

    // MARK: - Collections & unlocks

    func upsertCollections(_ items: [PuzzleCollection]) throws {
        try db.transaction {
            for c in items {
                try db.execute("""
                INSERT INTO collections(id,title,cost,sortKey) VALUES(?,?,?,?)
                ON CONFLICT(id) DO UPDATE SET title=excluded.title, cost=excluded.cost, sortKey=excluded.sortKey
                """, [.text(c.id), .text(c.title), .int(Int64(c.cost)), .int(Int64(c.sortKey))])
            }
        }
    }

    func collections() -> [PuzzleCollection] {
        ((try? db.query("SELECT * FROM collections ORDER BY sortKey")) ?? []).map {
            PuzzleCollection(id: $0["id"]?.text ?? "", title: $0["title"]?.text ?? "", cost: $0["cost"]?.int ?? 0, sortKey: $0["sortKey"]?.int ?? 0)
        }
    }

    func collection(_ id: String) -> PuzzleCollection? { collections().first { $0.id == id } }

    func unlockedIDs() -> Set<String> {
        Set(((try? db.query("SELECT collectionId FROM unlocks")) ?? []).compactMap { $0["collectionId"]?.text })
    }

    func isLocked(_ p: Puzzle, unlocked: Set<String>) -> Bool {
        guard let c = p.collectionID else { return false }
        return !unlocked.contains(c) && (p.source == PuzzleSource.bonus || p.source == PuzzleSource.remote)
    }

    /// Spends coins on a collection atomically.
    func redeem(_ collectionID: String) -> RedeemResult {
        guard let c = collection(collectionID) else { return .unknownCollection }
        do {
            return try db.transaction {
                if try db.scalarInt("SELECT COUNT(*) FROM unlocks WHERE collectionId = ?", [.text(collectionID)]) > 0 {
                    return .alreadyUnlocked
                }
                if try balanceUnlocked() < c.cost { return .notEnoughCoins }
                try db.execute("INSERT INTO unlocks(collectionId,cost,unlockedAt) VALUES(?,?,?)",
                               [.text(collectionID), .int(Int64(c.cost)), .double(now)])
                // UNIQUE(ledgerKey) makes a duplicate spend throw, rolling the unlock back too.
                try db.execute("INSERT INTO coin_transactions(ledgerKey,amount,note,createdAt) VALUES(?,?,?,?)",
                               [.text(Rewards.unlockKey(collectionID)), .int(Int64(-c.cost)), .text("Unlocked \(c.title)"), .double(now)])
                return .success
            }
        } catch {
            return .alreadyUnlocked
        }
    }

    // MARK: - Coins

    private func balanceUnlocked() throws -> Int {
        try db.scalarInt("SELECT COALESCE(SUM(amount),0) FROM coin_transactions")
    }

    func balance() -> Int { (try? balanceUnlocked()) ?? 0 }

    func transactions() -> [CoinTransaction] {
        ((try? db.query("SELECT * FROM coin_transactions ORDER BY createdAt DESC, id DESC")) ?? []).map {
            CoinTransaction(id: $0["id"]?.int ?? 0, ledgerKey: $0["ledgerKey"]?.text ?? "", amount: $0["amount"]?.int ?? 0,
                            note: $0["note"]?.text ?? "", createdAt: $0["createdAt"]?.double ?? 0)
        }
    }

    // MARK: - Saves & completions

    private func save(from r: Row) -> GameSave {
        GameSave(puzzleID: r["puzzleId"]?.text ?? "", pieceCount: r["pieceCount"]?.int ?? 0, mystery: r["mystery"]?.bool ?? false,
                 state: r["state"]?.text ?? "", placedCount: r["placedCount"]?.int ?? 0, startedAt: r["startedAt"]?.double ?? 0,
                 updatedAt: r["updatedAt"]?.double ?? 0, completedAt: r["completedAt"]?.double)
    }

    func saveGame(puzzleID: String, pieceCount: Int, mystery: Bool, state: String, placed: Int, startedAt: Double) throws {
        try db.execute("""
        INSERT INTO game_saves(puzzleId,pieceCount,mystery,state,placedCount,startedAt,updatedAt,completedAt)
        VALUES(?,?,?,?,?,?,?,NULL)
        ON CONFLICT(puzzleId,pieceCount,mystery) DO UPDATE SET state=excluded.state, placedCount=excluded.placedCount,
          startedAt=excluded.startedAt, updatedAt=excluded.updatedAt, completedAt=NULL
        """, [.text(puzzleID), .int(Int64(pieceCount)), .int(mystery ? 1 : 0), .text(state), .int(Int64(placed)),
              .double(startedAt), .double(now)])
    }

    func loadSave(puzzleID: String, pieceCount: Int, mystery: Bool) -> GameSave? {
        (try? db.query("SELECT * FROM game_saves WHERE puzzleId = ? AND pieceCount = ? AND mystery = ?",
                       [.text(puzzleID), .int(Int64(pieceCount)), .int(mystery ? 1 : 0)]))?.first.map(save(from:))
    }

    func deleteSave(puzzleID: String, pieceCount: Int, mystery: Bool) {
        _ = try? db.execute("DELETE FROM game_saves WHERE puzzleId = ? AND pieceCount = ? AND mystery = ?",
                            [.text(puzzleID), .int(Int64(pieceCount)), .int(mystery ? 1 : 0)])
    }

    func saves(for puzzleID: String) -> [GameSave] {
        ((try? db.query("SELECT * FROM game_saves WHERE puzzleId = ?", [.text(puzzleID)])) ?? []).map(save(from:))
    }

    func inProgress() -> [GameSave] {
        ((try? db.query("SELECT * FROM game_saves WHERE completedAt IS NULL AND placedCount > 0 ORDER BY updatedAt DESC")) ?? []).map(save(from:))
    }

    private func completion(from r: Row) -> Completion {
        Completion(puzzleID: r["puzzleId"]?.text ?? "", pieceCount: r["pieceCount"]?.int ?? 0, mystery: r["mystery"]?.bool ?? false,
                   firstCompletedAt: r["firstCompletedAt"]?.double ?? 0, lastCompletedAt: r["lastCompletedAt"]?.double ?? 0,
                   timesCompleted: r["timesCompleted"]?.int ?? 0)
    }

    func completions() -> [Completion] {
        ((try? db.query("SELECT * FROM completions ORDER BY lastCompletedAt DESC")) ?? []).map(completion(from:))
    }

    func completions(for puzzleID: String) -> [Completion] {
        ((try? db.query("SELECT * FROM completions WHERE puzzleId = ?", [.text(puzzleID)])) ?? []).map(completion(from:))
    }

    /// Marks the game finished, records the completion and grants the reward —
    /// all or nothing. Returns the coins granted now (0 if already rewarded).
    func complete(puzzle: Puzzle, game: JigsawGame, mystery: Bool, startedAt: Double) throws -> CompletionReward {
        let coins = Rewards.coins(pieceCount: game.pieceCount, mystery: mystery)
        let key = Rewards.completionKey(puzzleID: puzzle.id, pieceCount: game.pieceCount, mystery: mystery)
        let t = now
        let earned: Int = try db.transaction {
            let pid: SQLValue = .text(puzzle.id), pc: SQLValue = .int(Int64(game.pieceCount)), m: SQLValue = .int(mystery ? 1 : 0)
            let wasOpen = try db.scalarInt(
                "SELECT COUNT(*) FROM game_saves WHERE puzzleId=? AND pieceCount=? AND mystery=? AND completedAt IS NOT NULL", [pid, pc, m]) == 0
            try db.execute("""
            INSERT INTO game_saves(puzzleId,pieceCount,mystery,state,placedCount,startedAt,updatedAt,completedAt)
            VALUES(?,?,?,?,?,?,?,?)
            ON CONFLICT(puzzleId,pieceCount,mystery) DO UPDATE SET state=excluded.state, placedCount=excluded.placedCount,
              updatedAt=excluded.updatedAt, completedAt=COALESCE(game_saves.completedAt, excluded.completedAt)
            """, [pid, pc, m, .text(game.encode()), .int(Int64(game.placedCount)), .double(startedAt), .double(t), .double(t)])
            try db.execute("""
            INSERT INTO completions(puzzleId,pieceCount,mystery,firstCompletedAt,lastCompletedAt,timesCompleted)
            VALUES(?,?,?,?,?,1)
            ON CONFLICT(puzzleId,pieceCount,mystery) DO UPDATE SET lastCompletedAt=excluded.lastCompletedAt,
              timesCompleted=completions.timesCompleted + \(wasOpen ? 1 : 0)
            """, [pid, pc, m, .double(t), .double(t)])
            let inserted = try db.execute("""
            INSERT OR IGNORE INTO coin_transactions(ledgerKey,amount,note,createdAt) VALUES(?,?,?,?)
            """, [.text(key), .int(Int64(coins)),
                  .text("Finished \(puzzle.title) (\(game.pieceCount) pieces\(mystery ? ", mystery" : ""))"), .double(t)])
            return inserted == 1 ? coins : 0
        }
        return CompletionReward(coinsEarned: earned, coinsPossible: coins)
    }

    // MARK: - Favourites

    func setFavorite(_ id: String, _ on: Bool) {
        if on { _ = try? db.execute("INSERT OR REPLACE INTO favorites(puzzleId, addedAt) VALUES(?,?)", [.text(id), .double(now)]) }
        else { _ = try? db.execute("DELETE FROM favorites WHERE puzzleId = ?", [.text(id)]) }
    }

    func favoriteIDs() -> Set<String> {
        Set(((try? db.query("SELECT puzzleId FROM favorites")) ?? []).compactMap { $0["puzzleId"]?.text })
    }

    func favoritePuzzles() -> [Puzzle] {
        ((try? db.query("SELECT p.* FROM puzzles p JOIN favorites f ON f.puzzleId = p.id ORDER BY f.addedAt DESC")) ?? []).map(puzzle(from:))
    }

    // MARK: - Downloads

    func upsertDownload(_ d: DownloadRecord) {
        _ = try? db.execute("""
        INSERT OR REPLACE INTO downloads(puzzleId,status,fileName,bytes,updatedAt,error) VALUES(?,?,?,?,?,?)
        """, [.text(d.puzzleID), .text(d.status.rawValue), d.fileName.map { .text($0) } ?? .null, .int(Int64(d.bytes)),
              .double(d.updatedAt), d.error.map { .text($0) } ?? .null])
    }

    private func download(from r: Row) -> DownloadRecord {
        DownloadRecord(puzzleID: r["puzzleId"]?.text ?? "", status: DownloadStatus(rawValue: r["status"]?.text ?? "") ?? .failed,
                       fileName: r["fileName"]?.text, bytes: r["bytes"]?.int ?? 0, updatedAt: r["updatedAt"]?.double ?? 0,
                       error: r["error"]?.text)
    }

    func download(_ id: String) -> DownloadRecord? {
        (try? db.query("SELECT * FROM downloads WHERE puzzleId = ?", [.text(id)]))?.first.map(download(from:))
    }

    func downloads() -> [DownloadRecord] {
        ((try? db.query("SELECT * FROM downloads ORDER BY updatedAt DESC")) ?? []).map(download(from:))
    }

    func deleteDownload(_ id: String) {
        _ = try? db.execute("DELETE FROM downloads WHERE puzzleId = ?", [.text(id)])
    }

    // MARK: - Daily, paging, meta

    func upsertDaily(_ days: [String: String]) throws {
        try db.transaction {
            for (d, id) in days {
                try db.execute("INSERT OR REPLACE INTO daily_puzzles(date, puzzleId) VALUES(?,?)", [.text(d), .text(id)])
            }
        }
    }

    func dailyPuzzleID(_ date: String) -> String? {
        (try? db.query("SELECT puzzleId FROM daily_puzzles WHERE date = ?", [.text(date)]))?.first?["puzzleId"]?.text
    }

    func markPage(_ categoryID: String, _ page: Int) {
        _ = try? db.execute("INSERT OR REPLACE INTO catalog_pages(categoryId,page,fetchedAt) VALUES(?,?,?)",
                            [.text(categoryID), .int(Int64(page)), .double(now)])
    }

    func highestPage(_ categoryID: String) -> Int {
        (try? db.scalarInt("SELECT COALESCE(MAX(page),0) FROM catalog_pages WHERE categoryId = ?", [.text(categoryID)])) ?? 0
    }

    func clearPages() { _ = try? db.execute("DELETE FROM catalog_pages") }

    func meta(_ key: String) -> String? {
        (try? db.query("SELECT value FROM meta WHERE key = ?", [.text(key)]))?.first?["value"]?.text
    }

    func setMeta(_ key: String, _ value: String?) {
        if let v = value { _ = try? db.execute("INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)", [.text(key), .text(v)]) }
        else { _ = try? db.execute("DELETE FROM meta WHERE key = ?", [.text(key)]) }
    }
}
