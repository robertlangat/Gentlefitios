import Foundation

// Wire format "gentlefit-catalog/1" — same as the Android app; see docs/CATALOG_FORMAT.md.

struct CatalogIndex: Codable {
    let format: String
    let catalogVersion: String
    var generatedAt: String?
    let totalCount: Int
    var pageSize: Int?
    let categories: [CatalogCategory]
    var daily: String?
    var collections: [CatalogCollection]?
}

struct CatalogCategory: Codable {
    let id: String
    let name: String
    let count: Int
    let pageCount: Int
    let pagePath: String
}

struct CatalogCollection: Codable {
    let id: String
    let title: String
    let cost: Int
}

struct CatalogPage: Codable {
    let category: String
    let page: Int
    let pageCount: Int
    let items: [CatalogItem]
}

struct CatalogItem: Codable {
    let id: String
    let title: String
    let category: String
    let imageUrl: String
    var thumbnailUrl: String?
    let author: String
    let license: String
    var licenseUrl: String?
    var sourceUrl: String?
    var mysteryEligible: Bool?
    var collectionId: String?
}

struct DailySchedule: Codable {
    let days: [String: String]
    var items: [CatalogItem]?
}

struct BundledManifest: Codable {
    struct Item: Codable {
        let id: String, title: String, category: String, asset: String, kind: String
        let author: String, license: String, licenseUrl: String, source: String
        var sourceDetail: String?
        var collectionId: String?
    }
    struct Collection: Codable { let id: String, title: String, cost: Int, puzzleIds: [String] }
    let version: Int
    let puzzles: [Item]
    let collections: [Collection]
}

protocol CatalogSource: Sendable {
    var description: String { get }
    var isSample: Bool { get }
    func fetch(_ relativePath: String) async throws -> Data
    func resolve(_ relativePath: String) -> String
}

/// The sample catalog bundled with the app — works with no server at all.
struct BundleCatalogSource: CatalogSource {
    let description = "Built-in sample catalog (no server configured)"
    let isSample = true
    func fetch(_ relativePath: String) async throws -> Data {
        guard let base = Bundle.main.url(forResource: "SampleCatalog", withExtension: nil) else {
            throw URLError(.fileDoesNotExist)
        }
        return try Data(contentsOf: base.appendingPathComponent(relativePath))
    }
    func resolve(_ relativePath: String) -> String { "asset:///SampleCatalog/\(relativePath)" }
}

/// A static catalog on any HTTPS host.
struct HTTPCatalogSource: CatalogSource {
    let base: URL
    var description: String { base.absoluteString }
    let isSample = false
    func fetch(_ relativePath: String) async throws -> Data {
        var req = URLRequest(url: URL(string: resolve(relativePath))!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("GentleFitJigsaw/1 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
    func resolve(_ relativePath: String) -> String {
        if relativePath.hasPrefix("http://") || relativePath.hasPrefix("https://") { return relativePath }
        return URL(string: relativePath, relativeTo: base)?.absoluteString ?? relativePath
    }
}

struct DailyPuzzle: Equatable {
    let date: String
    let puzzle: Puzzle
    /// False when today's scheduled puzzle isn't available and an offline pick is shown.
    let fresh: Bool
}

struct CatalogMeta: Equatable {
    var version: String?
    var remoteTotal: Int = 0
    var lastSuccessAt: Double = 0
    var lastAttemptAt: Double = 0
    var lastError: String?
}

actor CatalogRepository {
    private let store: Store
    let source: CatalogSource

    init(store: Store, source: CatalogSource) {
        self.store = store
        self.source = source
    }

    static func makeSource() -> CatalogSource {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "GFCatalogBaseURL") as? String ?? "").trimmingCharacters(in: .whitespaces)
        if let url = URL(string: raw.hasSuffix("/") ? raw : raw + "/"), !raw.isEmpty, url.scheme == "https" {
            return HTTPCatalogSource(base: url)
        }
        return BundleCatalogSource()
    }

    nonisolated func meta() -> CatalogMeta {
        CatalogMeta(version: store.meta("catalogVersion"),
                    remoteTotal: Int(store.meta("remoteTotal") ?? "") ?? 0,
                    lastSuccessAt: Double(store.meta("lastSuccessAt") ?? "") ?? 0,
                    lastAttemptAt: Double(store.meta("lastAttemptAt") ?? "") ?? 0,
                    lastError: store.meta("lastError"))
    }

    /// Loads the bundled manifest into the database. Safe on every launch.
    func seedBundled() throws {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Puzzles") else { return }
        let m = try JSONDecoder().decode(BundledManifest.self, from: Data(contentsOf: url))
        let puzzles = m.puzzles.enumerated().map { i, p in
            Puzzle(id: p.id, title: p.title, category: p.category,
                   source: p.kind == "mystery" ? PuzzleSource.mystery : p.kind == "bonus" ? PuzzleSource.bonus : PuzzleSource.starter,
                   imageURL: "asset:///Puzzles/\((p.asset as NSString).lastPathComponent)",
                   thumbnailURL: "asset:///Puzzles/\((p.asset as NSString).lastPathComponent)",
                   author: p.author, license: p.license, licenseURL: p.licenseUrl,
                   sourceURL: p.source + (p.sourceDetail.map { " — \($0)" } ?? ""),
                   collectionID: p.collectionId, mysteryEligible: false, sortKey: i)
        }
        try store.upsertPuzzles(puzzles)
        try store.upsertCollections(m.collections.enumerated().map { PuzzleCollection(id: $1.id, title: $1.title, cost: $1.cost, sortKey: $0) })
    }

    /// Fetches the index, the daily schedule and page 1 of each category. On
    /// failure the last good copy stays and the error is recorded for the UI.
    @discardableResult
    func refresh() async -> Bool {
        let now = Date().timeIntervalSince1970
        store.setMeta("lastAttemptAt", String(now))
        do {
            let indexData = try await source.fetch("index.json")
            let index = try JSONDecoder().decode(CatalogIndex.self, from: indexData)
            guard index.format.hasPrefix("gentlefit-catalog/1") else { throw URLError(.cannotParseResponse) }
            if store.meta("catalogVersion") != index.catalogVersion { store.clearPages() }
            if let cols = index.collections, !cols.isEmpty {
                try store.upsertCollections(cols.enumerated().map { PuzzleCollection(id: $1.id, title: $1.title, cost: $1.cost, sortKey: 100 + $0) })
            }
            if let path = index.daily {
                let schedule = try JSONDecoder().decode(DailySchedule.self, from: try await source.fetch(path))
                let missing = (schedule.items ?? []).filter { store.puzzle($0.id) == nil }
                try store.upsertPuzzles(missing.map { entity($0, fallbackCategory: $0.category, sortKey: Int(Int32.max)) })
                try store.upsertDaily(schedule.days)
            }
            for cat in index.categories where cat.pageCount > 0 && store.highestPage(cat.id) == 0 {
                try await loadPage(index, cat, 1)
            }
            store.setMeta("catalogVersion", index.catalogVersion)
            store.setMeta("remoteTotal", String(index.totalCount))
            store.setMeta("indexJSON", String(data: indexData, encoding: .utf8))
            store.setMeta("lastSuccessAt", String(now))
            store.setMeta("lastError", nil)
            return true
        } catch {
            store.setMeta("lastError", error.localizedDescription)
            return false
        }
    }

    private func cachedIndex() -> CatalogIndex? {
        guard let json = store.meta("indexJSON"), let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CatalogIndex.self, from: data)
    }

    /// Loads the next page for a category (or all categories). True if anything was added.
    func loadMore(category: String?) async -> Bool {
        guard let index = cachedIndex() else { return false }
        var loaded = false
        for cat in index.categories where category == nil || cat.name == category {
            let next = store.highestPage(cat.id) + 1
            guard next <= cat.pageCount else { continue }
            do {
                try await loadPage(index, cat, next)
                loaded = true
            } catch {
                store.setMeta("lastError", error.localizedDescription)
                store.setMeta("lastAttemptAt", String(Date().timeIntervalSince1970))
            }
        }
        return loaded
    }

    private func loadPage(_ index: CatalogIndex, _ cat: CatalogCategory, _ page: Int) async throws {
        let path = cat.pagePath.replacingOccurrences(of: "{page}", with: String(page))
        let p = try JSONDecoder().decode(CatalogPage.self, from: try await source.fetch(path))
        let size = index.pageSize ?? 24
        try store.upsertPuzzles(p.items.enumerated().map { i, item in
            entity(item, fallbackCategory: cat.name, sortKey: (page - 1) * size + i)
        })
        store.markPage(cat.id, page)
    }

    private func entity(_ item: CatalogItem, fallbackCategory: String, sortKey: Int) -> Puzzle {
        func resolve(_ u: String) -> String { u.contains("://") ? u : source.resolve(u) }
        return Puzzle(id: item.id, title: item.title,
                      category: galleryCategories.first { $0.caseInsensitiveCompare(item.category) == .orderedSame } ?? fallbackCategory,
                      source: PuzzleSource.remote, imageURL: resolve(item.imageUrl),
                      thumbnailURL: resolve(item.thumbnailUrl ?? item.imageUrl), author: item.author,
                      license: item.license, licenseURL: item.licenseUrl ?? "", sourceURL: item.sourceUrl ?? "",
                      collectionID: item.collectionId, mysteryEligible: item.mysteryEligible ?? false, sortKey: sortKey)
    }

    /// Today's free puzzle, by the device's local calendar date.
    nonisolated func daily(for date: Date = Date()) -> DailyPuzzle? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        let key = f.string(from: date)
        if let id = store.dailyPuzzleID(key), let p = store.puzzle(id) { return DailyPuzzle(date: key, puzzle: p, fresh: true) }
        let starters = store.starterPuzzles()
        guard !starters.isEmpty else { return nil }
        let day = Int(floor(date.timeIntervalSince1970 / 86_400 + Double(TimeZone.current.secondsFromGMT(for: date)) / 86_400))
        let idx = ((day % starters.count) + starters.count) % starters.count
        return DailyPuzzle(date: key, puzzle: starters[idx], fresh: false)
    }
}
