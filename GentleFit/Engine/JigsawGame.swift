import Foundation

enum PieceLocation: Equatable { case tray, board, placed }

enum DropResult: Equatable { case placed, loose, ignored }

/// Mutable model of one saved game, in cell units. A loose piece's (x, y)
/// is the top-left of its cell box on the board. Every piece is always in
/// exactly one of: the tray, the loose list, or placed.
final class JigsawGame {
    static let format = "GFJ1"
    static let maxUndo = 30
    static let defaultSnapTolerance: Float = 0.42
    private static let shuffleSalt: UInt64 = 0x5DEE_CE66D

    let layout: PuzzleLayout
    private var location: [PieceLocation]
    private var xs: [Float]
    private var ys: [Float]
    private var tray: [Int]
    private var loose: [Int]
    private(set) var hintsUsed: Int
    private(set) var moves: Int
    private(set) var placedCount: Int
    private(set) var revision: Int = 0
    var snapTolerance: Float = JigsawGame.defaultSnapTolerance

    private struct UndoEntry {
        let id: Int
        let prevLocation: PieceLocation
        let prevX: Float, prevY: Float
        let prevTrayIndex: Int, prevLooseIndex: Int
    }
    private var undoStack: [UndoEntry] = []

    var rows: Int { layout.rows }
    var cols: Int { layout.cols }
    var pieceCount: Int { layout.pieceCount }
    var isComplete: Bool { placedCount == pieceCount }
    var canUndo: Bool { !undoStack.isEmpty }

    /// Extra space around the picture where loose pieces may rest.
    var margin: Float { max(1.5, Float(cols) * 0.2) }
    var boardMinX: Float { -margin }
    var boardMinY: Float { -margin }
    var boardMaxX: Float { Float(cols) + margin - 1 }
    var boardMaxY: Float { Float(rows) + margin - 1 }

    private init(layout: PuzzleLayout, location: [PieceLocation], xs: [Float], ys: [Float],
                 tray: [Int], loose: [Int], hintsUsed: Int, moves: Int) {
        self.layout = layout
        self.location = location
        self.xs = xs
        self.ys = ys
        self.tray = tray
        self.loose = loose
        self.hintsUsed = hintsUsed
        self.moves = moves
        self.placedCount = location.filter { $0 == .placed }.count
    }

    static func newGame(pieceCount: Int, seed: Int64) -> JigsawGame {
        let n = Difficulty.grid(for: pieceCount)
        let layout = PuzzleLayout(rows: n, cols: n, seed: seed)
        var order = Array(0..<layout.pieceCount)
        var rng = SeededRandom(seed: UInt64(bitPattern: seed) ^ shuffleSalt)
        order.shuffle(using: &rng)
        return JigsawGame(layout: layout,
                          location: Array(repeating: .tray, count: layout.pieceCount),
                          xs: Array(repeating: 0, count: layout.pieceCount),
                          ys: Array(repeating: 0, count: layout.pieceCount),
                          tray: order, loose: [], hintsUsed: 0, moves: 0)
    }

    static func initialShuffle(pieceCount: Int, seed: Int64) -> [Int] {
        newGame(pieceCount: pieceCount, seed: seed).trayPieces()
    }

    // MARK: - Queries

    func locationOf(_ id: Int) -> PieceLocation { location[id] }
    func x(_ id: Int) -> Float { xs[id] }
    func y(_ id: Int) -> Float { ys[id] }
    func isPlaced(_ id: Int) -> Bool { location[id] == .placed }

    func trayPieces(edgesOnly: Bool = false) -> [Int] {
        edgesOnly ? tray.filter { layout.isEdgePiece($0) } : tray
    }
    func loosePieces() -> [Int] { loose }
    func placedPieces() -> [Int] { (0..<pieceCount).filter { location[$0] == .placed } }

    // MARK: - Moves

    /// Drop a piece with its cell's top-left at (x, y). Snaps and locks when
    /// close to home; otherwise rests loose, clamped so it stays reachable.
    @discardableResult
    func drop(_ id: Int, x: Float, y: Float) -> DropResult {
        if location[id] == .placed { return .ignored }
        moves += 1
        let hx = Float(layout.col(of: id)), hy = Float(layout.row(of: id))
        if hypotf(x - hx, y - hy) <= snapTolerance {
            place(id)
            return .placed
        }
        detach(id)
        location[id] = .board
        xs[id] = min(max(x, boardMinX), boardMaxX)
        ys[id] = min(max(y, boardMinY), boardMaxY)
        loose.append(id)
        changed()
        return .loose
    }

    /// Tap-to-place: only the correct cell accepts the piece.
    @discardableResult
    func tryPlace(_ id: Int, row: Int, col: Int) -> Bool {
        if location[id] == .placed { return false }
        moves += 1
        if layout.row(of: id) == row && layout.col(of: id) == col {
            place(id)
            return true
        }
        changed()
        return false
    }

    func returnToTray(_ id: Int) {
        guard location[id] == .board else { return }
        detach(id)
        location[id] = .tray
        tray.insert(id, at: 0)
        changed()
    }

    @discardableResult
    func returnAllLooseToTray() -> Int {
        let ids = loose
        for id in ids.reversed() { returnToTray(id) }
        return ids.count
    }

    func bringToFront(_ id: Int) {
        guard location[id] == .board, loose.last != id, let i = loose.firstIndex(of: id) else { return }
        loose.remove(at: i)
        loose.append(id)
        changed()
    }

    @discardableResult
    func undo() -> Int? {
        guard let e = undoStack.popLast(), location[e.id] == .placed else { return nil }
        location[e.id] = e.prevLocation
        placedCount -= 1
        switch e.prevLocation {
        case .tray: tray.insert(e.id, at: min(max(e.prevTrayIndex, 0), tray.count))
        case .board:
            xs[e.id] = e.prevX
            ys[e.id] = e.prevY
            loose.insert(e.id, at: min(max(e.prevLooseIndex, 0), loose.count))
        case .placed: break
        }
        changed()
        return e.id
    }

    /// Places one unsolved piece: the held one, else a neighbour of placed
    /// pieces, else a border piece, else any. Works offline.
    @discardableResult
    func hint(preferred: Int? = nil) -> Int? {
        guard !isComplete, let pick = chooseHintPiece(preferred: preferred) else { return nil }
        hintsUsed += 1
        place(pick)
        return pick
    }

    func chooseHintPiece(preferred: Int? = nil) -> Int? {
        if let p = preferred, p >= 0, p < pieceCount, !isPlaced(p) { return p }
        let candidates = (0..<pieceCount).filter { !isPlaced($0) }
        if let n = candidates.first(where: hasPlacedNeighbour) { return n }
        if let e = candidates.first(where: layout.isEdgePiece) { return e }
        return candidates.first
    }

    private func hasPlacedNeighbour(_ id: Int) -> Bool {
        let r = layout.row(of: id), c = layout.col(of: id)
        return (r > 0 && isPlaced(layout.id(row: r - 1, col: c))) ||
            (r < rows - 1 && isPlaced(layout.id(row: r + 1, col: c))) ||
            (c > 0 && isPlaced(layout.id(row: r, col: c - 1))) ||
            (c < cols - 1 && isPlaced(layout.id(row: r, col: c + 1)))
    }

    /// Topmost loose piece under a board point (generous for big fingers).
    func hitTestLoose(x bx: Float, y by: Float, slop: Float = 0.15) -> Int? {
        for id in loose.reversed() where
            bx >= xs[id] - slop && bx <= xs[id] + 1 + slop && by >= ys[id] - slop && by <= ys[id] + 1 + slop {
            return id
        }
        return nil
    }

    private func place(_ id: Int) {
        undoStack.append(UndoEntry(id: id, prevLocation: location[id], prevX: xs[id], prevY: ys[id],
                                   prevTrayIndex: tray.firstIndex(of: id) ?? -1,
                                   prevLooseIndex: loose.firstIndex(of: id) ?? -1))
        if undoStack.count > Self.maxUndo { undoStack.removeFirst() }
        detach(id)
        location[id] = .placed
        xs[id] = Float(layout.col(of: id))
        ys[id] = Float(layout.row(of: id))
        placedCount += 1
        changed()
    }

    private func detach(_ id: Int) {
        switch location[id] {
        case .tray: if let i = tray.firstIndex(of: id) { tray.remove(at: i) }
        case .board: if let i = loose.firstIndex(of: id) { loose.remove(at: i) }
        case .placed: break
        }
    }

    private func changed() { revision += 1 }

    /// Returns nil when every invariant holds, otherwise a description.
    func validationError() -> String? {
        var seen = Array(repeating: 0, count: pieceCount)
        for id in tray { if location[id] != .tray { return "tray/\(id)" }; seen[id] += 1 }
        for id in loose { if location[id] != .board { return "loose/\(id)" }; seen[id] += 1 }
        for id in 0..<pieceCount {
            if location[id] == .placed { seen[id] += 1 }
            if seen[id] != 1 { return "piece \(id) appears \(seen[id]) times" }
            if location[id] == .board &&
                !(xs[id] >= boardMinX && xs[id] <= boardMaxX && ys[id] >= boardMinY && ys[id] <= boardMaxY) {
                return "piece \(id) off board"
            }
        }
        if placedCount != location.filter({ $0 == .placed }).count { return "placed count" }
        return nil
    }

    // MARK: - Save format

    func encode() -> String {
        let placed = placedPieces().map(String.init).joined(separator: ",")
        let looseText = loose.map { "\($0):\(xs[$0]):\(ys[$0])" }.joined(separator: ",")
        return [Self.format, "\(rows)", "\(cols)", "\(layout.seed)", "\(hintsUsed)", "\(moves)",
                tray.map(String.init).joined(separator: ","), looseText, placed].joined(separator: "|")
    }

    /// Restores a save. Pieces missing from a damaged save go back to the tray.
    static func decode(_ text: String) -> JigsawGame? {
        let p = text.components(separatedBy: "|")
        guard p.count == 9, p[0] == format, let rows = Int(p[1]), let cols = Int(p[2]),
              let seed = Int64(p[3]), rows >= 2, cols >= 2 else { return nil }
        let layout = PuzzleLayout(rows: rows, cols: cols, seed: seed)
        let n = layout.pieceCount
        var location = Array(repeating: PieceLocation.tray, count: n)
        var assigned = Array(repeating: false, count: n)
        var xs = Array(repeating: Float(0), count: n)
        var ys = Array(repeating: Float(0), count: n)
        var tray: [Int] = []
        var loose: [Int] = []
        func ints(_ s: String) -> [Int] { s.isEmpty ? [] : s.split(separator: ",").compactMap { Int($0) } }

        for id in ints(p[8]) where id >= 0 && id < n && !assigned[id] {
            assigned[id] = true
            location[id] = .placed
            xs[id] = Float(layout.col(of: id))
            ys[id] = Float(layout.row(of: id))
        }
        let m = max(1.5, Float(cols) * 0.2)
        for entry in p[7].split(separator: ",") {
            let f = entry.split(separator: ":")
            guard f.count == 3, let id = Int(f[0]), let x = Float(f[1]), let y = Float(f[2]),
                  id >= 0, id < n, !assigned[id] else { continue }
            assigned[id] = true
            location[id] = .board
            xs[id] = min(max(x, -m), Float(cols) + m - 1)
            ys[id] = min(max(y, -m), Float(rows) + m - 1)
            loose.append(id)
        }
        for id in ints(p[6]) where id >= 0 && id < n && !assigned[id] {
            assigned[id] = true
            tray.append(id)
        }
        for id in 0..<n where !assigned[id] { tray.append(id) }
        return JigsawGame(layout: layout, location: location, xs: xs, ys: ys, tray: tray, loose: loose,
                          hintsUsed: Int(p[4]) ?? 0, moves: Int(p[5]) ?? 0)
    }
}

/// Coins are earned through play only; they cannot be bought and have no cash value.
enum Rewards {
    static func coins(pieceCount: Int, mystery: Bool) -> Int {
        let base: Int
        switch pieceCount {
        case 36: base = 10
        case 64: base = 15
        case 100: base = 20
        case 144: base = 30
        case 196: base = 40
        case 256: base = 50
        case 400: base = 80
        default: base = 10
        }
        return mystery ? base + base / 2 : base
    }

    /// One reward per puzzle + size + mode; the ledger's unique key rejects repeats.
    static func completionKey(puzzleID: String, pieceCount: Int, mystery: Bool) -> String {
        "complete:\(puzzleID):\(pieceCount):\(mystery ? "mystery" : "standard")"
    }

    static func unlockKey(_ collectionID: String) -> String { "unlock:\(collectionID)" }
}
