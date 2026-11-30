import SwiftUI

/// Thumbnail for a puzzle. Mystery pictures are never decoded here unless
/// `revealMystery` is true (only after the player has finished them).
struct PuzzleThumbnail: View {
    @EnvironmentObject private var model: AppModel
    let puzzle: Puzzle
    var revealMystery = false
    var locked = false
    @State private var image: UIImage?

    private var hidden: Bool { puzzle.isMystery && !revealMystery }

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.secondarySystemBackground))
            if hidden {
                MysteryArt()
            } else if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ProgressView()
            }
            if locked {
                Color.black.opacity(0.45)
                Image(systemName: "lock.fill").font(.system(size: 36)).foregroundStyle(.white)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
        .task(id: "\(puzzle.id)-\(hidden)") {
            guard !hidden else { image = nil; return }
            if let cached = model.images.cachedThumbnail(puzzle.id) { image = cached; return }
            image = await model.images.thumbnail(puzzle)
        }
    }
}

/// Original placeholder art for mystery puzzles — reveals nothing about the picture.
struct MysteryArt: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.23, green: 0.29, blue: 0.42), Color(red: 0.42, green: 0.29, blue: 0.48),
                                Color(red: 0.23, green: 0.42, blue: 0.42)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "sparkles").font(.system(size: 44)).foregroundStyle(.white.opacity(0.9)))
    }
}

struct PuzzleCard: View {
    let puzzle: Puzzle
    let subtitle: String?
    var revealMystery = false
    var locked = false

    private var title: String { puzzle.isMystery && !revealMystery ? "Mystery puzzle" : puzzle.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PuzzleThumbnail(puzzle: puzzle, revealMystery: revealMystery, locked: locked)
            Text(title).font(.headline).lineLimit(2).foregroundStyle(.primary)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.systemBackground)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(.separator), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, subtitle, locked ? "locked" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

struct InfoBanner: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").accessibilityHidden(true)
            Text(text).font(.body).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.terracotta.opacity(0.14)))
    }
}

struct CoinBadge: View {
    let balance: Int
    var body: some View {
        // HStack rather than Label: toolbars collapse Labels to icon-only.
        HStack(spacing: 6) {
            Image(systemName: "star.circle.fill").foregroundStyle(Theme.terracotta)
            Text("\(balance)").monospacedDigit()
        }
            .font(.headline)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Theme.terracotta.opacity(0.16)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(balance) coins")
    }
}

/// Large, clearly labelled primary button.
struct BigButtonStyle: ButtonStyle {
    var prominent = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 12)
            .foregroundStyle(prominent ? Color.white : Theme.sage)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(prominent ? Theme.sage : Theme.sage.opacity(0.12))
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
