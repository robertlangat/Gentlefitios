import SwiftUI

struct GalleryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var category: String?
    @State private var limit = 24
    @State private var puzzles: [Puzzle] = []
    @State private var cachedCount = 0
    @State private var bundledCount = 0
    @State private var mystery: [Puzzle] = []
    @State private var collections: [PuzzleCollection] = []
    @State private var daily: DailyPuzzle?
    @State private var loadingMore = false

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let daily { DailyCard(daily: daily) }

                if !mystery.isEmpty {
                    SectionTitle("Mystery puzzles")
                    Text("The picture stays hidden until you finish — watch it appear as pieces fit together.")
                        .font(.body).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(mystery) { p in
                                NavigationLink(value: p) { PuzzleCard(puzzle: p, subtitle: p.category).frame(width: 160) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !collections.isEmpty {
                    SectionTitle("Bonus collections")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(collections) { c in
                                NavigationLink(value: c) {
                                    Text(model.unlocked.contains(c.id) ? c.title : "\(c.title) · \(c.cost) coins")
                                        .font(.headline).padding(.horizontal, 16).frame(minHeight: 56)
                                        .background(Capsule().stroke(Theme.sage, lineWidth: 1.5))
                                }
                            }
                        }
                    }
                }

                SectionTitle("Gallery")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        CategoryChip(title: "All", selected: category == nil) { select(nil) }
                        ForEach(galleryCategories, id: \.self) { c in
                            CategoryChip(title: c, selected: category == c) { select(c) }
                        }
                    }
                }
                CatalogStatus(bundled: bundledCount)

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(puzzles) { p in
                        NavigationLink(value: p) { PuzzleCard(puzzle: p, subtitle: p.category) }
                            .buttonStyle(.plain)
                            .onAppear { if p.id == puzzles.last?.id { Task { await loadMore() } } }
                    }
                }
                HStack {
                    Spacer()
                    if loadingMore { ProgressView() } else if puzzles.isEmpty {
                        Text("No puzzles here yet.").font(.body)
                    } else {
                        Text("Showing \(puzzles.count) of \(max(cachedCount, puzzles.count)) puzzles loaded")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
            }
            .padding(16)
        }
        .navigationTitle("GentleFit Jigsaw")
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { CoinBadge(balance: model.balance) } }
        .navigationDestination(for: Puzzle.self) { PuzzleDetailView(puzzleID: $0.id) }
        .navigationDestination(for: PuzzleCollection.self) { CollectionDetailView(collectionID: $0.id) }
        .safeAreaInset(edge: .bottom) { BannerSlot(ads: model.ads) }
        .refreshable { await model.refresh() }
        .onAppear(perform: reload)
        .onChange(of: model.version) { _ in reload() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            // Rolls the daily puzzle over at local midnight.
            let d = model.daily()
            if d != daily { daily = d }
        }
    }

    private func select(_ c: String?) {
        category = c
        limit = 24
        reload()
    }

    private func reload() {
        puzzles = model.store.gallery(category: category, limit: limit)
        cachedCount = model.store.galleryCount(category: category)
        bundledCount = model.store.bundledCount()
        mystery = model.store.mysteryPuzzles()
        collections = model.store.collections()
        daily = model.daily()
    }

    private func loadMore() async {
        guard !loadingMore else { return }
        loadingMore = true
        if puzzles.count >= cachedCount { _ = await model.loadMore(category: category) }
        limit += 24
        reload()
        loadingMore = false
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title2.weight(.semibold)).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }
}

private struct CategoryChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).padding(.horizontal, 16).frame(minHeight: 48)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(Capsule().fill(selected ? Theme.sage : Color(.secondarySystemBackground)))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct DailyCard: View {
    let daily: DailyPuzzle
    var body: some View {
        NavigationLink(value: daily.puzzle) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    PuzzleThumbnail(puzzle: daily.puzzle).frame(width: 120)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Daily puzzle · free").font(.headline).foregroundStyle(Theme.sage)
                        Text(daily.puzzle.isMystery ? "Mystery picture" : daily.puzzle.title).font(.title3.weight(.semibold))
                        Text(Date(), style: .date).font(.body).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                if !daily.fresh {
                    InfoBanner(text: "Today's new daily puzzle isn't available right now, so here is a picture from your offline collection.")
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.sage.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Today's free daily puzzle: \(daily.puzzle.isMystery ? "mystery" : daily.puzzle.title)")
    }
}

private struct CatalogStatus: View {
    @EnvironmentObject private var model: AppModel
    let bundled: Int

    var body: some View {
        let meta = model.catalogMeta
        VStack(alignment: .leading, spacing: 8) {
            Text("Catalog: \(bundled) puzzles built in"
                 + (meta.remoteTotal > 0 ? " + \(meta.remoteTotal.formatted()) online" : "")
                 + (model.isSampleCatalog ? " (sample catalog)." : "."))
                .font(.body).foregroundStyle(.secondary)
            if meta.lastError != nil && meta.lastAttemptAt > meta.lastSuccessAt {
                InfoBanner(text: meta.lastSuccessAt > 0
                    ? "Couldn't check for new puzzles. Showing the gallery saved on \(Date(timeIntervalSince1970: meta.lastSuccessAt).formatted(date: .abbreviated, time: .shortened))."
                    : "Couldn't reach the online gallery. Your built-in puzzles are ready to play offline.")
                Button(model.refreshing ? "Checking…" : "Try again") { Task { await model.refresh() } }
                    .buttonStyle(BigButtonStyle(prominent: false))
                    .disabled(model.refreshing)
            } else if meta.lastSuccessAt > 0 {
                Text("Gallery updated \(Date(timeIntervalSince1970: meta.lastSuccessAt).formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
