import Intents
import UIKit

// SiriKit's media domain: "Hey Siri, play Downtuned Radio on Pudding".
//
// App Shortcuts (Siri.swift) only fire when what Siri heard is exactly a
// station's name, so a made-up word it misspells ("down tune radio") never
// reaches the app. A play-media request does: Siri hands over
// the words it heard and we pick the nearest station (`SpokenNames.matches`),
// and the station names are taught to Siri's ear as vocabulary.
//
// Handled in the app itself (no Intents extension), which Siri launches in the
// background; the `audio` background mode lets it start playing from there.

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? PlayMediaHandler() : nil
    }
}

final class PlayMediaHandler: NSObject, INPlayMediaIntentHandling {
    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let name = intent.mediaSearch?.mediaName
        let found = await MainActor.run { SiriStations.find(name) }
        let search = intent.mediaSearch
        Log.siri.info(
            "play request name=\(name ?? "nil", privacy: .public) type=\(search?.mediaType.rawValue ?? -1) genres=\(search?.genreNames ?? [], privacy: .public) found=\(found.map(\.station.name), privacy: .public) lastPlayed=\(Stations.lastPlayed()?.name ?? "nil", privacy: .public)")
        switch found.count {
        case 0:
            return [.unsupported()]
        case 1:
            return INPlayMediaMediaItemResolutionResult.successes(with: found.map(\.mediaItem))
        default:
            return [INPlayMediaMediaItemResolutionResult(
                mediaItemResolutionResult: .disambiguation(with: found.map(\.mediaItem)))]
        }
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let id = intent.mediaItems?.first?.identifier
        let played = await MainActor.run { SiriStations.play(id) }
        return INPlayMediaIntentResponse(code: played ? .success : .failure, userActivity: nil)
    }
}

@MainActor
enum SiriStations {
    /// The stations a play request names. No name ("play Pudding") is the
    /// last station played, even from before the app was last closed, if
    /// it's still in the list; else the first in the list.
    static func find(_ name: String?) -> [StationEntity] {
        let all = StationEntity.all()
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            let last = Player.shared.state.station ?? Stations.lastPlayed()
            let station = all.first { last?.isSame(as: $0.station) == true } ?? all.first
            return station.map { [$0] } ?? []
        }
        return SpokenNames.matches(name, in: all)
    }

    static func play(_ id: String?) -> Bool {
        guard let entity = StationEntity.all().first(where: { $0.id == id }) else { return false }
        Player.shared.open(entity.station)
        return true
    }

    /// Has Siri relearn the station names, for both ways of asking: the App
    /// Shortcut phrases, and the words Siri listens for in a play request.
    /// SiriKit has no vocabulary type for radio stations; playlist titles is
    /// the nearest media one.
    nonisolated static func learn(_ stations: [Station]) {
        PuddingShortcuts.updateAppShortcutParameters()
        INVocabulary.shared().setVocabularyStrings(
            NSOrderedSet(array: stations.map(\.name)), of: .mediaPlaylistTitle)
    }
}

extension StationEntity {
    var mediaItem: INMediaItem {
        INMediaItem(identifier: id, title: station.name, type: .radioStation, artwork: nil)
    }
}
