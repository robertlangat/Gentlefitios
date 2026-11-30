import Foundation

/// Supported piece counts. Every board is square.
enum Difficulty {
    static let pieceCounts = [36, 64, 100, 144, 196, 256, 400]

    static func grid(for pieceCount: Int) -> Int {
        precondition(pieceCounts.contains(pieceCount), "Unsupported piece count \(pieceCount)")
        return Int(Double(pieceCount).squareRoot().rounded())
    }
}

/// Deterministic SplitMix64 generator so a seed always gives the same cut and shuffle.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextFloat() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func nextBool() -> Bool { next() & 1 == 1 }
}

/// One shared edge between two neighbouring pieces.
struct EdgeSpec: Equatable {
    /// +1: the bump points toward the bottom/right neighbour; -1: toward top/left.
    let sign: Int
    let offset: Float
    let scale: Float
    let wobble: Float
}

enum PathOp: Equatable {
    case move(Float, Float)
    case line(Float, Float)
    case cubic(Float, Float, Float, Float, Float, Float)
    case close

    var endPoint: (Float, Float)? {
        switch self {
        case let .move(x, y), let .line(x, y): return (x, y)
        case let .cubic(_, _, _, _, x, y): return (x, y)
        case .close: return nil
        }
    }
}

/// +1 tab sticks out, -1 blank cut in, 0 flat border.
struct PieceSides: Equatable {
    let top: Int, right: Int, bottom: Int, left: Int
    var isEdge: Bool { top == 0 || right == 0 || bottom == 0 || left == 0 }
}

/// A jigsaw cut in "cell units": each piece's home cell is 1 x 1 and the
/// picture spans [0, cols] x [0, rows]. Tabs reach up to `tabReach` outside.
final class PuzzleLayout {
    static let tabReach: Float = 0.3

    let rows: Int
    let cols: Int
    let seed: Int64
    /// horizontal[r][c]: edge between (r, c) and (r + 1, c)
    private let horizontal: [[EdgeSpec]]
    /// vertical[r][c]: edge between (r, c) and (r, c + 1)
    private let vertical: [[EdgeSpec]]

    var pieceCount: Int { rows * cols }

    init(rows: Int, cols: Int, seed: Int64) {
        precondition(rows >= 2 && cols >= 2)
        self.rows = rows
        self.cols = cols
        self.seed = seed
        var rng = SeededRandom(seed: UInt64(bitPattern: seed))
        func edge() -> EdgeSpec {
            EdgeSpec(
                sign: rng.nextBool() ? 1 : -1,
                offset: (rng.nextFloat() - 0.5) * 0.12,
                scale: 0.9 + rng.nextFloat() * 0.2,
                wobble: (rng.nextFloat() - 0.5) * 0.06
            )
        }
        var h: [[EdgeSpec]] = []
        for _ in 0..<(rows - 1) { h.append((0..<cols).map { _ in edge() }) }
        var v: [[EdgeSpec]] = []
        for _ in 0..<rows { v.append((0..<(cols - 1)).map { _ in edge() }) }
        horizontal = h
        vertical = v
    }

    func row(of id: Int) -> Int { id / cols }
    func col(of id: Int) -> Int { id % cols }
    func id(row: Int, col: Int) -> Int { row * cols + col }

    func sides(_ id: Int) -> PieceSides {
        let r = row(of: id), c = col(of: id)
        return PieceSides(
            top: r == 0 ? 0 : -horizontal[r - 1][c].sign,
            right: c == cols - 1 ? 0 : vertical[r][c].sign,
            bottom: r == rows - 1 ? 0 : horizontal[r][c].sign,
            left: c == 0 ? 0 : -vertical[r][c - 1].sign
        )
    }

    func isEdgePiece(_ id: Int) -> Bool {
        let r = row(of: id), c = col(of: id)
        return r == 0 || c == 0 || r == rows - 1 || c == cols - 1
    }

    /// Closed outline of a piece, local to its home cell, traced clockwise.
    func outline(_ id: Int) -> [PathOp] {
        let r = row(of: id), c = col(of: id)
        var ops: [PathOp] = [.move(0, 0)]
        // Top: (u, w) -> (u, w), left to right
        if r == 0 { ops.append(.line(1, 0)) } else {
            Self.appendEdge(&ops, horizontal[r - 1][c], reversed: false) { u, w in (u, w) }
        }
        // Right: (u, w) -> (1 + w, u), top to bottom
        if c == cols - 1 { ops.append(.line(1, 1)) } else {
            Self.appendEdge(&ops, vertical[r][c], reversed: false) { u, w in (1 + w, u) }
        }
        // Bottom: (u, w) -> (u, 1 + w), right to left
        if r == rows - 1 { ops.append(.line(0, 1)) } else {
            Self.appendEdge(&ops, horizontal[r][c], reversed: true) { u, w in (u, 1 + w) }
        }
        // Left: (u, w) -> (w, u), bottom to top
        if c == 0 { ops.append(.line(0, 0)) } else {
            Self.appendEdge(&ops, vertical[r][c - 1], reversed: true) { u, w in (w, u) }
        }
        ops.append(.close)
        return ops
    }

    private static func appendEdge(
        _ ops: inout [PathOp], _ e: EdgeSpec, reversed: Bool, map: (Float, Float) -> (Float, Float)
    ) {
        let segs = edgeSegments(e)
        if !reversed {
            for s in segs {
                let a = map(s[0], s[1]), b = map(s[2], s[3]), p = map(s[4], s[5])
                ops.append(.cubic(a.0, a.1, b.0, b.1, p.0, p.1))
            }
        } else {
            for i in stride(from: segs.count - 1, through: 0, by: -1) {
                let s = segs[i]
                let endU: Float = i == 0 ? 0 : segs[i - 1][4]
                let endW: Float = i == 0 ? 0 : segs[i - 1][5]
                let a = map(s[2], s[3]), b = map(s[0], s[1]), p = map(endU, endW)
                ops.append(.cubic(a.0, a.1, b.0, b.1, p.0, p.1))
            }
        }
    }

    /// Classic tab: six cubic segments from (0, 0) to (1, 0); w is perpendicular.
    static func edgeSegments(_ e: EdgeSpec) -> [[Float]] {
        let c = 0.5 + e.offset, s = e.scale, d = Float(e.sign), wb = e.wobble
        func u(_ du: Float) -> Float { c + du * s }
        func w(_ v: Float) -> Float { v * s * d }
        return [
            [0.25, 0, u(-0.07), w(-0.03), u(-0.09), w(0.02)],
            [u(-0.05), w(0.06), u(-0.15 + wb), w(0.10), u(-0.12 + wb), w(0.17)],
            [u(-0.09 + wb), w(0.24), u(-0.05), w(0.25), u(0), w(0.25)],
            [u(0.05), w(0.25), u(0.09 - wb), w(0.24), u(0.12 - wb), w(0.17)],
            [u(0.15 - wb), w(0.10), u(0.05), w(0.06), u(0.09), w(0.02)],
            [u(0.07), w(-0.03), 0.75, 0, 1, 0],
        ]
    }
}
