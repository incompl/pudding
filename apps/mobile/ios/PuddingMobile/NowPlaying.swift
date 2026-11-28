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
                            StreamMeta(meta: meta, leading: true, inline: true)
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
                        StreamMeta(meta: meta)
                            .frame(width: max(0, proxy.size.width - 64), height: height, alignment: .top)
                            .position(x: proxy.size.width / 2, y: top + height / 2)
                    }
                }
            }
        }
        .background(Palette.bg)
        .tint(Palette.accent)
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
    init(meta: Content?, leading: Bool = false, inline: Bool = false) {
        self.meta = meta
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
/// back, forever, with desktop's mini player timing (updateMarquee and the
/// `marquee` keyframes): a second's wait before the first move, then each
/// sweep takes overflow / 25pt seconds (3s at least), resting at either end
/// for the first and last 12% of it and easing in and out between. Starts
/// over when `key` changes. With Reduce Motion on it truncates instead.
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
                    .offset(x: scrolls ? -overflow * progress(at: context.date) : 0)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
                    .clipped()
            }
            .onChange(of: key) { start = .now }
            .onChange(of: scrolls) { start = .now }
        }
    }

    /// 0 at the start of the line, 1 at its end.
    private func progress(at date: Date) -> CGFloat {
        let t = date.timeIntervalSince(start) - 1
        guard t > 0 else { return 0 }
        let sweep = max(3, overflow / 25)
        let iteration = (t / sweep).rounded(.down)
        let f = (t - iteration * sweep) / sweep
        let moving = min(1, max(0, (f - 0.12) / 0.76))
        // CSS ease-in-out is a cubic Bézier; smoothstep is close enough here.
        let eased = moving * moving * (3 - 2 * moving)
        // Alternate: odd sweeps run back.
        return Int(iteration) % 2 == 0 ? eased : 1 - eased
    }
}
