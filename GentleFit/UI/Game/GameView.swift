import SwiftUI

private let gameSpace = "game"

struct GameView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    let route: GameRoute
    @StateObject private var holder = Holder()

    /// Creates the view model once with access to the environment's AppModel.
    final class Holder: ObservableObject { var vm: GameViewModel? }

    var body: some View {
        let vm = holder.vm ?? {
            let v = GameViewModel(route: route, model: model)
            holder.vm = v
            return v
        }()
        GameContent(vm: vm, onExit: { close(vm) }, onPlayAgain: { replay(vm) })
            .task { await vm.start() }
            .onChange(of: scenePhase) { phase in if phase != .active { vm.saveNow() } }
    }

    private func close(_ vm: GameViewModel) {
        vm.saveNow()
        let finished = vm.completion != nil
        if finished {
            // Ads only ever appear after a finished puzzle, never during play.
            model.ads.afterPuzzleCompleted { model.activeGame = nil }
        } else {
            model.activeGame = nil
        }
    }

    private func replay(_ vm: GameViewModel) {
        let next = route
        model.ads.afterPuzzleCompleted {
            model.activeGame = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.activeGame = next }
        }
    }
}

private struct GameContent: View {
    @ObservedObject var vm: GameViewModel
    let onExit: () -> Void
    let onPlayAgain: () -> Void

    @AppStorage(SettingsKey.background) private var backgroundRaw = BoardBackground.neutral.rawValue
    @AppStorage(SettingsKey.tapToPlace) private var tapToPlace = false
    @StateObject private var transform = BoardTransform()
    @StateObject private var drag = DragState()
    @State private var trayFrame: CGRect = .zero
    @State private var showBackgrounds = false
    @State private var showMore = false

    private var background: BoardBackground { BoardBackground(rawValue: backgroundRaw) ?? .neutral }
    private let minCell: CGFloat = 72

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            switch vm.load {
            case .loading:
                VStack(spacing: 12) { ProgressView(); Text("Laying out the pieces…").font(.body) }
            case .failed(let msg):
                VStack(spacing: 16) {
                    Text(msg).font(.headline).multilineTextAlignment(.center)
                    Button("Go back", action: onExit).buttonStyle(BigButtonStyle()).frame(maxWidth: 280)
                }
                .padding(24)
            case .ready:
                if let game = vm.game, let graphics = vm.graphics, let puzzle = vm.puzzle {
                    ready(game: game, graphics: graphics, puzzle: puzzle)
                }
            }
        }
        .coordinateSpace(name: gameSpace)
    }

    @ViewBuilder
    private func ready(game: JigsawGame, graphics: PieceGraphics, puzzle: Puzzle) -> some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let trayItem: CGFloat = landscape ? 84 : 76
            VStack(spacing: 0) {
                topBar(title: vm.mystery ? "Mystery puzzle" : puzzle.title, game: game)
                if landscape {
                    HStack(spacing: 0) {
                        board(game: game, graphics: graphics)
                        tray(game: game, graphics: graphics, vertical: true, item: trayItem)
                            .frame(width: trayItem + 64)
                    }
                } else {
                    VStack(spacing: 0) {
                        board(game: game, graphics: graphics)
                        tray(game: game, graphics: graphics, vertical: false, item: trayItem)
                            .frame(height: trayItem + 72)
                    }
                }
                actionBar(game: game)
            }
        }
        .overlay { dragOverlay(graphics: graphics) }
        .overlay(alignment: .top) {
            if let m = vm.message {
                Text(m).font(.body).foregroundStyle(Color(.systemBackground))
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(.label)))
                    .padding(.top, 72).padding(.horizontal, 16)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if let reward = vm.completion {
                CompletionOverlay(image: graphics.image, title: puzzle.title, pieces: game.pieceCount, reward: reward,
                                  onDone: onExit, onPlayAgain: onPlayAgain)
            }
        }
        .sheet(isPresented: Binding(get: { vm.showPreview && !vm.mystery }, set: { vm.showPreview = $0 })) {
            VStack(spacing: 16) {
                Text("Reference picture").font(.title2.weight(.semibold))
                Image(decorative: graphics.image, scale: 1).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("The finished picture: \(puzzle.title)")
                Button("Close") { vm.showPreview = false }.buttonStyle(BigButtonStyle())
            }
            .padding(20)
        }
        .confirmationDialog("Board background", isPresented: $showBackgrounds, titleVisibility: .visible) {
            ForEach(BoardBackground.allCases) { b in
                Button(b.label + (b == background ? " ✓" : "")) { backgroundRaw = b.rawValue }
            }
        }
        .confirmationDialog("More options", isPresented: $showMore, titleVisibility: .visible) {
            Button("Return board pieces to the tray") { vm.gatherLoose() }
            Button("Fit the whole board on screen") { transform.reset() }
            Button(tapToPlace ? "Turn off tap-to-place" : "Turn on tap-to-place") { tapToPlace.toggle() }
        } message: {
            Text("Tip: tap a piece in the tray, then tap where it goes on the board.")
        }
    }

    // MARK: Top bar

    private func topBar(title: String, game: JigsawGame) -> some View {
        HStack(spacing: 4) {
            Button(action: onExit) {
                Label("Gallery", systemImage: "chevron.left").font(.headline).frame(minHeight: 48)
            }
            .padding(.leading, 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Text("\(game.placedCount) of \(game.pieceCount) placed").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            Button { transform.setZoom(transform.zoom / 1.4, maxZoom: transform.maxZoom(minCell: minCell)) } label: {
                Image(systemName: "minus.magnifyingglass").font(.title2).frame(width: 52, height: 52)
            }
            .accessibilityLabel("Zoom out")
            Button { transform.setZoom(transform.zoom * 1.4, maxZoom: transform.maxZoom(minCell: minCell)) } label: {
                Image(systemName: "plus.magnifyingglass").font(.title2).frame(width: 52, height: 52)
            }
            .accessibilityLabel("Zoom in")
        }
        .frame(minHeight: 60)
    }

    // MARK: Board

    private func board(game: JigsawGame, graphics: PieceGraphics) -> some View {
        let _ = vm.revision
        return GeometryReader { geo in
            let frame = geo.frame(in: .named(gameSpace))
            BoardCanvas(game: game, graphics: graphics, placedLayer: vm.placedLayer, revision: vm.revision,
                        background: background, selected: vm.selected, draggingID: drag.pieceID,
                        transform: transform)
                .onAppear { transform.configure(game); transform.frame = frame }
                .onChange(of: frame) { transform.frame = $0 }
                .contentShape(Rectangle())
                .gesture(boardGesture(game: game))
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { s in
                            if transform.pinchStartZoom == nil { transform.pinchStartZoom = transform.zoom }
                            transform.setZoom((transform.pinchStartZoom ?? 1) * s, maxZoom: transform.maxZoom(minCell: minCell))
                        }
                        .onEnded { _ in transform.pinchStartZoom = nil }
                )
                .accessibilityElement()
                .accessibilityLabel("Puzzle board. \(game.placedCount) of \(game.pieceCount) pieces placed."
                    + (vm.selected != nil ? " A piece is selected: tap where it belongs." : ""))
        }
        .clipped()
    }

    @State private var boardMode: BoardMode?
    private enum BoardMode { case piece(Int, CGPoint, travelled: CGFloat), pan }

    private func boardGesture(game: JigsawGame) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(gameSpace))
            .onChanged { v in
                if boardMode == nil {
                    let local = CGPoint(x: v.startLocation.x - transform.frame.minX, y: v.startLocation.y - transform.frame.minY)
                    let b = transform.toBoard(local: local)
                    if !tapToPlace, let hit = game.hitTestLoose(x: Float(b.x), y: Float(b.y)) {
                        let grab = CGPoint(x: b.x - CGFloat(game.x(hit)), y: b.y - CGFloat(game.y(hit)))
                        boardMode = .piece(hit, grab, travelled: 0)
                        drag.start(hit, at: v.location, grab: grab, lift: 0, fromTray: false)
                    } else {
                        boardMode = .pan
                        transform.panStart = transform.pan
                    }
                }
                switch boardMode {
                case let .piece(id, grab, _)?:
                    drag.location = v.location
                    boardMode = .piece(id, grab, travelled: hypot(v.translation.width, v.translation.height))
                case .pan?:
                    if transform.pinchStartZoom == nil, let start = transform.panStart,
                       hypot(v.translation.width, v.translation.height) > 8 {
                        transform.setPan(CGSize(width: start.width + v.translation.width, height: start.height + v.translation.height))
                    }
                case nil: break
                }
            }
            .onEnded { v in
                let moved = hypot(v.translation.width, v.translation.height)
                switch boardMode {
                case let .piece(id, _, _)?:
                    if moved < 8 {
                        drag.clear()
                        vm.bringToFront(id)
                        vm.select(id)
                    } else {
                        endDrag()
                    }
                case .pan?:
                    if moved < 8 && transform.pinchStartZoom == nil {
                        let local = CGPoint(x: v.location.x - transform.frame.minX, y: v.location.y - transform.frame.minY)
                        let b = transform.toBoard(local: local)
                        if let hit = game.hitTestLoose(x: Float(b.x), y: Float(b.y)) {
                            vm.bringToFront(hit)
                            vm.select(hit)
                        } else {
                            let col = Int(floor(b.x)), row = Int(floor(b.y))
                            if row >= 0, row < game.rows, col >= 0, col < game.cols { vm.tapCell(row: row, col: col) }
                        }
                    }
                case nil: break
                }
                boardMode = nil
                transform.panStart = nil
            }
    }

    private func endDrag() {
        guard let id = drag.pieceID else { return }
        let cell = transform.cell
        let tl = drag.pieceTopLeft(cell: cell)
        let center = CGPoint(x: tl.x + cell / 2, y: tl.y + cell / 2)
        if trayFrame.contains(drag.location) {
            if !drag.fromTray { vm.returnToTray(id) }
        } else if transform.frame.contains(center) {
            let b = transform.toBoard(local: CGPoint(x: tl.x - transform.frame.minX, y: tl.y - transform.frame.minY))
            vm.drop(id, x: b.x, y: b.y)
        }
        drag.clear()
    }

    // MARK: Tray

    private func tray(game: JigsawGame, graphics: PieceGraphics, vertical: Bool, item: CGFloat) -> some View {
        let _ = vm.revision
        let pieces = game.trayPieces(edgesOnly: vm.edgesOnly)
        let total = game.trayPieces().count
        let loose = game.loosePieces().count
        return VStack(spacing: 6) {
            HStack {
                Text(loose > 0 ? "Tray: \(total) · on board: \(loose)" : "Tray: \(total) pieces")
                    .font(.headline).lineLimit(2)
                Spacer(minLength: 4)
                Button { vm.edgesOnly.toggle() } label: {
                    Text("Edges").font(.headline).padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(vm.edgesOnly ? Color.white : Color.primary)
                        .background(Capsule().fill(vm.edgesOnly ? Theme.sage : Color(.systemBackground)))
                }
                .accessibilityLabel(vm.edgesOnly ? "Showing edge pieces only. Tap to show all pieces." : "Show edge pieces only")
            }
            .padding(.horizontal, 10)
            if pieces.isEmpty {
                Text(total == 0 ? "All pieces are out of the tray." : vm.edgesOnly ? "No edge pieces left in the tray. Turn off “Edges” to see the rest." : "")
                    .font(.body).multilineTextAlignment(.center).padding(12)
                Spacer(minLength: 0)
            } else {
                ScrollView(vertical ? .vertical : .horizontal, showsIndicators: true) {
                    let content = ForEach(pieces, id: \.self) { id in
                        TrayPiece(id: id, graphics: graphics, isEdge: game.layout.isEdgePiece(id),
                                  selected: vm.selected == id, dragging: drag.pieceID == id, size: item,
                                  onTap: { vm.select(id) },
                                  onDragChanged: { loc in
                                      if drag.pieceID != id { drag.start(id, at: loc, grab: CGPoint(x: 0.5, y: 0.5), lift: 40, fromTray: true) }
                                      else { drag.location = loc }
                                  },
                                  onDragEnded: { endDrag() })
                    }
                    if vertical { LazyVStack(spacing: 8) { content }.padding(8) }
                    else { LazyHStack(spacing: 8) { content }.padding(.horizontal, 8) }
                }
            }
        }
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground))
        .background(GeometryReader { g in
            Color.clear.onAppear { trayFrame = g.frame(in: .named(gameSpace)) }
                .onChange(of: g.frame(in: .named(gameSpace))) { trayFrame = $0 }
        })
    }

    // MARK: Action bar

    private func actionBar(game: JigsawGame) -> some View {
        let _ = vm.revision
        return HStack(spacing: 0) {
            ActionButton(label: "Hint", icon: "lightbulb") { vm.hint() }
            ActionButton(label: "Undo", icon: "arrow.uturn.backward", enabled: game.canUndo) { vm.undo() }
            if !vm.mystery { ActionButton(label: "Picture", icon: "photo") { vm.showPreview = true } }
            ActionButton(label: "Background", icon: "paintpalette") { showBackgrounds = true }
            ActionButton(label: "More", icon: "ellipsis.circle") { showMore = true }
        }
        .padding(.vertical, 4)
        .background(Color(.systemBackground))
    }

    // MARK: Drag overlay

    private func dragOverlay(graphics: PieceGraphics) -> some View {
        Canvas { ctx, _ in
            guard let id = drag.pieceID else { return }
            let cell = transform.cell
            drawPiece(&ctx, graphics: graphics, id: id, topLeft: drag.pieceTopLeft(cell: cell), cell: cell, highlight: Theme.highlight)
        }
        .allowsHitTesting(false)
    }
}

private struct ActionButton: View {
    let label: String
    let icon: String
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.title2)
                Text(label).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

private struct TrayPiece: View {
    let id: Int
    let graphics: PieceGraphics
    let isEdge: Bool
    let selected: Bool
    let dragging: Bool
    let size: CGFloat
    let onTap: () -> Void
    let onDragChanged: (CGPoint) -> Void
    let onDragEnded: () -> Void

    var body: some View {
        Canvas { ctx, sz in
            let reach = CGFloat(PuzzleLayout.tabReach)
            let cell = min(sz.width, sz.height) / (1 + 2 * reach)
            let tl = CGPoint(x: (sz.width - cell) / 2, y: (sz.height - cell) / 2)
            var c = ctx
            if dragging { c.opacity = 0.3 }
            drawPiece(&c, graphics: graphics, id: id, topLeft: tl, cell: cell, highlight: nil)
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.systemBackground).opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Theme.highlight : .clear, lineWidth: 3))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        // Short press then drag picks a piece up; a quick swipe still scrolls the tray.
        .gesture(
            LongPressGesture(minimumDuration: 0.15)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(gameSpace)))
                .onChanged { value in
                    if case .second(true, let d?) = value { onDragChanged(d.location) }
                }
                .onEnded { value in
                    if case .second(true, _) = value { onDragEnded() }
                }
        )
        .accessibilityElement()
        .accessibilityLabel((isEdge ? "Edge piece" : "Piece") + (selected ? ", selected. Tap the board where it belongs." : ". Tap to select."))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onTap() }
    }
}

/// Draws one piece: the picture clipped to its outline, plus a soft edge.
func drawPiece(_ ctx: inout GraphicsContext, graphics: PieceGraphics, id: Int, topLeft: CGPoint, cell: CGFloat, highlight: Color?) {
    let k = cell / PieceGraphics.base
    var c = ctx
    c.translateBy(x: topLeft.x, y: topLeft.y)
    c.scaleBy(x: k, y: k)
    let path = Path(graphics.paths[id])
    var clipped = c
    clipped.clip(to: path)
    let (img, rect) = graphics.crop(id)
    clipped.draw(Image(decorative: img, scale: 1), in: rect)
    c.stroke(path, with: .color(.black.opacity(0.55)), lineWidth: 1.6 / k)
    c.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 0.8 / k)
    if let h = highlight { c.stroke(path, with: .color(h), lineWidth: 3.5 / k) }
}

private struct BoardCanvas: View {
    let game: JigsawGame
    let graphics: PieceGraphics
    let placedLayer: CGImage?
    let revision: Int
    let background: BoardBackground
    let selected: Int?
    let draggingID: Int?
    @ObservedObject var transform: BoardTransform

    var body: some View {
        Canvas { ctx, size in
            _ = revision
            drawBackground(&ctx, size: size)
            let cell = transform.cell
            let tl = transform.toLocal(0, 0)
            let frame = CGRect(x: tl.x, y: tl.y, width: CGFloat(game.cols) * cell, height: CGFloat(game.rows) * cell)
            drawFrame(&ctx, frame)
            if selected != nil { drawGrid(&ctx, frame) }
            if let placed = placedLayer {
                ctx.draw(Image(decorative: placed, scale: 1), in: frame)
            }
            for id in game.loosePieces() where id != draggingID {
                let p = transform.toLocal(CGFloat(game.x(id)), CGFloat(game.y(id)))
                drawPiece(&ctx, graphics: graphics, id: id, topLeft: p, cell: cell, highlight: id == selected ? Theme.highlight : nil)
            }
        }
    }

    private func drawBackground(_ ctx: inout GraphicsContext, size: CGSize) {
        let all = Path(CGRect(origin: .zero, size: size))
        switch background {
        case .light: ctx.fill(all, with: .color(Color(red: 0.953, green: 0.937, blue: 0.902)))
        case .neutral: ctx.fill(all, with: .color(Color(red: 0.557, green: 0.592, blue: 0.545)))
        case .dark: ctx.fill(all, with: .color(Color(red: 0.133, green: 0.145, blue: 0.165)))
        case .highContrast: ctx.fill(all, with: .color(.black))
        case .linen:
            ctx.fill(all, with: .color(Color(red: 0.902, green: 0.863, blue: 0.784)))
            var lines = Path()
            var x: CGFloat = 0
            while x < size.width { lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height)); x += 7 }
            var y: CGFloat = 0
            while y < size.height { lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)); y += 7 }
            ctx.stroke(lines, with: .color(.black.opacity(0.08)), lineWidth: 1)
        case .felt:
            ctx.fill(all, with: .color(Color(red: 0.184, green: 0.361, blue: 0.29)))
            var rng = SeededRandom(seed: 7)
            var dots = Path()
            for _ in 0..<900 {
                let p = CGPoint(x: CGFloat(rng.nextFloat()) * size.width, y: CGFloat(rng.nextFloat()) * size.height)
                dots.addEllipse(in: CGRect(x: p.x - 1.2, y: p.y - 1.2, width: 2.4, height: 2.4))
            }
            ctx.fill(dots, with: .color(.white.opacity(0.12)))
        }
    }

    private func drawFrame(_ ctx: inout GraphicsContext, _ frame: CGRect) {
        let path = Path(frame)
        let fill: Color, line: Color, width: CGFloat
        switch background {
        case .light, .linen: fill = .black.opacity(0.08); line = .black.opacity(0.4); width = 2
        case .neutral: fill = .black.opacity(0.12); line = .white.opacity(0.5); width = 2
        case .dark, .felt: fill = .white.opacity(0.12); line = .white.opacity(0.5); width = 2
        case .highContrast: fill = Color(white: 0.1); line = Color(red: 1, green: 0.88, blue: 0.3); width = 4
        }
        ctx.fill(path, with: .color(fill))
        ctx.stroke(path, with: .color(line), lineWidth: width)
    }

    private func drawGrid(_ ctx: inout GraphicsContext, _ frame: CGRect) {
        var p = Path()
        let cw = frame.width / CGFloat(game.cols), ch = frame.height / CGFloat(game.rows)
        for i in 1..<game.cols { p.move(to: CGPoint(x: frame.minX + CGFloat(i) * cw, y: frame.minY)); p.addLine(to: CGPoint(x: frame.minX + CGFloat(i) * cw, y: frame.maxY)) }
        for j in 1..<game.rows { p.move(to: CGPoint(x: frame.minX, y: frame.minY + CGFloat(j) * ch)); p.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + CGFloat(j) * ch)) }
        let light = background == .light || background == .linen
        ctx.stroke(p, with: .color(light ? .black.opacity(0.15) : .white.opacity(0.2)), lineWidth: 1)
    }
}

private struct CompletionOverlay: View {
    let image: CGImage
    let title: String
    let pieces: Int
    let reward: CompletionReward
    let onDone: () -> Void
    let onPlayAgain: () -> Void

    var body: some View {
        ZStack {
            Color(.systemBackground).opacity(0.97).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Text("Puzzle complete!").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: 520)
                        .accessibilityLabel("The finished picture: \(title)")
                    Text("\(title) · \(pieces) pieces").font(.title3).multilineTextAlignment(.center)
                    Text(reward.coinsEarned > 0 ? "You earned \(reward.coinsEarned) coins."
                         : reward.alreadyRewarded ? "You've already collected the coins for this puzzle at this size. Thanks for playing again!"
                         : "Well done!")
                        .font(.body).multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("Play again", action: onPlayAgain).buttonStyle(BigButtonStyle(prominent: false))
                        Button("Done", action: onDone).buttonStyle(BigButtonStyle())
                    }
                    .frame(maxWidth: 520)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            UIAccessibility.post(notification: .announcement, argument: "Puzzle complete!")
        }
    }
}
