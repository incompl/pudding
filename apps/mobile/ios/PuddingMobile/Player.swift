import AVFoundation
import MediaPlayer
import UIKit

/// Radio playback through AVPlayer: background audio, lock-screen and Control
/// Center controls, and the stream's song title (see StreamLoader).
///
/// Live radio has no pause. "Pause" from the lock screen stops, and play starts
/// the station again, so it picks up live rather than replaying a stale buffer.
@MainActor
@Observable
final class Player: NSObject {
    static let shared = Player()

    enum Status {
        case stopped, loading, playing, error
    }

    struct State {
        var status: Status = .stopped
        var station: Station?
        var song: String?
        var artist: String?
        var error: String?
        /// Set once the station is heard, so a later wait for audio reads as
        /// the stream dropping rather than starting.
        var hasPlayed = false

        /// What to show while waiting for audio.
        var waitingLabel: String { hasPlayed ? "Reconnecting…" : "Connecting…" }
    }

    /// The one observed property; views read it straight off `Player.shared`.
    private(set) var state = State() {
        didSet { updateNowPlaying() }
    }

    #if DEBUG
    /// How many times Now Playing was sent, for tests: each send reaches an
    /// AirPlay receiver, which shows every one.
    @ObservationIgnored private(set) var nowPlayingWrites = 0
    /// Read by tests: AirPlay must send the audio from here (see init).
    var allowsExternalPlayback: Bool { player.allowsExternalPlayback }
    #endif

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var start: Task<Void, Never>?
    @ObservationIgnored private var itemStatus: NSKeyValueObservation?
    @ObservationIgnored private var timeControl: NSKeyValueObservation?
    @ObservationIgnored private var loadedRanges: NSKeyValueObservation?
    /// Feeds the current station to AVPlayer; nil for HLS or when stopped.
    @ObservationIgnored private var stream: StreamLoader?
    @ObservationIgnored private var artwork: (url: String, art: MPMediaItemArtwork?)?
    /// Set when a call or Siri interrupts playback, so it resumes afterwards.
    @ObservationIgnored private var resumeAfterInterruption = false

    private override init() {
        super.init()
        // AirPlay sends the audio from here, even to an Apple TV. Left on,
        // AVPlayer hands an Apple TV the item's URL to fetch itself, and a
        // `pudding-stream:` URL only opens through our StreamLoader, so it
        // spins forever. Sending it from here also keeps the song titles.
        player.allowsExternalPlayback = false
        // Reads the status when handled, not when observed.
        timeControl = player.observe(\.timeControlStatus) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.timeControlChanged() }
        }
        setUpRemoteCommands()
        let center = NotificationCenter.default
        center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            guard let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            let options = AVAudioSession.InterruptionOptions(
                rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.interrupted(type, options) }
        }
        // Headphones unplugged or Bluetooth gone: AVPlayer pauses itself so the
        // radio doesn't carry on out loud. Stop, so the next play rejoins live.
        center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Log.player.info("route change reason=\(reason ?? 999)")
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            else { return }
            MainActor.assumeIsolated { self?.stop() }
        }
        // The server closed the stream, or it broke partway through.
        center.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Log.player.info("didPlayToEnd")
            MainActor.assumeIsolated { self?.ended(item, error: nil) }
        }
        center.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
            Log.player.error(
                "failedToPlayToEnd: \(error.map { "\($0.domain) \($0.code) \($0.localizedDescription)" } ?? "no error", privacy: .public)")
            let message = (error ?? URLError(.networkConnectionLost) as NSError).localizedDescription
            MainActor.assumeIsolated { self?.ended(item, error: message) }
        }
        center.addObserver(
            forName: AVPlayerItem.playbackStalledNotification, object: nil, queue: .main
        ) { _ in
            Log.player.info("playbackStalled")
        }
        center.addObserver(
            forName: AVPlayerItem.newErrorLogEntryNotification, object: nil, queue: .main
        ) { note in
            guard let event = (note.object as? AVPlayerItem)?.errorLog()?.events.last else { return }
            Log.player.error(
                "item error log: \(event.errorDomain, privacy: .public) \(event.errorStatusCode) \(event.errorComment ?? "-", privacy: .public)")
        }
    }

    // MARK: Controls

    /// Opening the station that's on (tapping its row, or asking Siri for
    /// it) leaves it playing; any other starts.
    func open(_ station: Station) {
        let on = state.status == .playing || state.status == .loading
        if !(on && station.isSame(as: state.station)) { play(station) }
    }

    func play(_ station: Station) {
        Stations.setLastPlayed(station)
        // Resuming the same station keeps the last song up until the stream
        // sends its own, as desktop does; another station starts clean.
        let kept = station.isSame(as: state.station) ? state : State()
        halt()
        state = State(status: .loading, station: station, song: kept.song, artist: kept.artist)
        start = Task {
            do {
                let url = try await StreamURL.resolve(station.url)
                try Task.checkCancellation()
                try AVAudioSession.sharedInstance().setCategory(.playback)
                try AVAudioSession.sharedInstance().setActive(true)
                begin(item(for: url))
            } catch is CancellationError {
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    func stop() {
        halt()
        releaseSession()
    }

    /// Tears down playback but keeps the audio session, for switching stations
    /// and for interruptions, where the system has already taken the session.
    private func halt() {
        Log.player.info("halt from status=\(String(describing: self.state.status), privacy: .public)")
        start?.cancel()
        start = nil
        itemStatus = nil
        loadedRanges = nil
        stopStream()
        resumeAfterInterruption = false
        player.replaceCurrentItem(with: nil)
        // The song stays through a stop (the pause button), as on desktop:
        // pausing leaves what was playing on screen.
        if state.status != .stopped {
            state = State(
                status: .stopped, station: state.station, song: state.song, artist: state.artist)
        }
    }

    /// Gives the session back so other apps can play without interrupting a
    /// silent one. Apps that were interrupted get to decide whether to resume.
    /// After a long listen they usually stay paused, which is what people expect.
    private func releaseSession() {
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Swaps in an edited copy of the current station without touching
    /// playback: the stream is the same, or nothing is playing it.
    func relabel(_ station: Station) {
        Stations.setLastPlayed(station)
        state.station = station
    }

    #if DEBUG
    /// Shows `state` without playing anything, for screenshot fixtures.
    func stage(_ state: State) {
        self.state = state
    }
    #endif

    /// Play the last station again (lock screen play, end of an interruption).
    /// A play while it's already going is ignored: an Apple TV sends one when
    /// its player is opened, and restarting cut the audio for a few seconds.
    func resume() {
        guard state.status != .playing, state.status != .loading else { return }
        if let station = state.station { play(station) }
    }

    // MARK: AVPlayer

    private func begin(_ item: AVPlayerItem) {
        itemStatus = item.observe(\.status) { @Sendable [weak self] item, _ in
            Log.player.info(
                "item status=\(item.status.rawValue) error=\(item.error?.localizedDescription ?? "-", privacy: .public)")
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription ?? "Couldn't play this station"
            Task { @MainActor in
                // A failure from the station before this one arriving late.
                guard let self, self.player.currentItem === item else { return }
                self.fail(message)
            }
        }
        loadedRanges = item.observe(\.loadedTimeRanges) { @Sendable [weak self] item, _ in
            Task { @MainActor in self?.resumeIfBuffered(item) }
        }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    /// Audio buffered past the playhead that's enough to resume a stalled
    /// live stream.
    private static let resumeAhead: Double = 3

    /// AVPlayer resumes after a stall once it predicts it can play to the end
    /// without stalling again. A live stream arrives at exactly playback speed
    /// and its "end" is the made-up length StreamLoader gives it, so after the
    /// second stall in an item that prediction never comes true: it sat on
    /// minutes of buffered audio, "Reconnecting…" forever. A live stream has
    /// no end to reach, so resume on a few seconds of audio instead.
    private func resumeIfBuffered(_ item: AVPlayerItem) {
        guard item === player.currentItem,
              player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
              player.reasonForWaitingToPlay == .toMinimizeStalls
        else { return }
        let now = item.currentTime()
        guard let range = item.loadedTimeRanges.map(\.timeRangeValue)
                .first(where: { $0.containsTime(now) }),
              (range.end - now).seconds >= Self.resumeAhead
        else { return }
        Log.player.info("resuming with \((range.end - now).seconds)s buffered")
        player.playImmediately(atRate: 1)
    }

    private func timeControlChanged() {
        let item = player.currentItem
        Log.player.info(
            "timeControl=\(self.player.timeControlStatus.rawValue) reason=\(self.player.reasonForWaitingToPlay?.rawValue ?? "-", privacy: .public) status=\(String(describing: self.state.status), privacy: .public) item=\(item != nil) buffered=\(Self.buffered(item), privacy: .public) at=\(item?.currentTime().seconds ?? -1)")
        guard player.currentItem != nil, state.status != .error else { return }
        switch player.timeControlStatus {
        case .playing:
            // One write, so Now Playing is sent once (see streamTitle).
            var next = state
            next.status = .playing
            next.hasPlayed = true
            state = next
        case .waitingToPlayAtSpecifiedRate: state.status = .loading
        // We never pause AVPlayer, so this is the system: an interruption, a
        // route change, the stream ending or failing. Each has its own
        // notification, which knows which one it was. Stopping here raced them:
        // an interruption found the station already stopped and didn't resume,
        // and a failed stream was cleared before its error could show.
        case .paused: break
        @unknown default: break
        }
    }

    /// The loaded ranges, for the log: "start+duration" in seconds.
    private static func buffered(_ item: AVPlayerItem?) -> String {
        guard let ranges = item?.loadedTimeRanges, !ranges.isEmpty else { return "none" }
        return ranges.map {
            let r = $0.timeRangeValue
            return String(format: "%.1f+%.1f", r.start.seconds, r.duration.seconds)
        }.joined(separator: ",")
    }

    private func ended(_ item: AVPlayerItem?, error: String?) {
        guard let item, item === player.currentItem else { return }
        if let error { fail(error) } else { stop() }
    }

    private func fail(_ message: String) {
        Log.player.error("fail: \(message, privacy: .public)")
        halt()
        releaseSession()
        state = State(status: .error, station: state.station, error: message)
    }

    private func interrupted(
        _ type: AVAudioSession.InterruptionType,
        _ options: AVAudioSession.InterruptionOptions
    ) {
        Log.player.info(
            "interruption \(type == .began ? "began" : "ended", privacy: .public) shouldResume=\(options.contains(.shouldResume))")
        switch type {
        case .began:
            let wasPlaying = state.status == .playing || state.status == .loading
            halt()
            resumeAfterInterruption = wasPlaying
        case .ended:
            if resumeAfterInterruption && options.contains(.shouldResume) { resume() }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    // MARK: Lock screen and Control Center

    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
            return .success
        }
        for command in [center.pauseCommand, center.stopCommand] {
            command.addTarget { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
                return .success
            }
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.state.status == .stopped || self.state.status == .error {
                    self.resume()
                } else {
                    self.stop()
                }
            }
            return .success
        }
    }

    private func updateNowPlaying() {
        #if DEBUG
        nowPlayingWrites += 1
        #endif
        let center = MPNowPlayingInfoCenter.default()
        var art: MPMediaItemArtwork?
        if let image = state.station?.image {
            if artwork?.url == image { art = artwork?.art } else { loadArtwork(image) }
        }
        center.nowPlayingInfo = Self.nowPlayingInfo(state, artwork: art)
        guard state.station != nil else { return }
        center.playbackState = state.status == .playing || state.status == .loading
            ? .playing : .stopped
    }

    /// What the lock screen, Control Center and AirPlay receivers show, or nil
    /// with no station. With no song, the station name is the title.
    nonisolated static func nowPlayingInfo(_ state: State, artwork: MPMediaItemArtwork?) -> [String: Any]? {
        guard let station = state.station else { return nil }
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPMediaItemPropertyTitle: state.song ?? station.name,
            MPMediaItemPropertyArtist: state.artist ?? (state.song == nil ? "" : station.name),
            MPMediaItemPropertyAlbumTitle: station.name,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        return info
    }

    private func loadArtwork(_ image: String) {
        artwork = (image, nil)
        Task {
            guard let picture = await ImageCache.load(image),
                  artwork?.url == image
            else { return }
            artwork = (image, Self.artwork(picture))
            updateNowPlaying()
        }
    }

    /// Built outside the main actor on purpose: MediaPlayer calls the closure
    /// on its own queue, and a closure formed inside Player inherits main-actor
    /// isolation, which Swift 6 checks at runtime and traps on.
    ///
    /// Each request gets a fresh, plain bitmap at the size asked for. The cached
    /// picture is a decoded thumbnail (preparingThumbnail), which the lock
    /// screen shows but AirPlay to an Apple TV didn't: it showed a blank
    /// music note instead.
    nonisolated static func artwork(_ picture: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: picture.size) { @Sendable size in
            let scale = size.width > 0 && size.height > 0
                ? min(1, size.width / picture.size.width, size.height / picture.size.height)
                : 1
            let target = CGSize(width: (picture.size.width * scale).rounded(),
                                height: (picture.size.height * scale).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: target, format: format).image { _ in
                picture.draw(in: CGRect(origin: .zero, size: target))
            }
        }
    }
}

// MARK: Stream and song titles

extension Player {
    /// The item for a station: fed through a StreamLoader so the song titles
    /// come from the one download, or played by AVPlayer directly for HLS.
    private func item(for url: URL) -> AVPlayerItem {
        guard StreamLoader.handles(url) else { return AVPlayerItem(url: url) }
        let source = StreamLoader(url: url)
        source.start { [weak self, weak source] title in
            // A title from the station before this one arriving late.
            guard let self, let source, self.stream === source else { return }
            self.streamTitle(title)
        } onFailure: { [weak self, weak source] message in
            guard let self, let source, self.stream === source else { return }
            self.fail(message)
        }
        stream = source
        return AVPlayerItem(asset: source.asset())
    }

    private func stopStream() {
        stream?.cancel()
        stream = nil
    }

    private func streamTitle(_ raw: String) {
        guard state.status == .playing || state.status == .loading else { return }
        // One write to `state`: assigning the two fields straight onto it ran
        // its didSet twice, and AirPlay showed the new artist with the old
        // song before the right pair replaced it.
        state = state.titled(raw)
    }
}

extension Player.State {
    /// This state with a raw stream title cleaned and split into its artist
    /// and song, both set together.
    func titled(_ raw: String) -> Self {
        var next = self
        (next.artist, next.song) = StreamText.split(StreamText.clean(raw))
        return next
    }
}

/// What Now Playing shows under the station name: the song and artist, or
/// what it's waiting on, or why it stopped.
struct SongText: Equatable {
    var song: String
    var artist: String?
    var isError: Bool

    /// "Song - Artist", or just the song (or error) when there's no artist.
    var copyText: String {
        guard let artist, !isError else { return song }
        return "\(song) - \(artist)"
    }
}

extension Player.State {
    var songText: SongText? {
        switch status {
        case .loading where !hasPlayed && song != nil:
            // Resuming after a pause: the kept song stays put, rather than
            // giving way to "Connecting…" and coming back. It changes only if
            // the stream turns out to be on a different song by now.
            song.map { .init(song: $0, artist: artist, isError: false) }
        case .loading:
            .init(song: waitingLabel, artist: nil, isError: false)
        case .error:
            .init(song: error ?? "Couldn't play this station", artist: nil, isError: true)
        case .playing:
            song.map { .init(song: $0, artist: artist, isError: false) }
        case .stopped:
            // The last song, kept through a pause.
            song.map { .init(song: $0, artist: artist, isError: false) }
        }
    }
}

/// Some stations relay scraped playlists and send titles that were never
/// cleaned up for ICY: HTML entities still encoded ("&#23665;" for 山) and the
/// whole string wrapped in the source's quotes ("'Artist - Song'"). Ported from
/// desktop's cleanStreamText. Unknown entities are left as they are.
enum StreamText {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
    ]

    static func clean(_ raw: String) -> String {
        var s = raw.replacing(/&(#[xX]?[0-9a-fA-F]+|[a-zA-Z]+);/) { match in
            let body = match.1
            guard body.hasPrefix("#") else {
                return named[body.lowercased()] ?? String(match.0)
            }
            let hex = body.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
            let digits = body.dropFirst(hex ? 2 : 1)
            guard let cp = UInt32(digits, radix: hex ? 16 : 10), cp > 0,
                  let scalar = Unicode.Scalar(cp)
            else { return String(match.0) }
            return String(Character(scalar))
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2 && s.hasPrefix("'") && s.hasSuffix("'") {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// "Artist - Song" by convention; split on the first separator, keeping the
    /// whole string as the song when there's none. Same rule as desktop.
    static func split(_ title: String) -> (artist: String?, song: String?) {
        guard let sep = title.range(of: " - "), sep.lowerBound > title.startIndex else {
            return (nil, title.isEmpty ? nil : title)
        }
        let artist = title[..<sep.lowerBound].trimmingCharacters(in: .whitespaces)
        let song = title[sep.upperBound...].trimmingCharacters(in: .whitespaces)
        return (artist, song.isEmpty ? title : song)
    }
}

// MARK: Playlist links

/// AVPlayer can't open a .pls or plain .m3u, so those are fetched and the
/// stream URL inside is played instead. Ported from desktop's icy.rs.
///
/// Known gap: desktop also spots a playlist by its Content-Type when the URL
/// has no telling extension. That needs a request before every play, so it's
/// left out until a real station needs it.
enum StreamURL {
    private static let maxHops = 5

    static func resolve(_ string: String) async throws -> URL {
        guard var url = URL(string: string) else { throw PlayError("Not a valid URL") }
        for _ in 0..<maxHops {
            let ext = url.pathExtension.lowercased()
            guard ["pls", "m3u", "m3u8"].contains(ext) else { return url }
            let data = try await Fetch.data(from: url)
            let body = String(decoding: data.prefix(64 * 1024), as: UTF8.self)
            // Real HLS: AVPlayer plays it directly.
            if body.contains("#EXT-X-") { return url }
            guard let next = firstStream(in: body) else {
                throw PlayError("The playlist has no stream in it")
            }
            url = next
        }
        throw PlayError("Too many playlist redirects")
    }

    /// First stream URL in a PLS (`File1=…`) or M3U (bare line) body, https
    /// first when the playlist offers both.
    static func firstStream(in body: String) -> URL? {
        var found: [String] = []
        for raw in body.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("[") { continue }
            let candidate: String
            if let eq = line.firstIndex(of: "=") {
                let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
                guard key.hasPrefix("file") else { continue }  // TitleN=, LengthN=, …
                candidate = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            } else {
                candidate = line
            }
            if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") {
                found.append(candidate)
            }
        }
        let pick = found.first { $0.hasPrefix("https://") } ?? found.first
        return pick.flatMap(URL.init(string:))
    }
}

struct PlayError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
