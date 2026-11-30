import XCTest
@testable import GentleFit

final class StoreTests: XCTestCase {
    private var store: Store!
    private var path: String!

    private let puzzle = Puzzle(id: "p1", title: "Test", category: "Flowers", source: PuzzleSource.starter,
                                imageURL: "asset:///Puzzles/flowers-meadow.jpg", thumbnailURL: "asset:///Puzzles/flowers-meadow.jpg",
                                author: "a", license: "CC0-1.0", licenseURL: "", sourceURL: "", collectionID: nil,
                                mysteryEligible: false, sortKey: 0)

    override func setUpWithError() throws {
        path = NSTemporaryDirectory() + "gf-test-\(UUID().uuidString).sqlite"
        store = try Store(path: path)
        try store.upsertPuzzles([puzzle])
    }

    override func tearDown() {
        store = nil
        try? FileManager.default.removeItem(atPath: path)
    }

    private func solved(_ pieces: Int, seed: Int64 = 1) -> JigsawGame {
        let g = JigsawGame.newGame(pieceCount: pieces, seed: seed)
        while !g.isComplete { g.hint() }
        return g
    }

    func testRewardGrantedOncePerPuzzleSizeAndMode() throws {
        XCTAssertEqual(try store.complete(puzzle: puzzle, game: solved(36), mystery: false, startedAt: 0).coinsEarned, 10)
        // Replay / reopen / retry after interruption: no more coins.
        let again = try store.complete(puzzle: puzzle, game: solved(36, seed: 2), mystery: false, startedAt: 0)
        XCTAssertEqual(again.coinsEarned, 0)
        XCTAssertTrue(again.alreadyRewarded)
        XCTAssertEqual(store.balance(), 10)
        XCTAssertEqual(try store.complete(puzzle: puzzle, game: solved(400), mystery: false, startedAt: 0).coinsEarned, 80)
        XCTAssertEqual(try store.complete(puzzle: puzzle, game: solved(36), mystery: true, startedAt: 0).coinsEarned, 15)
        XCTAssertEqual(store.balance(), 105)
        XCTAssertNotNil(store.loadSave(puzzleID: "p1", pieceCount: 36, mystery: false)?.completedAt)
        XCTAssertEqual(store.completions(for: "p1").count, 3)
    }

    func testRewardSurvivesReopeningTheDatabase() throws {
        _ = try store.complete(puzzle: puzzle, game: solved(64), mystery: false, startedAt: 0)
        store = nil
        store = try Store(path: path)
        XCTAssertEqual(store.balance(), 15)
        XCTAssertEqual(try store.complete(puzzle: puzzle, game: solved(64), mystery: false, startedAt: 0).coinsEarned, 0)
        XCTAssertEqual(store.balance(), 15)
    }

    func testSaveRestoresExactBoardAndSizesAreSeparate() throws {
        let g = JigsawGame.newGame(pieceCount: 100, seed: 9)
        g.trayPieces().prefix(7).forEach { g.drop($0, x: Float(g.layout.col(of: $0)), y: Float(g.layout.row(of: $0))) }
        try store.saveGame(puzzleID: "p1", pieceCount: 100, mystery: false, state: g.encode(), placed: g.placedCount, startedAt: 5)
        let s = store.loadSave(puzzleID: "p1", pieceCount: 100, mystery: false)!
        XCTAssertEqual(JigsawGame.decode(s.state)!.encode(), g.encode())
        XCTAssertEqual(s.startedAt, 5)
        XCTAssertNil(store.loadSave(puzzleID: "p1", pieceCount: 36, mystery: false))
        XCTAssertEqual(store.inProgress().count, 1)
    }

    func testRedemptionIsAtomicAndPersistent() throws {
        try store.upsertCollections([PuzzleCollection(id: "c1", title: "Bonus", cost: 25, sortKey: 0)])
        XCTAssertEqual(store.redeem("c1"), .notEnoughCoins)
        XCTAssertTrue(store.unlockedIDs().isEmpty)
        _ = try store.complete(puzzle: puzzle, game: solved(64), mystery: false, startedAt: 0)
        _ = try store.complete(puzzle: puzzle, game: solved(36), mystery: false, startedAt: 0)
        XCTAssertEqual(store.balance(), 25)
        XCTAssertEqual(store.redeem("c1"), .success)
        XCTAssertEqual(store.balance(), 0)
        XCTAssertEqual(store.redeem("c1"), .alreadyUnlocked)
        XCTAssertEqual(store.balance(), 0)
        XCTAssertEqual(store.redeem("nope"), .unknownCollection)
        store = nil
        store = try Store(path: path)
        XCTAssertEqual(store.unlockedIDs(), ["c1"])
    }

    func testBonusLocking() {
        var bonus = puzzle
        bonus.source = PuzzleSource.bonus
        bonus.collectionID = "c1"
        XCTAssertTrue(store.isLocked(bonus, unlocked: []))
        XCTAssertFalse(store.isLocked(bonus, unlocked: ["c1"]))
        XCTAssertFalse(store.isLocked(puzzle, unlocked: []))
    }
}

final class CatalogTests: XCTestCase {
    func testBundledManifestAndSampleCatalog() throws {
        let manifestURL = try XCTUnwrap(Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Puzzles"))
        let m = try JSONDecoder().decode(BundledManifest.self, from: Data(contentsOf: manifestURL))
        for cat in galleryCategories { XCTAssertTrue(m.puzzles.contains { $0.kind == "starter" && $0.category == cat }, cat) }
        for p in m.puzzles {
            let file = (p.asset as NSString).lastPathComponent
            XCTAssertNotNil(Bundle.main.url(forResource: (file as NSString).deletingPathExtension, withExtension: "jpg", subdirectory: "Puzzles"), p.id)
            XCTAssertFalse(p.license.isEmpty)
        }

        let base = try XCTUnwrap(Bundle.main.url(forResource: "SampleCatalog", withExtension: nil))
        let index = try JSONDecoder().decode(CatalogIndex.self, from: Data(contentsOf: base.appendingPathComponent("index.json")))
        var total = 0
        var ids = Set<String>()
        for cat in index.categories {
            for page in 1...cat.pageCount {
                let url = base.appendingPathComponent(cat.pagePath.replacingOccurrences(of: "{page}", with: "\(page)"))
                let p = try JSONDecoder().decode(CatalogPage.self, from: Data(contentsOf: url))
                p.items.forEach { XCTAssertTrue(ids.insert($0.id).inserted) }
                total += p.items.count
            }
        }
        XCTAssertEqual(total, index.totalCount)
        let daily = try JSONDecoder().decode(DailySchedule.self, from: Data(contentsOf: base.appendingPathComponent(index.daily!)))
        daily.days.values.forEach { XCTAssertTrue(ids.contains($0)) }
    }

    func testProceduralImagesRender() {
        XCTAssertNotNil(ProceduralImages.render("gen://bloom/42", size: 128))
        XCTAssertNotNil(ProceduralImages.render("gen://confetti/7", size: 128))
    }

    func testPlacedLayerRenders() {
        let g = JigsawGame.newGame(pieceCount: 36, seed: 3)
        g.hint(); g.hint()
        let img = ProceduralImages.render("gen://mosaic/1", size: 300)!
        let gr = PieceGraphics(layout: g.layout, image: img)
        XCTAssertNotNil(gr.renderPlaced(g.placedPieces(), seams: true))
        XCTAssertEqual(gr.paths.count, 36)
    }
}
