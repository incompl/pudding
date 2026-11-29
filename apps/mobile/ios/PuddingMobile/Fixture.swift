import SwiftUI
import UIKit

/// A staged app state for screenshots: the station list, the player, and which
/// screen is up, read from a JSON file at launch so the screenshot runner
/// (scripts/screenshots) can photograph the app with mock data and no network.
/// Debug builds only, and only when launched with `PUDDING_FIXTURE` set to the
/// file's path; otherwise `current` is nil and the app is unchanged.
///
/// Nothing staged is saved: the stations aren't written back, and the player
/// never touches AVPlayer, the audio session or the network. The theme isn't
/// in here because launch arguments already reach it: `-themeMode light`
/// lands in UserDefaults' argument domain, which `Theme` reads without saving.
#if DEBUG
struct Fixture: Decodable {
    enum Screen: String, Decodable {
        case list, nowPlaying, settings, add, edit
    }

    struct PlayerState: Decodable {
        var status: String
        /// Index into `stations`.
        var station: Int
        var song: String?
        var artist: String?
        var error: String?
        var hasPlayed: Bool?
    }

    var stations: [Station]
    /// Image URL → local file. Station images keep web URLs (they show in the
    /// Edit Station form), and the cache is seeded from these files instead.
    var images: [String: String]?
    var player: PlayerState?
    var screen: Screen?
    /// Index into `stations` of the one open in Edit Station.
    var editStation: Int?
    /// What's already typed into Add Station.
    var draft: Station?
    var editMode: Bool?
    var query: String?
    /// "landscape" turns the window on its side; the simulator has no way to
    /// rotate the device from the command line, so the app asks for it.
    var orientation: String?

    static let current: Fixture? = {
        guard let path = ProcessInfo.processInfo.environment["PUDDING_FIXTURE"] else { return nil }
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return try JSONDecoder().decode(Fixture.self, from: data)
        } catch {
            fatalError("PUDDING_FIXTURE \(path): \(error)")
        }
    }()

    /// Everything that has to be in place before the first frame.
    @MainActor
    static func stage() {
        guard let fixture = current else { return }
        for (url, path) in fixture.images ?? [:] {
            guard let image = UIImage(contentsOfFile: path) else {
                fatalError("PUDDING_FIXTURE image \(path) didn't load")
            }
            ImageCache.seed(url, image)
        }
        if let p = fixture.player {
            Player.shared.stage(Player.State(
                status: Player.Status(fixture: p.status),
                station: fixture.stations[p.station],
                song: p.song,
                artist: p.artist,
                error: p.error,
                hasPlayed: p.hasPlayed ?? (p.status == "playing")))
        }
    }
}

extension Fixture {
    /// Rotates the window, once it exists, for a landscape fixture.
    @MainActor
    static func orient() {
        guard current?.orientation == "landscape" else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
                fatalError("PUDDING_FIXTURE couldn't rotate to landscape: \(error)")
            }
        }
    }
}

private extension Player.Status {
    init(fixture name: String) {
        switch name {
        case "stopped": self = .stopped
        case "loading": self = .loading
        case "playing": self = .playing
        case "error": self = .error
        default: fatalError("PUDDING_FIXTURE: unknown player status \(name)")
        }
    }
}
#endif
