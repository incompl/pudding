import SwiftUI
import UIKit

/// The settings sheet. Like the station list, it has no NavigationStack or
/// toolbar (Liquid Glass); the header is drawn here instead.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var showing
    private var theme = Theme.shared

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
        .presentationDetents([.medium])
        .presentationBackground(Palette.panel)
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
