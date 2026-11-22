import AVKit
import SwiftUI

/// The now-playing screen, after desktop's radio hero: station art (when the
/// station has an image), the station name, and the stream's song hung beneath
/// it, with play/pause below.
/// Pushed over the station list by hand rather than through a NavigationStack
/// (Liquid Glass; see StationList), so the back button and swipe back are ours.
struct NowPlaying: View {
    let player: Player.State
    let onPlayPause: () -> Void
    let onBack: () -> Void

    /// Scaled with Dynamic Type from their sizes at the default setting.
    @ScaledMetric(relativeTo: .title2) private var nameSize: CGFloat = 24
    /// Room for the hanging song and artist, which scale with the text.
    @ScaledMetric(relativeTo: .body) private var metaRoom: CGFloat = 72

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width - 64, geo.size.height * 0.5)
            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                if let image = artURL {
                    StationArt(url: image)
                        .frame(width: side, height: side)
                        .padding(.bottom, 24)
                    stationName
                    Spacer(minLength: 0)
                    // Room for the hanging metadata above the button.
                    Spacer().frame(height: metaRoom)
                } else {
                    // No art at all, not a placeholder, for a station without
                    // an image. The name is the anchor instead: centered
                    // between the header and the button, with the song hanging
                    // below it when it arrives.
                    stationName
                    Spacer(minLength: 0)
                }
                playPause
                    .padding(.bottom, 32)
            }
        }
        .background(Palette.bg)
        .tint(Palette.accent)
        // Swipe right from anywhere to go back, as iOS 26 does for pushed
        // screens. The screen follows the finger over the list, then either
        // finishes leaving or springs back.
        .offset(x: dragX)
        .gesture(swipeBack)
    }

    /// How far the screen has been dragged right.
    @State private var dragX: CGFloat = 0
    /// Set once per drag from its first movement: only a mostly-horizontal,
    /// rightward drag moves the screen, so vertical flicks don't.
    @State private var dragIsBack: Bool?

    private var swipeBack: some Gesture {
        DragGesture(minimumDistance: 10)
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

    private var stationName: some View {
        Text(player.station?.name ?? "")
            .font(.system(size: nameSize, weight: .semibold))
            .foregroundStyle(Palette.fg)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
            // Hangs below the name without taking part in the layout, so a
            // title can arrive, change or wrap without moving the art or the
            // name. Same as desktop's #now-playing-stream-meta.
            .overlay(alignment: .bottom) {
                StreamMeta(meta: meta)
                    .alignmentGuide(.bottom) { $0[.top] - 8 }
            }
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
        case .loading:
            .init(song: player.waitingLabel, artist: nil, isError: false)
        case .error:
            .init(song: player.error ?? "Couldn't play this station", artist: nil, isError: true)
        case .playing:
            player.song.map { .init(song: $0, artist: player.artist, isError: false) }
        case .stopped:
            nil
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
private struct StreamMeta: View {
    struct Content: Equatable {
        var song: String
        var artist: String?
        var isError: Bool
    }

    let meta: Content?
    @State private var shown: Content?
    @State private var visible: Bool
    @State private var swap: Task<Void, Never>?
    /// Errors are sentences, not titles: a narrower column breaks them into
    /// two balanced lines instead of one long line and a short tail.
    @ScaledMetric(relativeTo: .body) private var errorWidth: CGFloat = 220

    /// Starts already showing whatever is current, so on the push it's part of
    /// the screen's first frame and slides in with it. Filling it in from
    /// onAppear instead lands it in a later update, drawn in place while the
    /// screen slides under it.
    init(meta: Content?) {
        self.meta = meta
        _shown = State(initialValue: meta)
        _visible = State(initialValue: meta != nil)
    }

    var body: some View {
        VStack(spacing: 6) {
            if let shown {
                Text(shown.song)
                    .font(.body)
                    .foregroundStyle(shown.isError ? Palette.accent : Palette.fg)
                    .lineLimit(shown.isError ? 3 : 2)
                    .frame(maxWidth: shown.isError ? errorWidth : nil)
                if let artist = shown.artist {
                    Text(artist)
                        .font(.subheadline.italic())
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        // Copyable, as on desktop: long-press the song or artist for Copy.
        .textSelection(.enabled)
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
                shown = nil
            }
            return
        }
        if shown == nil {
            shown = next
            withAnimation(.easeInOut(duration: 0.6)) { visible = true }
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
