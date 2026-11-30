import SwiftUI

// MARK: - My Puzzles

struct LibraryRow: Identifiable {
    let id: String
    let puzzle: Puzzle
    let detail: String
    var progress: Double?
    var resume: GameRoute?
    var reveal = false
}

struct MyPuzzlesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var tab = 0
    @State private var sections: [[LibraryRow]] = [[], [], [], []]

    private let names = ["In Progress", "Favorites", "Downloads", "Completed"]
    private let empty = [
        "Puzzles you've started will appear here, ready to continue.",
        "Tap the heart on any puzzle to keep it here.",
        "Download online puzzles to play them without a connection.",
        "Finished puzzles will be collected here.",
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { i in
                        Button { tab = i } label: {
                            Text("\(names[i]) (\(sections[i].count))").font(.headline)
                                .padding(.horizontal, 14).frame(minHeight: 48)
                                .foregroundStyle(tab == i ? Color.white : Color.primary)
                                .background(Capsule().fill(tab == i ? Theme.sage : Color(.secondarySystemBackground)))
                        }
                        .accessibilityAddTraits(tab == i ? .isSelected : [])
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }

            if sections[tab].isEmpty {
                Text(empty[tab]).font(.body).padding(24).frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            } else {
                List(sections[tab]) { row in
                    Button {
                        if let r = row.resume { model.activeGame = r }
                    } label: { RowView(row: row) }
                    .buttonStyle(.plain)
                    .overlay {
                        if row.resume == nil {
                            NavigationLink(value: row.puzzle) { EmptyView() }.opacity(0)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("My Puzzles")
        .navigationDestination(for: Puzzle.self) { PuzzleDetailView(puzzleID: $0.id) }
        .navigationDestination(for: PuzzleCollection.self) { CollectionDetailView(collectionID: $0.id) }
        .safeAreaInset(edge: .bottom) { BannerSlot(ads: model.ads) }
        .onAppear(perform: reload)
        .onChange(of: model.version) { _ in reload() }
    }

    private func reload() {
        let s = model.store
        let done = s.completions()
        let revealed = Set(done.filter { $0.mystery }.map { $0.puzzleID })
        let saves = s.inProgress()
        let savePuzzles = s.puzzles(saves.map { $0.puzzleID })
        let inProgress = saves.compactMap { sv -> LibraryRow? in
            guard let p = savePuzzles[sv.puzzleID] else { return nil }
            return LibraryRow(id: "\(sv.puzzleID)-\(sv.pieceCount)-\(sv.mystery)", puzzle: p,
                              detail: "\(sv.placedCount) of \(sv.pieceCount) pieces" + (sv.mystery ? " · mystery" : ""),
                              progress: Double(sv.placedCount) / Double(sv.pieceCount),
                              resume: GameRoute(puzzleID: sv.puzzleID, pieceCount: sv.pieceCount, mystery: sv.mystery),
                              reveal: revealed.contains(p.id))
        }
        let favorites = s.favoritePuzzles().map {
            LibraryRow(id: $0.id, puzzle: $0, detail: $0.category, reveal: revealed.contains($0.id))
        }
        let dls = s.downloads()
        let dlPuzzles = s.puzzles(dls.map { $0.puzzleID })
        let downloads = dls.compactMap { d -> LibraryRow? in
            guard let p = dlPuzzles[d.puzzleID] else { return nil }
            let status: String
            switch d.status {
            case .done: status = "Downloaded · plays offline"
            case .queued: status = "Waiting to download"
            case .downloading: status = "Downloading…"
            case .failed: status = "Download failed — open to retry"
            }
            return LibraryRow(id: p.id, puzzle: p, detail: status, reveal: revealed.contains(p.id))
        }
        let donePuzzles = s.puzzles(done.map { $0.puzzleID })
        let completed = done.compactMap { c -> LibraryRow? in
            guard let p = donePuzzles[c.puzzleID] else { return nil }
            return LibraryRow(id: "\(c.puzzleID)-\(c.pieceCount)-\(c.mystery)", puzzle: p,
                              detail: "\(c.pieceCount) pieces" + (c.mystery ? " · mystery" : "")
                                + (c.timesCompleted > 1 ? " · finished \(c.timesCompleted) times" : ""),
                              reveal: true)
        }
        sections = [inProgress, favorites, downloads, completed]
    }
}

private struct RowView: View {
    let row: LibraryRow
    var body: some View {
        let name = row.puzzle.isMystery && !row.reveal ? "Mystery puzzle" : row.puzzle.title
        HStack(spacing: 14) {
            PuzzleThumbnail(puzzle: row.puzzle, revealMystery: row.reveal).frame(width: 84)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                Text(row.detail).font(.body).foregroundStyle(.secondary)
                if let p = row.progress { ProgressView(value: p).tint(Theme.sage) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(row.detail)" + (row.resume != nil ? ". Double tap to continue." : ""))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Coins & collections

struct CoinsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var collections: [PuzzleCollection] = []
    @State private var history: [CoinTransaction] = []
    @State private var confirm: PuzzleCollection?
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Text("Earn coins by finishing puzzles and spend them on bonus collections. Coins can't be bought and have no cash value. The starter puzzles, the gallery and the daily puzzle are always free.")
                    .font(.body)
                if let message { InfoBanner(text: message) }
            }
            Section("Bonus collections") {
                ForEach(collections) { c in
                    let owned = model.unlocked.contains(c.id)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(c.title).font(.title3.weight(.semibold))
                        Text(owned ? "Unlocked" : "\(c.cost) coins").font(.body).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            NavigationLink(value: c) { Text(owned ? "Open" : "Preview") }
                                .buttonStyle(BigButtonStyle(prominent: false))
                            if !owned {
                                Button("Unlock") { confirm = c }
                                    .buttonStyle(BigButtonStyle())
                                    .disabled(model.balance < c.cost)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            Section("Coin history") {
                if history.isEmpty { Text("No coins yet — finish a puzzle to earn your first.").font(.body) }
                ForEach(history) { t in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(t.note).font(.body)
                            Text(Date(timeIntervalSince1970: t.createdAt).formatted(date: .abbreviated, time: .omitted))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(t.amount >= 0 ? "+\(t.amount)" : "\(t.amount)").font(.headline)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle("Coins")
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { CoinBadge(balance: model.balance) } }
        .navigationDestination(for: PuzzleCollection.self) { CollectionDetailView(collectionID: $0.id) }
        .navigationDestination(for: Puzzle.self) { PuzzleDetailView(puzzleID: $0.id) }
        .safeAreaInset(edge: .bottom) { BannerSlot(ads: model.ads) }
        .alert(item: $confirm) { c in
            Alert(title: Text("Unlock \(c.title)?"),
                  message: Text("This uses \(c.cost) of your \(model.balance) coins."),
                  primaryButton: .default(Text("Unlock")) { message = redeemMessage(model.redeem(c.id), c) },
                  secondaryButton: .cancel(Text("Not now")))
        }
        .onAppear(perform: reload)
        .onChange(of: model.version) { _ in reload() }
    }

    private func reload() {
        collections = model.store.collections()
        history = model.store.transactions()
    }
}

struct CollectionDetailView: View {
    @EnvironmentObject private var model: AppModel
    let collectionID: String
    @State private var puzzles: [Puzzle] = []
    @State private var collection: PuzzleCollection?
    @State private var message: String?

    var body: some View {
        let owned = model.unlocked.contains(collectionID)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let c = collection, !owned {
                    Text("Unlock all \(puzzles.count) puzzles for \(c.cost) coins.").font(.body)
                    Button("Unlock for \(c.cost) coins") { message = redeemMessage(model.redeem(c.id), c) }
                        .buttonStyle(BigButtonStyle())
                        .disabled(model.balance < c.cost)
                    if model.balance < c.cost {
                        Text("You have \(model.balance) coins. Finish a few more puzzles to earn the rest.").font(.body)
                    }
                }
                if let message { InfoBanner(text: message) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(puzzles) { p in
                        NavigationLink(value: p) { PuzzleCard(puzzle: p, subtitle: p.category, locked: !owned) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(collection?.title ?? "Collection")
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { CoinBadge(balance: model.balance) } }
        .onAppear {
            collection = model.store.collection(collectionID)
            puzzles = model.store.collectionPuzzles(collectionID)
        }
    }
}
