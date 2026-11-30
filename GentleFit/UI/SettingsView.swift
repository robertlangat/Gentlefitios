import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsKey.tapToPlace) private var tapToPlace = false
    @AppStorage(SettingsKey.sound) private var sound = true
    @AppStorage(SettingsKey.vibration) private var vibration = true
    @AppStorage(SettingsKey.background) private var background = BoardBackground.neutral.rawValue

    var body: some View {
        Form {
            Section("Playing") {
                Toggle(isOn: $tapToPlace) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tap-to-place").font(.headline)
                        Text("Tap a piece, then tap the spot where it goes. Handy if dragging is difficult.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 56)
                Toggle(isOn: $sound) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sounds").font(.headline)
                        Text("A soft click when a piece fits.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 56)
                Toggle(isOn: $vibration) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vibration").font(.headline)
                        Text("A gentle tap when a piece fits.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 56)
                Text("Text size follows your iPhone's Text Size setting.").font(.footnote).foregroundStyle(.secondary)
            }

            Section("Board background") {
                Picker("Board background", selection: $background) {
                    ForEach(BoardBackground.allCases) { b in Text(b.label).tag(b.rawValue) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Section("Ads & privacy") {
                Text("Ads help keep GentleFit Jigsaw free. They never appear on the puzzle board while you play.")
                    .font(.body)
                PrivacyChoicesButton(ads: model.ads)
            }

            Section("About") {
                NavigationLink("Terms of Use") { DocumentView(doc: "terms") }.frame(minHeight: 48)
                NavigationLink("Privacy Policy") { DocumentView(doc: "privacy") }.frame(minHeight: 48)
                NavigationLink("Image credits & licences") { DocumentView(doc: "credits") }.frame(minHeight: 48)
                Text("GentleFit Jigsaw \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")\nNo account needed. Coins can't be bought.\nPuzzle catalog: \(model.catalogDescription)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .safeAreaInset(edge: .bottom) { BannerSlot(ads: model.ads) }
    }
}

private struct PrivacyChoicesButton: View {
    @ObservedObject var ads: AdsManager
    var body: some View {
        if ads.privacyOptionsRequired {
            Button("Privacy choices for ads") { Task { await ads.presentPrivacyOptions() } }
                .frame(minHeight: 48)
        }
    }
}

/// Shows the bundled Terms / Privacy text (simple Markdown) or the credits list.
struct DocumentView: View {
    let doc: String
    @State private var lines: [String] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix("# ") {
                        Text(line.dropFirst(2)).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    } else if line.hasPrefix("## ") {
                        Text(line.dropFirst(3)).font(.title3.weight(.semibold)).padding(.top, 6).accessibilityAddTraits(.isHeader)
                    } else if line.hasPrefix("- ") {
                        Text("•  " + line.dropFirst(2).replacingOccurrences(of: "**", with: "")).font(.body)
                    } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(line.replacingOccurrences(of: "**", with: "")).font(.body)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(doc == "terms" ? "Terms of Use" : doc == "privacy" ? "Privacy Policy" : "Image credits")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lines = load().components(separatedBy: "\n") }
    }

    private func load() -> String {
        if doc == "terms" || doc == "privacy" {
            guard let url = Bundle.main.url(forResource: doc, withExtension: "md", subdirectory: "Legal"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return "This document couldn't be opened." }
            return text
        }
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Puzzles"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(BundledManifest.self, from: data) else { return "Credits couldn't be opened." }
        var out = "# Built-in pictures\nEvery built-in picture was created for GentleFit Jigsaw and is dedicated to the public domain (CC0 1.0). Online puzzles show their own credit on the puzzle's page.\n"
        for p in m.puzzles {
            let name = p.kind == "mystery" ? "Mystery picture (\(p.id))" : p.title
            out += "- **\(name)** — \(p.author), \(p.license)\n"
        }
        out += "## Sounds\nThe snap and completion sounds were synthesised for this app and are also CC0."
        return out
    }
}
