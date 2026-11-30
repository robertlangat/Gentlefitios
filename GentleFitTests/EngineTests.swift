import XCTest
@testable import GentleFit

final class EngineTests: XCTestCase {

    private func checkLayout(_ pieces: Int) {
        let n = Difficulty.grid(for: pieces)
        let layout = PuzzleLayout(rows: n, cols: n, seed: 1234)
        XCTAssertEqual(layout.pieceCount, pieces)
        var edges = 0
        for id in 0..<layout.pieceCount {
            let s = layout.sides(id), r = layout.row(of: id), c = layout.col(of: id)
            XCTAssertEqual(r == 0, s.top == 0)
            XCTAssertEqual(c == 0, s.left == 0)
            XCTAssertEqual(r == n - 1, s.bottom == 0)
            XCTAssertEqual(c == n - 1, s.right == 0)
            if s.isEdge { edges += 1 }
            if c < n - 1 { XCTAssertEqual(-s.right, layout.sides(layout.id(row: r, col: c + 1)).left) }
            if r < n - 1 { XCTAssertEqual(-s.bottom, layout.sides(layout.id(row: r + 1, col: c)).top) }
            let ops = layout.outline(id)
            XCTAssertEqual(ops.last, .close)
            let pts = ops.compactMap { $0.endPoint }
            XCTAssertEqual(pts.last!.0, 0, accuracy: 1e-5)
            XCTAssertEqual(pts.last!.1, 0, accuracy: 1e-5)
            for p in pts {
                XCTAssert(p.0 >= -PuzzleLayout.tabReach && p.0 <= 1 + PuzzleLayout.tabReach)
                XCTAssert(p.1 >= -PuzzleLayout.tabReach && p.1 <= 1 + PuzzleLayout.tabReach)
            }
        }
        XCTAssertEqual(edges, 4 * n - 4)
    }

    func testGenerates36() { checkLayout(36) }
    func testGenerates400() { checkLayout(400) }
    func testAllSizes() { Difficulty.pieceCounts.forEach(checkLayout) }

    func testSharedEdgesMatchExactly() {
        let layout = PuzzleLayout(rows: 6, cols: 6, seed: 99)
        let a = layout.id(row: 2, col: 2), b = layout.id(row: 2, col: 3)
        func edgeKeys(_ id: Int, dx: Float, dy: Float) -> Set<String> {
            var keys = Set<String>()
            for op in layout.outline(id) {
                guard let p = op.endPoint else { continue }
                let x: Float = p.0 + dx
                let y: Float = p.1 + dy
                if abs(x - 3) < 0.31 && y >= 2 && y <= 3 {
                    let kx = Int((x * 10_000).rounded())
                    let ky = Int((y * 10_000).rounded())
                    keys.insert("\(kx),\(ky)")
                }
            }
            return keys
        }
        let right = edgeKeys(a, dx: 2, dy: 2)
        let left = edgeKeys(b, dx: 3, dy: 2)
        XCTAssertEqual(right, left)
    }

    func testSameSeedSameCutAndShuffle() {
        let a = PuzzleLayout(rows: 10, cols: 10, seed: 42), b = PuzzleLayout(rows: 10, cols: 10, seed: 42)
        for id in 0..<100 { XCTAssertEqual(a.outline(id), b.outline(id)) }
        XCTAssertEqual(JigsawGame.initialShuffle(pieceCount: 100, seed: 42), JigsawGame.initialShuffle(pieceCount: 100, seed: 42))
        XCTAssertNotEqual(JigsawGame.initialShuffle(pieceCount: 100, seed: 42), JigsawGame.initialShuffle(pieceCount: 100, seed: 43))
        let order = JigsawGame.initialShuffle(pieceCount: 400, seed: 7)
        XCTAssertEqual(Set(order), Set(0..<400))
        XCTAssertNotEqual(order, Array(0..<400))
    }

    private func solveByDragging(_ pieces: Int) {
        let g = JigsawGame.newGame(pieceCount: pieces, seed: 2024)
        for id in g.trayPieces() {
            let r = Float(g.layout.row(of: id)), c = Float(g.layout.col(of: id))
            XCTAssertEqual(g.drop(id, x: c + 0.2, y: r - 0.25), .placed)
        }
        XCTAssertNil(g.validationError())
        XCTAssertTrue(g.isComplete)
        XCTAssertEqual(g.placedCount, pieces)
    }

    func testCompletes36() { solveByDragging(36) }
    func testCompletes400() { solveByDragging(400) }

    func testInvalidDropStaysLooseAndRecoverable() {
        let g = JigsawGame.newGame(pieceCount: 36, seed: 1)
        let id = g.trayPieces()[0]
        let r = g.layout.row(of: id), c = g.layout.col(of: id)
        XCTAssertEqual(g.drop(id, x: Float((c + 3) % 6), y: Float((r + 3) % 6)), .loose)
        XCTAssertEqual(g.locationOf(id), .board)
        XCTAssertEqual(g.drop(id, x: 999, y: -999), .loose)
        XCTAssert(g.x(id) <= g.boardMaxX && g.y(id) >= g.boardMinY)
        XCTAssertNil(g.validationError())
        g.returnToTray(id)
        XCTAssertEqual(g.trayPieces().first, id)
    }

    func testSnapBoundaryAndLocking() {
        let g = JigsawGame.newGame(pieceCount: 64, seed: 5)
        let id = g.trayPieces()[0]
        let r = Float(g.layout.row(of: id)), c = Float(g.layout.col(of: id))
        XCTAssertEqual(g.drop(id, x: c + JigsawGame.defaultSnapTolerance + 0.05, y: r), .loose)
        XCTAssertEqual(g.drop(id, x: c + JigsawGame.defaultSnapTolerance - 0.05, y: r), .placed)
        XCTAssertEqual(g.drop(id, x: 0, y: 0), .ignored)
        XCTAssertFalse(g.tryPlace(id, row: 0, col: 0))
    }

    func testTapToPlace() {
        let g = JigsawGame.newGame(pieceCount: 36, seed: 8)
        let id = g.trayPieces()[0]
        let r = g.layout.row(of: id), c = g.layout.col(of: id)
        XCTAssertFalse(g.tryPlace(id, row: (r + 1) % 6, col: c))
        XCTAssertTrue(g.tryPlace(id, row: r, col: c))
    }

    func testUndoAndHint() {
        let g = JigsawGame.newGame(pieceCount: 36, seed: 9)
        let a = g.trayPieces()[3]
        g.drop(a, x: Float(g.layout.col(of: a)), y: Float(g.layout.row(of: a)))
        XCTAssertEqual(g.undo(), a)
        XCTAssertEqual(g.trayPieces().firstIndex(of: a), 3)
        let first = g.hint()!
        let second = g.hint()!
        let dr = abs(g.layout.row(of: first) - g.layout.row(of: second))
        let dc = abs(g.layout.col(of: first) - g.layout.col(of: second))
        XCTAssertEqual(dr + dc, 1)
        while !g.isComplete { XCTAssertNotNil(g.hint()) }
        XCTAssertNil(g.hint())
        XCTAssertNil(g.validationError())
    }

    func testEdgeFilter() {
        let g = JigsawGame.newGame(pieceCount: 400, seed: 12)
        XCTAssertEqual(g.trayPieces(edgesOnly: true).count, 76)
    }

    func testSaveRoundTrip400AndDamagedSave() {
        let g = JigsawGame.newGame(pieceCount: 400, seed: 78)
        let ids = g.trayPieces()
        ids.prefix(130).forEach { g.drop($0, x: Float(g.layout.col(of: $0)), y: Float(g.layout.row(of: $0))) }
        ids.dropFirst(130).prefix(5).enumerated().forEach { i, id in g.drop(id, x: -1.2, y: Float(i) * 1.1) }
        g.hint()
        let restored = JigsawGame.decode(g.encode())!
        XCTAssertNil(restored.validationError())
        XCTAssertEqual(restored.encode(), g.encode())
        XCTAssertEqual(restored.trayPieces(), g.trayPieces())

        var parts = g.encode().components(separatedBy: "|")
        parts[6] = parts[6].components(separatedBy: ",").dropFirst(4).joined(separator: ",")
        parts[7] += ",9999:1:1"
        let damaged = JigsawGame.decode(parts.joined(separator: "|"))!
        XCTAssertNil(damaged.validationError())
        XCTAssertEqual(damaged.trayPieces().count + damaged.loosePieces().count + damaged.placedCount, 400)
    }

    func testFreshSaveKeepsOriginalShuffle() {
        let g = JigsawGame.newGame(pieceCount: 144, seed: 5)
        XCTAssertEqual(JigsawGame.decode(g.encode())!.trayPieces(), JigsawGame.initialShuffle(pieceCount: 144, seed: 5))
    }
}
