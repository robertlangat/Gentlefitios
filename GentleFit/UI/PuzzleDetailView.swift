import SwiftUI

struct PuzzleDetailView: View {
    @EnvironmentObject private var model: AppModel
    let puzzleID: String

    @AppStorage(SettingsKey.lastPieceCount) private var lastPieceCount = 36
    @State private var puzzle: Puzzle?
    @State private var saves: [GameSave] = []
    @State private var completions: [Completion] = []
    @State private var selected = 36
    @State private var message: String?
    @State private var confirmRestart = false

    var body: some View {
        Group {
            if let p = puzzle { content(p) } else { ProgressView() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            selected = Difficulty.pieceCounts.contains(lastPieceCount) ? lastPieceCount : 36
            reload()
        }
        .onChange(of: model.version) { _ in reload() }
    }

    private func reload() {
        puzzle = model.store.puzzle(puzzleID)
        saves = model.store.saves(for: puzzleID)
        completions = model.store.completions(for: puzzleID)
    }

    @ViewBuilder
    private func content(_ p: Puzzle) -> some View {
        let mystery = p.isMystery
        let revealed = !mystery || completions.contains { $0.mystery }
        let locked = model.isLocked(p)
        let save = saves.first { $0.pieceCount == selected && $0.mystery == mystery && $0.completedAt == nil && $0.placedCount > 0 }
        let doneHere = completions.contains { $0.pieceCount == selected && $0.mystery == mystery }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PuzzleThumbnail(puzzle: p, revealMystery: revealed, locked: locked)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                Text(p.category + (mystery ? " · Mystery mode: the picture stays hidden until you finish" : ""))
                    .font(.body)

                if locked, let cid = p.collectionID, let col = model.store.collection(cid) {
                    InfoBanner(text: "Part of the “\(col.title)” bonus collection. Unlock it with coins you earn by finishing puzzles.")
                    HStack {
                        Button("Unlock for \(col.cost) coins") {
                            message = redeemMessage(model.redeem(col.id), col)
                        }
                        .buttonStyle(BigButtonStyle())
                        .disabled(model.balance < col.cost)
                        CoinBadge(balance: model.balance)
                    }
                    NavigationLink(value: col) { Text("See the collection") }
                        .buttonStyle(BigButtonStyle(prominent: false))
                } else {
                    Text("Number of pieces").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                        ForEach(Difficulty.pieceCounts, id: \.self) { n in
                            let inProgress = saves.contains { $0.pieceCount == n && $0.mystery == mystery && $0.completedAt == nil && $0.placedCount > 0 }
                            let done = completions.contains { $0.pieceCount == n && $0.mystery == mystery }
                            Button {
                                selected = n
                                lastPieceCount = n
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(n)").font(.title3.weight(.semibold))
                                    if inProgress { Text("saved").font(.caption) } else if done { Text("done").font(.caption) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .foregroundStyle(selected == n ? Color.white : Color.primary)
                                .background(RoundedRectangle(cornerRadius: 12).fill(selected == n ? Theme.sage : Color(.secondarySystemBackground)))
                            }
                            .accessibilityLabel("\(n) pieces" + (inProgress ? ", saved game" : done ? ", finished" : ""))
                            .accessibilityAddTraits(selected == n ? .isSelected : [])
                        }
                    }
                    Text(doneHere ? "You've finished this size before — replay any time. Coins are awarded once per puzzle and size."
                                  : "Finish to earn \(Rewards.coins(pieceCount: selected, mystery: mystery)) coins.")
                        .font(.body).foregroundStyle(.secondary)
                    if let save {
                        Button("Continue (\(save.placedCount) of \(selected) placed)") { play(p) }
                            .buttonStyle(BigButtonStyle())
                        Button("Start over") { confirmRestart = true }
                            .buttonStyle(BigButtonStyle(prominent: false))
                    } else {
                        Button(doneHere ? "Play again" : "Start puzzle") { play(p) }
                            .buttonStyle(BigButtonStyle())
                    }
                }

                if p.isBundled {
                    Text("Included with the app — always available offline.").font(.body)
                } else {
                    DownloadSection(puzzle: p)
                }

                if let message { InfoBanner(text: message) }

                if revealed {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Image credit").font(.headline)
                        Text("\(p.author) · \(p.license)").font(.footnote)
                        if !p.sourceURL.isEmpty { Text(p.sourceURL).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                }
            }
            .padding(20)
        }
        .navigationTitle(revealed ? p.title : "Mystery puzzle")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                let fav = model.favorites.contains(p.id)
                Button { model.toggleFavorite(p.id) } label: {
                    Image(systemName: fav ? "heart.fill" : "heart").font(.title2).foregroundStyle(Theme.terracotta)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(fav ? "Remove from favorites" : "Add to favorites")
            }
        }
        .alert("Start over?", isPresented: $confirmRestart) {
            Button("Start over", role: .destructive) {
                model.store.deleteSave(puzzleID: p.id, pieceCount: selected, mystery: mystery)
                model.reload()
                play(p)
            }
            Button("Keep my progress", role: .cancel) {}
        } message: {
            Text("Your saved progress for the \(selected)-piece puzzle will be replaced with a fresh board.")
        }
    }

    private func play(_ p: Puzzle) {
        model.activeGame = GameRoute(puzzleID: p.id, pieceCount: selected, mystery: p.isMystery)
    }
}

func redeemMessage(_ r: RedeemResult, _ c: PuzzleCollection) -> String {
    switch r {
    case .success: return "Unlocked “\(c.title)”. Enjoy!"
    case .alreadyUnlocked: return "You already own this collection."
    case .notEnoughCoins: return "You need more coins. Finish a few more puzzles to earn them."
    case .unknownCollection: return "This collection isn't available."
    }
}

private struct DownloadSection: View {
    @EnvironmentObject private var model: AppModel
    let puzzle: Puzzle

    var body: some View {
        let d = model.downloads[puzzle.id]
        let label: String = {
            switch d?.status {
            case nil: return "Not downloaded"
            case .queued?: return "Waiting to download…"
            case .downloading?: return "Downloading…"
            case .done?: return "Downloaded · plays offline"
            case .failed?: return "Download failed. Check your connection and try again."
            }
        }()
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.body)
            switch d?.status {
            case .done?:
                Button { model.removeDownload(puzzle.id) } label: { Label("Remove download", systemImage: "trash") }
                    .buttonStyle(BigButtonStyle(prominent: false))
            case .queued?, .downloading?:
                HStack { ProgressView(); Button("Cancel") { model.removeDownload(puzzle.id) }.frame(minHeight: 44) }
            default:
                Button { model.download(puzzle) } label: { Label("Download for offline play", systemImage: "icloud.and.arrow.down") }
                    .buttonStyle(BigButtonStyle(prominent: false))
            }
            Text("Removing a download keeps your saved progress.").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
    }
}
