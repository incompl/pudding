import SwiftUI
import UIKit

/// The settings sheet. Like the station list, it has no NavigationStack or
/// toolbar (Liquid Glass); the header is drawn here instead.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var showing
    private var theme = Theme.shared
    let store: StationStore
    /// Shows "Copied" on the copy row for a moment.
    @State private var copied = false
    /// Stations read from the clipboard, awaiting Replace or Add.
    @State private var pasted: [Station]?
    @State private var nothingToPaste = false

    init(store: StationStore) {
        self.store = store
    }

    var body: some View {
        Form {
            Section {
                // A Group hands its modifiers to each row inside it.
                Group {
                    Toggle("Match System", isOn: Binding(
                        get: { theme.mode == .system },
                        set: { theme.setMatchSystem($0, showing: showing) }
                    ))
                    themeRow("Dark Theme", .dark)
                    themeRow("Light Theme", .light)
                }
                .listRowBackground(Palette.raised)
            } header: {
                Text("Appearance")
                    .foregroundStyle(Palette.muted)
            }
            Section {
                Group {
                    Button(action: copyStations) {
                        HStack {
                            Text("Copy M3U Playlist")
                                .foregroundStyle(Palette.fg)
                            Spacer()
                            if copied {
                                Text("Copied")
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    Button(action: pasteStations) {
                        Text("Paste M3U Playlist")
                            .foregroundStyle(Palette.fg)
                    }
                }
                .listRowBackground(Palette.raised)
            } header: {
                Text("Import / Export")
                    .foregroundStyle(Palette.muted)
            }
            // App Review wants the privacy policy reachable inside the app
            // (guideline 5.1.1(i)), not only on the App Store page.
            Section {
                Group {
                    linkRow("Documentation", "https://puddingisgood.com/documentation/iphone/")
                    linkRow("Privacy Policy", "https://puddingisgood.com/privacy/")
                }
                .listRowBackground(Palette.raised)
            } header: {
                Text("About")
                    .foregroundStyle(Palette.muted)
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(Palette.panel)
        .tint(Palette.accent)
        // Full height: with Stations added, it no longer fits at .medium.
        .presentationDetents([.large])
        .presentationBackground(Palette.panel)
        .confirmationDialog(
            pastedTitle,
            isPresented: Binding(get: { pasted != nil }, set: { if !$0 { pasted = nil } }),
            titleVisibility: .visible,
            presenting: pasted
        ) { stations in
            Button("Replace Station List", role: .destructive) {
                store.replace(with: stations)
            }
            let fresh = store.newStations(stations).count
            if fresh > 0 {
                Button(fresh == stations.count ? "Add to Station List" : "Add \(count(fresh, "New Station"))") {
                    store.add(contentsOf: stations)
                }
            }
        }
        .alert("No Stations Found", isPresented: $nothingToPaste) {
        } message: {
            Text("Copy an M3U playlist of stream URLs, then try again.")
        }
    }

    private var pastedTitle: String {
        guard let pasted else { return "" }
        return "Paste \(count(pasted.count, "Station"))"
    }

    private func count(_ n: Int, _ noun: String) -> String {
        "\(n) \(noun)\(n == 1 ? "" : "s")"
    }

    private func copyStations() {
        UIPasteboard.general.string = Stations.exportM3U(store.rows.map(\.station))
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    /// Reading the clipboard asks permission (iOS's paste prompt) each time.
    /// `hasStrings` doesn't, so a nil read after it means the user said
    /// Don't Allow: that gets no "No Stations Found", since they know why.
    /// Repeats are dropped here so the dialog's counts match what Replace
    /// and Add will do.
    private func pasteStations() {
        let board = UIPasteboard.general
        let hasText = board.hasStrings
        guard let text = board.string else {
            if !hasText { nothingToPaste = true }
            return
        }
        let stations = StationStore.distinct(Stations.parseM3U(text))
        if stations.isEmpty { nothingToPaste = true } else { pasted = stations }
    }

    /// Fixed sizes, like UIKit's navigation bar (see StationList's header).
    private var header: some View {
        ZStack {
            Text("Settings")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.fg)
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        // Opaque so the form doesn't show through when it scrolls under.
        .background(Palette.panel)
    }

    /// Opens in Safari; the arrow says it leaves the app.
    private func linkRow(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                Text(title)
                    .foregroundStyle(Palette.fg)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    /// A menu of one mode's themes. Toggles rather than a Picker so choosing
    /// the theme that's already checked still fires: when not matching the
    /// system, that's how you switch back to its mode, same as desktop.
    private func themeRow(_ title: String, _ scheme: ColorScheme) -> some View {
        let current = theme.accent(for: scheme)
        // Pinned to the other mode: this one's choice is saved but not in use,
        // like desktop leaving that group unselected.
        let inUse = theme.mode == .system || showing == scheme
        return LabeledContent(title) {
            Menu {
                ForEach(Theme.themes(for: scheme)) { t in
                    Toggle(isOn: Binding(
                        get: { t.id == current.id },
                        set: { _ in theme.select(scheme, id: t.id) }
                    )) {
                        Label {
                            Text(t.name)
                        } icon: {
                            Image(uiImage: Swatch.image(t))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    // Sized to the longest name so the label's frame never
                    // changes: the menu swaps the text mid-dismiss, and a
                    // longer name otherwise draws clipped to the old width.
                    ZStack(alignment: .trailing) {
                        ForEach(Theme.themes(for: scheme)) { t in
                            Text(t.name).hidden()
                        }
                        Text(current.name)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(inUse ? Palette.accent : Palette.muted)
            }
        }
        .foregroundStyle(Palette.fg)
    }
}

/// The accent as a single solid dot. Rendered as an original-color image so
/// the menu doesn't tint it.
private enum Swatch {
    static func image(_ theme: AccentTheme) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: 14, height: 14)
        return UIGraphicsImageRenderer(size: rect.size).image { _ in
            Palette.rgb(theme.accent).setFill()
            UIBezierPath(ovalIn: rect).fill()
        }
        .withRenderingMode(.alwaysOriginal)
    }
}
