import SwiftUI
import CoreGraphics

/// Piece outlines as CGPaths in "base units" (one cell = `base` wide), built
/// once per game. Every piece is cut from the one shared picture; per-piece
/// sub-images are cheap crops that share its pixel data.
final class PieceGraphics {
    static let base: CGFloat = 100
    let layout: PuzzleLayout
    let image: CGImage
    private(set) var paths: [CGPath]
    private var crops: [Int: (CGImage, CGRect)] = [:]

    init(layout: PuzzleLayout, image: CGImage) {
        self.layout = layout
        self.image = image
        paths = (0..<layout.pieceCount).map { Self.cgPath(layout.outline($0)) }
    }

    private static func cgPath(_ ops: [PathOp]) -> CGPath {
        let p = CGMutablePath()
        let b = base
        for op in ops {
            switch op {
            case let .move(x, y): p.move(to: CGPoint(x: CGFloat(x) * b, y: CGFloat(y) * b))
            case let .line(x, y): p.addLine(to: CGPoint(x: CGFloat(x) * b, y: CGFloat(y) * b))
            case let .cubic(x1, y1, x2, y2, x, y):
                p.addCurve(to: CGPoint(x: CGFloat(x) * b, y: CGFloat(y) * b),
                           control1: CGPoint(x: CGFloat(x1) * b, y: CGFloat(y1) * b),
                           control2: CGPoint(x: CGFloat(x2) * b, y: CGFloat(y2) * b))
            case .close: p.closeSubpath()
            }
        }
        return p
    }

    /// The part of the picture a piece covers, and where it sits relative to
    /// the piece's cell (in base units).
    func crop(_ id: Int) -> (CGImage, CGRect) {
        if let c = crops[id] { return c }
        let col = CGFloat(layout.col(of: id)), row = CGFloat(layout.row(of: id))
        let r = CGFloat(PuzzleLayout.tabReach)
        let u0 = max(col - r, 0), u1 = min(col + 1 + r, CGFloat(layout.cols))
        let v0 = max(row - r, 0), v1 = min(row + 1 + r, CGFloat(layout.rows))
        let cw = CGFloat(image.width) / CGFloat(layout.cols), ch = CGFloat(image.height) / CGFloat(layout.rows)
        let src = CGRect(x: u0 * cw, y: v0 * ch, width: (u1 - u0) * cw, height: (v1 - v0) * ch).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let sub = image.cropping(to: src) ?? image
        let dst = CGRect(x: (u0 - col) * Self.base, y: (v0 - row) * Self.base,
                         width: (u1 - u0) * Self.base, height: (v1 - v0) * Self.base)
        crops[id] = (sub, dst)
        return (sub, dst)
    }

    /// Renders every placed piece into one image (rebuilt only when the placed
    /// set changes), so drawing a nearly finished 400-piece board is one image.
    func renderPlaced(_ placed: [Int], seams: Bool) -> CGImage? {
        guard !placed.isEmpty else { return nil }
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = CGFloat(w) / (CGFloat(layout.cols) * Self.base)
        let all = CGMutablePath()
        for id in placed {
            let t = CGAffineTransform(translationX: CGFloat(layout.col(of: id)) * Self.base,
                                      y: CGFloat(layout.row(of: id)) * Self.base)
            all.addPath(paths[id], transform: t)
        }
        // Paths are y-down; Core Graphics bitmaps are y-up.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: k, y: -k)
        ctx.addPath(all)
        ctx.clip()
        ctx.scaleBy(x: 1 / k, y: -1 / k)
        ctx.translateBy(x: 0, y: -CGFloat(h))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
        if seams {
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: k, y: -k)
            ctx.addPath(all)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.2))
            ctx.setLineWidth(1 / k)
            ctx.strokePath()
        }
        return ctx.makeImage()
    }
}

/// Zoom and pan of the board, plus conversions between screen and board units.
final class BoardTransform: ObservableObject {
    @Published var zoom: CGFloat = 1
    @Published var pan: CGSize = .zero
    /// Board frame in the game's coordinate space.
    @Published var frame: CGRect = .zero
    var minX: CGFloat = 0, minY: CGFloat = 0, spanX: CGFloat = 1, spanY: CGFloat = 1
    var pinchStartZoom: CGFloat?
    var panStart: CGSize?

    func configure(_ g: JigsawGame) {
        minX = CGFloat(g.boardMinX)
        minY = CGFloat(g.boardMinY)
        spanX = CGFloat(g.boardMaxX + 1 - g.boardMinX)
        spanY = CGFloat(g.boardMaxY + 1 - g.boardMinY)
    }

    private var fitCell: CGFloat {
        frame.width > 0 && frame.height > 0 ? min(frame.width / spanX, frame.height / spanY) : 1
    }
    var cell: CGFloat { fitCell * zoom }
    func maxZoom(minCell: CGFloat) -> CGFloat { max(3, minCell / fitCell) }

    private func baseOrigin(_ z: CGFloat) -> CGPoint {
        let c = fitCell * z
        return CGPoint(x: (frame.width - spanX * c) / 2, y: (frame.height - spanY * c) / 2)
    }

    /// Board-local position of board point (minX, minY).
    var origin: CGPoint { let b = baseOrigin(zoom); return CGPoint(x: b.x + pan.width, y: b.y + pan.height) }

    func toLocal(_ bx: CGFloat, _ by: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + (bx - minX) * cell, y: origin.y + (by - minY) * cell)
    }

    func toBoard(local p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / cell + minX, y: (p.y - origin.y) / cell + minY)
    }

    func setZoom(_ z: CGFloat, maxZoom: CGFloat) {
        let old = cell
        let center = CGPoint(x: frame.width / 2, y: frame.height / 2)
        let o = origin
        let nz = min(max(z, 1), maxZoom)
        let newCell = fitCell * nz
        let newOrigin = CGPoint(x: center.x - (center.x - o.x) * newCell / old, y: center.y - (center.y - o.y) * newCell / old)
        zoom = nz
        let b = baseOrigin(nz)
        pan = clamp(CGSize(width: newOrigin.x - b.x, height: newOrigin.y - b.y))
    }

    func setPan(_ p: CGSize) { pan = clamp(p) }

    private func clamp(_ p: CGSize) -> CGSize {
        let c = cell
        let lx = max(0, (spanX * c - frame.width) / 2) + frame.width * 0.25
        let ly = max(0, (spanY * c - frame.height) / 2) + frame.height * 0.25
        return CGSize(width: min(max(p.width, -lx), lx), height: min(max(p.height, -ly), ly))
    }

    func reset() { zoom = 1; pan = .zero }
}

/// A piece being carried by the player's finger, drawn above everything.
final class DragState: ObservableObject {
    @Published var pieceID: Int?
    /// Finger position in the game's coordinate space.
    @Published var location: CGPoint = .zero
    var grab = CGPoint(x: 0.5, y: 0.5)
    var lift: CGFloat = 0
    var fromTray = false

    func start(_ id: Int, at p: CGPoint, grab: CGPoint, lift: CGFloat, fromTray: Bool) {
        self.grab = grab
        self.lift = lift
        self.fromTray = fromTray
        location = p
        pieceID = id
    }

    func clear() { pieceID = nil }

    func pieceTopLeft(cell: CGFloat) -> CGPoint {
        CGPoint(x: location.x - grab.x * cell, y: location.y - lift - grab.y * cell)
    }
}

enum GameLoad {
    case loading
    case failed(String)
    case ready
}

/// Owns one game. Placements are saved immediately, loose moves shortly
/// after, and everything again when the screen closes or the app backgrounds.
@MainActor
final class GameViewModel: ObservableObject {
    let route: GameRoute
    private let model: AppModel

    @Published private(set) var load: GameLoad = .loading
    @Published private(set) var revision = 0
    @Published var selected: Int?
    @Published var edgesOnly = false
    @Published var showPreview = false
    @Published var message: String?
    @Published private(set) var completion: CompletionReward?
    @Published private(set) var placedLayer: CGImage?

    private(set) var puzzle: Puzzle?
    private(set) var game: JigsawGame?
    private(set) var graphics: PieceGraphics?
    private var startedAt = Date().timeIntervalSince1970
    private var pendingSave: Task<Void, Never>?
    private var finishing = false
    private var messageTask: Task<Void, Never>?

    var mystery: Bool { route.mystery }

    init(route: GameRoute, model: AppModel) {
        self.route = route
        self.model = model
    }

    private var settings: (sound: Bool, vibrate: Bool) {
        let d = UserDefaults.standard
        return (d.object(forKey: SettingsKey.sound) as? Bool ?? true, d.object(forKey: SettingsKey.vibration) as? Bool ?? true)
    }

    func start() async {
        guard case .loading = load, game == nil else { return }
        guard let p = model.store.puzzle(route.puzzleID) else { load = .failed("This puzzle couldn't be found."); return }
        if model.isLocked(p) { load = .failed("Unlock this bonus collection with coins to play it."); return }
        let image: CGImage
        do {
            image = try await model.images.puzzleImage(p, maxPixels: route.pieceCount >= 196 ? 2048 : 1600)
        } catch {
            load = .failed(error.localizedDescription)
            return
        }
        let save = model.store.loadSave(puzzleID: p.id, pieceCount: route.pieceCount, mystery: route.mystery)
        var restored: JigsawGame?
        if let s = save, s.completedAt == nil, let g = JigsawGame.decode(s.state),
           g.validationError() == nil, g.pieceCount == route.pieceCount {
            restored = g
        }
        let g = restored ?? JigsawGame.newGame(pieceCount: route.pieceCount, seed: Int64.random(in: Int64.min...Int64.max))
        if restored == nil, let scene = AppModel.screenshotScene {
            // A half-done board with a few pieces resting on the table.
            let target = scene == "complete" ? g.pieceCount : g.pieceCount * 45 / 100
            while g.placedCount < target { g.hint() }
            for (i, id) in g.trayPieces().prefix(scene == "complete" ? 0 : 5).enumerated() {
                g.drop(id, x: Float(g.cols) + 0.2, y: Float(i) * 1.6 + 0.5)
            }
        }
        startedAt = restored != nil ? (save?.startedAt ?? startedAt) : Date().timeIntervalSince1970
        puzzle = p
        game = g
        graphics = PieceGraphics(layout: g.layout, image: image)
        rebuildPlaced()
        load = .ready
        // Persist straight away so the cut and the original shuffle survive.
        if restored == nil { saveNow() }
        bump()
        if g.isComplete { finish() }
    }

    private func bump() { revision = game?.revision ?? 0 }

    private func rebuildPlaced() {
        guard let g = game, let gr = graphics else { return }
        placedLayer = gr.renderPlaced(g.placedPieces(), seams: !g.isComplete)
    }

    // MARK: Actions

    func select(_ id: Int?) { selected = (selected == id) ? nil : id }

    func drop(_ id: Int, x: CGFloat, y: CGFloat) {
        guard let g = game else { return }
        switch g.drop(id, x: Float(x), y: Float(y)) {
        case .placed: onPlaced(id)
        case .loose: scheduleSave()
        case .ignored: break
        }
        bump()
    }

    func tapCell(row: Int, col: Int) {
        guard let g = game, let id = selected else { return }
        if g.isPlaced(id) { selected = nil; return }
        if g.tryPlace(id, row: row, col: col) { onPlaced(id) } else {
            say("Not quite — that piece belongs somewhere else. Try another spot.")
        }
        bump()
    }

    func returnToTray(_ id: Int) { game?.returnToTray(id); scheduleSave(); bump() }

    func gatherLoose() {
        let n = game?.returnAllLooseToTray() ?? 0
        say(n == 0 ? "All pieces are already in the tray." : "Moved \(n) pieces back to the tray.")
        scheduleSave()
        bump()
    }

    func bringToFront(_ id: Int) { game?.bringToFront(id); bump() }

    func hint() {
        guard let g = game, let id = g.hint(preferred: selected) else { return }
        say("A piece has been placed for you.")
        onPlaced(id)
        bump()
    }

    func undo() {
        guard let g = game else { return }
        if g.undo() == nil { say("Nothing to undo.") } else {
            say("Last placement undone.")
            rebuildPlaced()
            saveNow()
        }
        bump()
    }

    func say(_ text: String) {
        message = text
        UIAccessibility.post(notification: .announcement, argument: text)
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self?.message = nil }
        }
    }

    private func onPlaced(_ id: Int) {
        if selected == id { selected = nil }
        let s = settings
        model.feedback.snap(sound: s.sound, vibrate: s.vibrate)
        rebuildPlaced()
        if game?.isComplete == true { finish() } else { saveNow() }
    }

    private func finish() {
        guard !finishing, let g = game, let p = puzzle else { return }
        finishing = true
        pendingSave?.cancel()
        rebuildPlaced() // without seams: the finished picture
        let s = settings
        model.feedback.complete(sound: s.sound, vibrate: s.vibrate)
        do {
            // Completion + reward in one transaction, keyed per puzzle/size/mode.
            completion = try model.store.complete(puzzle: p, game: g, mystery: route.mystery, startedAt: startedAt)
        } catch {
            // Keep the finished board so reopening retries the (idempotent) reward.
            try? model.store.saveGame(puzzleID: p.id, pieceCount: route.pieceCount, mystery: route.mystery,
                                      state: g.encode(), placed: g.placedCount, startedAt: startedAt)
            say("Finished! Your reward couldn't be saved just now — reopen this puzzle to collect it.")
            completion = CompletionReward(coinsEarned: 0, coinsPossible: 0)
        }
        model.reload()
    }

    // MARK: Saving

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        guard !finishing, completion == nil, let g = game else { return }
        pendingSave?.cancel()
        try? model.store.saveGame(puzzleID: route.puzzleID, pieceCount: route.pieceCount, mystery: route.mystery,
                                  state: g.encode(), placed: g.placedCount, startedAt: startedAt)
    }
}
