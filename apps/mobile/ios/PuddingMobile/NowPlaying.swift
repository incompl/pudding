import AVKit
import SwiftUI
import UIKit

/// The now-playing screen, after desktop's radio hero: station art (when the
/// station has an image), the station name, and the stream's song hung beneath
/// it, with play/pause below.
/// Pushed over the station list by hand rather than through a NavigationStack
/// (Liquid Glass; see StationList), so the back button and swipe back are ours.
struct NowPlaying: View {
    let player: Player.State
    let onPlayPause: () -> Void
    let onBack: () -> Void

    /// Room for the hanging song and artist, which scale with the text.
    @ScaledMetric(relativeTo: .title2) private var metaRoom: CGFloat = 96
    /// Landscape's play/pause, measured: the text beside the art keeps clear
    /// of it. `buttonDrop` is how far it hangs below the art's bottom edge.
    @State private var buttonHeight: CGFloat = 0
    private let buttonDrop: CGFloat = 5
    /// The song open in the full-title sheet. Kept here rather than in
    /// StreamMeta so a rotation, which swaps portrait's StreamMeta for
    /// landscape's, doesn't close it.
    @State private var expanded: StreamMeta.Content?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width - 64, geo.size.height * 0.5)
            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                if let image = artURL, geo.size.width > geo.size.height {
                    // Landscape: the art on the left and, beside it, the name
                    // and song, left aligned, and play/pause on the art's
                    // bottom edge. With no button row underneath, the art
                    // takes the whole height below the header.
                    let wideSide = max(0, min(geo.size.height - 44 - 16 - 24,
                                              geo.size.width * 0.45))
                    HStack(spacing: 24) {
                        StationArt(url: image)
                            .frame(width: wideSide, height: wideSide)
                        // The name and song centered against the art, as if
                        // the button weren't there. As in desktop's mini
                        // player, the song takes part in the layout here: with
                        // none the name centers alone, and the first title
                        // moves it up once. Song and artist are a line each,
                        // so later titles swap in without moving it. The
                        // bottom spacer keeps the button's room: centered
                        // text stays clear of it, and only text tall enough
                        // to reach it (large Dynamic Type) is pushed up.
                        VStack(alignment: .leading, spacing: 0) {
                            Spacer(minLength: 0)
                            nameText(leading: true)
                            StreamMeta(meta: meta, leading: true, inline: true) { expanded = $0 }
                            Spacer(minLength: max(0, buttonHeight - buttonDrop + 12))
                        }
                        .frame(height: wideSide)
                        // Play/pause sits on the art's bottom edge. The
                        // symbol has empty space around its circle, so it's
                        // shifted to put the circle's ink on the name's left
                        // edge and the art's bottom edge (measured on a 3x
                        // screen: 16px in from the left, 15px up).
                        .overlay(alignment: .bottomLeading) {
                            playPause
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonHeight = $0 }
                                .offset(x: -16.0 / 3, y: buttonDrop)
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                } else if let image = artURL {
                    StationArt(url: image)
                        .frame(width: side, height: side)
                        .padding(.bottom, 24)
                    stationName
                    Spacer(minLength: 0)
                    // Room for the hanging metadata above the button.
                    Spacer().frame(height: metaRoom)
                    playPause
                        .anchorPreference(key: MetaBounds.self, value: .bounds) { .init(button: $0) }
                        .padding(.bottom, 32)
                } else {
                    // No art at all, not a placeholder, for a station without
                    // an image. The name is the anchor instead: centered
                    // between the header and the button, with the song hanging
                    // below it when it arrives.
                    stationName
                    Spacer(minLength: 0)
                    playPause
                        .anchorPreference(key: MetaBounds.self, value: .bounds) { .init(button: $0) }
                        .padding(.bottom, 32)
                }
            }
            // Portrait's song, hung below the name without taking part in the
            // layout, so a title can arrive, change or wrap without moving the
            // art or the name (desktop's #now-playing-stream-meta). It has all
            // the room down to the button, as many lines as fit, and only runs
            // out into "…" past that. The name and button report where they
            // landed, so this is placed in the same layout pass.
            .overlayPreferenceValue(MetaBounds.self) { bounds in
                GeometryReader { proxy in
                    if let name = bounds.name, let button = bounds.button {
                        let top = proxy[name].maxY + nameToSong
                        let height = max(0, proxy[button].minY - 12 - top)
                        StreamMeta(meta: meta) { expanded = $0 }
                            .frame(width: max(0, proxy.size.width - 64), height: height, alignment: .top)
                            .position(x: proxy.size.width / 2, y: top + height / 2)
                    }
                }
            }
        }
        .background(Palette.bg)
        .tint(Palette.accent)
        .sheet(isPresented: Binding(get: { expanded != nil }, set: { if !$0 { expanded = nil } })) {
            if let expanded {
                SongDetail(snapshot: expanded,
                           current: player.status == .playing ? meta : nil,
                           stationName: player.station?.name ?? "")
            }
        }
        // Swipe right from anywhere to go back, as iOS 26 does for pushed
        // screens. The screen follows the finger over the list, then either
        // finishes leaving or springs back.
        .offset(x: dragX)
        .gesture(swipeBack)
        // A drag the system cancels (Home, Control Center, a call) never
        // reaches onEnded, so it would leave the screen part-way over the
        // list. The gesture state resets either way; finding the drag still
        // set when it does means it was cancelled, and it springs back.
        .onChange(of: swipeTracking) { _, tracking in
            guard !tracking, dragIsBack != nil else { return }
            dragIsBack = nil
            withAnimation(.spring(duration: 0.3)) { dragX = 0 }
        }
    }

    /// True while swipeBack is in progress, ended or cancelled.
    @GestureState private var swipeTracking = false

    /// How far the screen has been dragged right.
    @State private var dragX: CGFloat = 0
    /// Set once per drag from its first movement: only a mostly-horizontal,
    /// rightward drag moves the screen, so vertical flicks don't.
    @State private var dragIsBack: Bool?

    private var swipeBack: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($swipeTracking) { _, tracking, _ in tracking = true }
            .onChanged { drag in
                let t = drag.translation
                if dragIsBack == nil { dragIsBack = t.width > abs(t.height) }
                guard dragIsBack == true else { return }
                dragX = max(0, t.width)
            }
            .onEnded { drag in
                defer { dragIsBack = nil }
                guard dragIsBack == true else { return }
                let width = UIScreen.main.bounds.width
                // Past a third of the way, or flicked hard enough to get past
                // halfway on momentum.
                if dragX > width / 3 || drag.predictedEndTranslation.width > width / 2 {
                    onBack()
                } else {
                    withAnimation(.spring(duration: 0.3)) { dragX = 0 }
                }
            }
    }

    private var header: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            Spacer()
            // The system centers its icon in the box, where the chevron sits
            // at its box's leading edge. Shifted so the icon's ink is as far
            // from the right edge as the chevron's is from the left (measured:
            // 17.5pt vs 29pt), and down half a point to share the chevron's
            // vertical center.
            RoutePicker()
                .frame(width: 44, height: 44)
                .offset(x: 11.5, y: 0.5)
        }
        .foregroundStyle(Palette.accent)
        .padding(.horizontal, 16)
    }

    /// Centered under the art in portrait; `leading` beside it in landscape.
    /// The least of the three lines: a label over the song, which is what
    /// changes and what the screen is for. The art already says which
    /// station it is. Full strength while it's alone, fading to muted as
    /// the song fades in below it (StreamMeta's 0.6s) and back when it goes.
    private func nameText(leading: Bool = false) -> some View {
        Text(player.station?.name ?? "")
            .font(.body.weight(.medium))
            .foregroundStyle(meta == nil ? Palette.fg : Palette.muted)
            .animation(.easeInOut(duration: 0.6), value: meta == nil)
            .multilineTextAlignment(leading ? .leading : .center)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .center)
    }

    /// The name in portrait, reporting where it is so the song can hang below
    /// it (see the overlay in `body`).
    private var stationName: some View {
        nameText()
            .anchorPreference(key: MetaBounds.self, value: .bounds) { .init(name: $0) }
            .padding(.horizontal, 32)
    }

    private var artURL: String? {
        guard let image = player.station?.image, !image.isEmpty else { return nil }
        return image
    }

    /// Live radio has no real pause: "pause" stops, and play rejoins live.
    private var isOn: Bool { player.status == .playing || player.status == .loading }

    private var playPause: some View {
        Button(action: onPlayPause) {
            Image(systemName: isOn ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(Palette.accent)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(isOn ? "Pause" : "Play")
    }

    private var meta: StreamMeta.Content? {
        switch player.status {
        case .loading where !player.hasPlayed && player.song != nil:
            // Resuming after a pause: the kept song stays put, rather than
            // giving way to "Connecting…" and coming back. It changes only if
            // the stream turns out to be on a different song by now.
            player.song.map { .init(song: $0, artist: player.artist, isError: false) }
        case .loading:
            .init(song: player.waitingLabel, artist: nil, isError: false)
        case .error:
            .init(song: player.error ?? "Couldn't play this station", artist: nil, isError: true)
        case .playing:
            player.song.map { .init(song: $0, artist: player.artist, isError: false) }
        case .stopped:
            // The last song, kept through a pause.
            player.song.map { .init(song: $0, artist: player.artist, isError: false) }
        }
    }
}

/// The system AirPlay button: it draws the icon, opens the route sheet, and
/// moves AVPlayer to whatever is picked. Only the colors are ours, and they're
/// set on every update so a theme change reaches it.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        let accent = UIColor(Palette.accent)
        picker.tintColor = accent
        picker.activeTintColor = accent
    }
}

private struct StationArt: View {
    let url: String?

    var body: some View {
        // Fit, not fill: station logos come in every shape. The frame is fixed
        // by the caller so a logo loading in doesn't move the name.
        // Placeholder and image are both always there, and the image fades in
        // over the placeholder when it arrives. Swapping one view for the
        // other with `if let` inserts a view, and one inserted while the
        // screen slides in is drawn in place instead of riding along.
        StationImage(url: url) { image in
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Palette.muted.opacity(0.2))
                    .overlay {
                        Image(systemName: "radio")
                            .font(.system(size: 48))
                            .foregroundStyle(Palette.muted)
                    }
                    .animation(.easeInOut(duration: 0.25)) { $0.opacity(image == nil ? 1 : 0) }
                // Only the fade is animated. The stand-in pixel fills the
                // square and a logo fits to its own shape, so animating the
                // whole view would also shrink the logo into place.
                Image(uiImage: image ?? UIImage.clearPixel).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .animation(.easeInOut(duration: 0.25)) { $0.opacity(image == nil ? 0 : 1) }
            }
        }
        // A logo, or a placeholder radio; the name below says which station.
        .accessibilityHidden(true)
    }
}

/// The song and artist under the station name. Fades in when the first title
/// arrives; a change fades out, swaps while invisible, then fades in, with the
/// same timings as desktop (250ms out, 600ms in). Going away (pause, stop)
/// fades out the way it came in, over 600ms, keeping the text until it's gone.
/// Where portrait's name and play button landed, for hanging the song
/// between them.
private struct MetaBounds: PreferenceKey {
    var name: Anchor<CGRect>?
    var button: Anchor<CGRect>?

    static let defaultValue = MetaBounds()
    static func reduce(value: inout MetaBounds, nextValue: () -> MetaBounds) {
        let next = nextValue()
        value.name = next.name ?? value.name
        value.button = next.button ?? value.button
    }
}

/// The gaps from the station name down to the song, and from the song down to
/// the artist.
private let nameToSong: CGFloat = 3
private let songToArtist: CGFloat = 3

private struct StreamMeta: View {
    struct Content: Equatable {
        var song: String
        var artist: String?
        var isError: Bool

        /// "Song - Artist", or just the song (or error) when there's no artist.
        var copyText: String {
            guard let artist, !isError else { return song }
            return "\(song) - \(artist)"
        }
    }

    let meta: Content?
    /// Called with the song when a truncated (or, beside the art, scrolling)
    /// title is tapped, to open it in full.
    let onExpand: (Content) -> Void
    @State private var shown: Content?
    @State private var visible: Bool
    @State private var swap: Task<Void, Never>?
    /// Errors are sentences, not titles: a narrower column breaks them into
    /// two balanced lines instead of one long line and a short tail.
    @ScaledMetric(relativeTo: .body) private var errorWidth: CGFloat = 220

    /// Left aligned beside the art in landscape; centered otherwise.
    let leading: Bool
    /// Set when the block takes part in the layout (landscape) instead of
    /// hanging: 6pt below the name while it has text, no room at all when it
    /// has none. Song and artist get one line each, the artist's kept even
    /// when there's none, so the block is the same height for every title and
    /// the name never moves on a song change. Errors still wrap.
    let inline: Bool

    /// Starts already showing whatever is current, so on the push it's part of
    /// the screen's first frame and slides in with it. Filling it in from
    /// onAppear instead lands it in a later update, drawn in place while the
    /// screen slides under it.
    init(meta: Content?, leading: Bool = false, inline: Bool = false,
         onExpand: @escaping (Content) -> Void) {
        self.meta = meta
        self.onExpand = onExpand
        self.leading = leading
        self.inline = inline
        _shown = State(initialValue: meta)
        _visible = State(initialValue: meta != nil)
    }

    var body: some View {
        VStack(alignment: leading ? .leading : .center, spacing: songToArtist) {
            if let shown {
                if inline && !shown.isError {
                    // One line each, scrolling when too long, as in desktop's
                    // mini player.
                    Marquee(key: shown.song) {
                        Text(shown.song)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Palette.fg)
                    }
                } else {
                    // As many lines as the room below the name allows.
                    // Errors are sentences, not titles: body size.
                    Text(shown.song)
                        .font(shown.isError ? .body : .title2.weight(.semibold))
                        .foregroundStyle(shown.isError ? Palette.accent : Palette.fg)
                        // Aligned within the column too, or a sentence
                        // shorter than it sits centered, indented from the
                        // name beside the art.
                        .frame(maxWidth: shown.isError ? errorWidth : nil,
                               alignment: leading ? .leading : .center)
                }
                if let artist = shown.artist {
                    if inline {
                        Marquee(key: artist) {
                            Text(artist)
                                .font(.body.italic())
                                .foregroundStyle(Palette.fg)
                        }
                    } else {
                        // Served first, so a long song can't squeeze out
                        // who it's by.
                        Text(artist)
                            .font(.body.italic())
                            .foregroundStyle(Palette.fg)
                            .layoutPriority(1)
                    }
                } else if inline && !shown.isError {
                    Text(" ").font(.body.italic()).hidden()
                }
            }
        }
        .multilineTextAlignment(leading ? .leading : .center)
        // Inline it's always its full height; hanging, it fits the room given.
        .fixedSize(horizontal: false, vertical: inline)
        // Whether any of it is cut off: the same text laid out with all the
        // room it wants, against what it got. Hanging, it wraps to the same
        // width and only the height can run out; inline, each line is one
        // line and only the width can.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { shownSize = $0 }
        .background {
            if let shown, !shown.isError {
                VStack(spacing: songToArtist) {
                    Text(shown.song).font(.title2.weight(.semibold))
                    if let artist = shown.artist {
                        Text(artist).font(.body.italic())
                    }
                }
                .fixedSize(horizontal: inline, vertical: true)
                .hidden()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { fullSize = $0 }
            }
        }
        // Tap a cut-off title to read it all. Errors are short sentences
        // with their own wrapping, and aren't titles anyway.
        .contentShape(Rectangle())
        .onTapGesture {
            guard truncated, let shown else { return }
            onExpand(shown)
        }
        .accessibilityActions {
            if truncated, let shown {
                Button("Show Full Title") { onExpand(shown) }
            }
        }
        .frame(height: inline && shown == nil ? 0 : nil, alignment: .top)
        .padding(.top, inline && shown != nil ? nameToSong : 0)
        // Long-press for Copy: song and artist together, as plain text, rather
        // than textSelection's one Text at a time (and rich text at that).
        .contextMenu {
            if let shown {
                Button("Copy", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = shown.copyText
                }
            }
        }
        .opacity(visible ? 1 : 0)
        .onChange(of: meta) { _, next in show(next) }
    }

    @State private var shownSize: CGSize = .zero
    @State private var fullSize: CGSize = .zero

    private var truncated: Bool {
        guard let shown, !shown.isError else { return false }
        return fullSize.height > shownSize.height + 0.5
            || fullSize.width > shownSize.width + 0.5
    }

    private func show(_ next: Content?) {
        swap?.cancel()
        guard let next else {
            guard shown != nil else { return }
            withAnimation(.easeInOut(duration: 0.6)) { visible = false }
            swap = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                // Animated so, when inline, the name slides back to center
                // rather than jumping.
                withAnimation(.easeInOut(duration: 0.3)) { shown = nil }
            }
            return
        }
        if shown == nil {
            // One animation for both, so when inline the name moves up as the
            // song fades in.
            withAnimation(.easeInOut(duration: 0.6)) {
                shown = next
                visible = true
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.25)) { visible = false }
        swap = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            shown = next
            withAnimation(.easeInOut(duration: 0.6)) { visible = true }
        }
    }
}

/// One line that, when too long for its width, scrolls to show its end and
/// back, forever: a fixed rest at either end, then a short ramp up to a
/// constant speed and a short ramp back down. Unlike desktop's mini player,
/// whose rests and duration scale with the overflow, a long line here moves
/// no slower and rests no longer than a short one. Starts over when `key`
/// changes. With Reduce Motion on it truncates instead.
private struct Marquee<Content: View>: View {
    let key: String
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var start = Date.now

    private var overflow: CGFloat { textWidth - boxWidth }
    private var scrolls: Bool {
        #if DEBUG
        // Held at its start for screenshots, where a line that never stops
        // moving would never settle into a capture.
        if Fixture.current != nil { return false }
        #endif
        return overflow > 1 && !reduceMotion
    }

    var body: some View {
        if reduceMotion {
            content.lineLimit(1)
        } else {
            TimelineView(.animation(paused: !scrolls)) { context in
                content
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                    .offset(x: scrolls ? -distance(at: context.date) : 0)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
                    .clipped()
            }
            .onChange(of: key) { start = .now }
            .onChange(of: scrolls) { start = .now }
        }
    }

    /// Points per second once up to speed.
    private static var speed: CGFloat { 50 }
    /// Seconds to get up to speed, and to slow back down.
    private static var ramp: CGFloat { 0.5 }
    /// Seconds resting at either end.
    private static var rest: CGFloat { 1.5 }

    /// How far the line has moved left: 0 at its start, `overflow` at its end.
    private func distance(at date: Date) -> CGFloat {
        let d = overflow
        // A move too short to reach full speed ramps up and straight back
        // down, peaking lower.
        let accel = Self.speed / Self.ramp
        let r = min(Self.ramp, (d / accel).squareRoot())
        let peak = accel * r
        let move = d / peak + r
        let leg = Self.rest + move
        let t = CGFloat(date.timeIntervalSince(start))
        let iteration = (t / leg).rounded(.down)
        let m = t - iteration * leg - Self.rest
        let x: CGFloat
        if m <= 0 { x = 0 }
        else if m < r { x = accel * m * m / 2 }
        else if m < move - r { x = peak * r / 2 + peak * (m - r) }
        else { x = d - accel * (move - m) * (move - m) / 2 }
        // Alternate: odd legs run back.
        return Int(iteration) % 2 == 0 ? x : d - x
    }
}

/// The whole song and artist, for titles too long for Now Playing: some
/// stations pack in where the record was found and what it sounds like. Holds
/// the song it was opened on, so a change on the station doesn't take the text
/// away mid-read; the new song is offered at the bottom instead, a tap away.
/// Selectable, for copying part of it, with Copy for all of it.
private struct SongDetail: View {
    let current: StreamMeta.Content?
    let stationName: String

    @Environment(\.dismiss) private var dismiss
    @State private var shown: StreamMeta.Content
    @State private var copied = false

    init(snapshot: StreamMeta.Content, current: StreamMeta.Content?, stationName: String) {
        self.current = current
        self.stationName = stationName
        _shown = State(initialValue: snapshot)
    }

    /// A newer song than the one shown, once the station has moved on.
    private var newer: StreamMeta.Content? {
        guard let current, !current.isError, current != shown else { return nil }
        return current
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: songToArtist) {
                Text(shown.song)
                    .font(.title2.weight(.semibold))
                if let artist = shown.artist {
                    Text(artist)
                        .font(.body.italic())
                }
            }
            .foregroundStyle(Palette.fg)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let newer {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { shown = newer }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Now playing")
                            .font(.footnote)
                            .foregroundStyle(Palette.muted)
                        Text(newer.copyText)
                            .font(.body)
                            .foregroundStyle(Palette.accent)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Palette.panel)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: newer)
        .background(Palette.panel)
        .tint(Palette.accent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
    }

    /// Fixed sizes, like StationForm's header.
    private var header: some View {
        ZStack {
            Text(stationName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.fg)
                .lineLimit(1)
                .padding(.horizontal, 80)
            HStack {
                Button(copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = shown.copyText
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                }
                .font(.system(size: 17))
                .foregroundStyle(Palette.accent)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(Palette.panel)
    }
}
