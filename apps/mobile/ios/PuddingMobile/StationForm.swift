import SwiftUI

/// The Add Station and Edit Station sheet. Like Settings, it has no
/// NavigationStack or toolbar (Liquid Glass); the header is drawn here instead.
struct StationForm: View {
    /// The station being edited, or nil to add a new one.
    let original: Station?
    let onSave: (Station) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var url: String
    @State private var image: String
    @FocusState private var focused: Field?
    /// The insecure-URL warning's icon, scaled with its text.
    @ScaledMetric(relativeTo: .footnote) private var warningIconSize: CGFloat = 24

    private enum Field { case name, url, image }

    init(editing original: Station? = nil, onSave: @escaping (Station) -> Void) {
        self.original = original
        self.onSave = onSave
        var filled = original
        #if DEBUG
        // A screenshot fixture can open Add Station part filled in.
        if original == nil { filled = Fixture.current?.draft }
        #endif
        _name = State(initialValue: filled?.name ?? "")
        _url = State(initialValue: filled?.url ?? "")
        _image = State(initialValue: filled?.image ?? "")
    }

    /// Only the stream URL is required. A blank name falls back to the URL,
    /// the same as an M3U entry without #EXTINF.
    private var station: Station? {
        guard let stream = Self.webURL(url) else { return nil }
        let title = name.trimmingCharacters(in: .whitespaces)
        let art = image.trimmingCharacters(in: .whitespaces)
        return Station(
            name: title.isEmpty ? stream : title,
            url: stream,
            image: art.isEmpty ? nil : art)
    }

    /// Invalid, or an edit that changes nothing.
    private var canSave: Bool { station != nil && station != original }

    /// A valid stream URL that starts out unencrypted.
    private var isPlainHTTP: Bool {
        Self.webURL(url).flatMap(URL.init(string:))?.scheme?.lowercased() == "http"
    }

    /// The trimmed text when it's an http(s) URL with a host, else nil.
    private static func webURL(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "https" || scheme == "http", u.host() != nil
        else { return nil }
        return s
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .focused($focused, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focused = .url }
                TextField("Stream URL", text: $url)
                    .focused($focused, equals: .url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focused = .image }
                TextField("Image URL (optional)", text: $image)
                    .focused($focused, equals: .image)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(save)
            } footer: {
                if isPlainHTTP {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: warningIconSize))
                        Text("This URL isn't secure. Pudding tries https first and uses http only if the station doesn't support it.")
                            .font(.footnote)
                    }
                    .foregroundStyle(Palette.muted)
                    .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 0, trailing: 0))
                }
            }
            .foregroundStyle(Palette.fg)
            .listRowBackground(Palette.raised)
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(Palette.panel)
        .tint(Palette.accent)
        .presentationDetents([.medium])
        .presentationBackground(Palette.panel)
        // A new station starts typing; an edit opens on what's there, the
        // way Contacts does, so the keyboard doesn't cover it.
        .onAppear { if original == nil && name.isEmpty { focused = .name } }
    }

    /// Fixed sizes, like UIKit's navigation bar (see StationList's header).
    private var header: some View {
        ZStack {
            Text(original == nil ? "Add Station" : "Edit Station")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.fg)
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.accent)
                Spacer()
                // An explicit style overrides the dimming .disabled gives.
                Button(original == nil ? "Add" : "Save", action: save)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(canSave ? Palette.accent : Palette.muted)
                    .disabled(!canSave)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        // Opaque so the form doesn't show through when it scrolls under.
        .background(Palette.panel)
    }

    private func save() {
        guard canSave, let station else { return }
        onSave(station)
        dismiss()
    }
}
