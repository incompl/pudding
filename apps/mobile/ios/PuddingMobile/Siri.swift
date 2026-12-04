import AppIntents
import Foundation

// Siri, Shortcuts and Spotlight: "Hey Siri, play Groove Salad on Pudding".
//
// App Shortcut phrases must name the app, and Siri matches the spoken station
// against each station's name exactly. Anything else, near misses and partial
// names included, goes to SiriKit's play-media request (MediaIntent.swift),
// which hands us the words Siri heard to match ourselves (`SpokenNames`).

/// A station as Siri and Shortcuts see it.
struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Station"
    static let defaultQuery = StationQuery()

    /// Stations are known by name and URL (see `Station.isSame`).
    let id: String
    let station: Station

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(station.name)")
    }

    static func all(_ stations: [Station] = Stations.load()) -> [StationEntity] {
        stations.map { StationEntity(id: "\($0.name)\n\($0.url)", station: $0) }
    }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [StationEntity.ID]) async throws -> [StationEntity] {
        StationEntity.all().filter { identifiers.contains($0.id) }
    }

    /// Offered when Siri asks "Which station?", and the values Siri listens
    /// for in the App Shortcut phrases.
    func suggestedEntities() async throws -> [StationEntity] {
        StationEntity.all()
    }

    /// A name typed or said in answer to "Which station?". More than one match
    /// and Siri asks which.
    func entities(matching string: String) async throws -> [StationEntity] {
        SpokenNames.matches(string, in: StationEntity.all())
    }
}

/// Starts a station. Runs without opening the app, as AudioPlaybackIntent.
struct PlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Station"
    static let description = IntentDescription("Plays one of your radio stations.")

    @Parameter(title: "Station", requestValueDialog: "Which station?")
    var station: StationEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$station)")
    }

    init() {}

    init(station: StationEntity) {
        self.station = station
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        Player.shared.open(station.station)
        return .result()
    }
}

struct StopRadioIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Stop Radio"
    static let description = IntentDescription("Stops the station that's playing.")

    @MainActor
    func perform() async throws -> some IntentResult {
        Player.shared.stop()
        return .result()
    }
}

/// "What's playing on Pudding?": Siri says the song from the stream's title.
/// A bare "What song is this?" is Siri's own (it listens with Shazam), so
/// these phrases name the app like the rest.
struct WhatsPlayingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Playing"
    static let description = IntentDescription("Says the song on the station that's playing.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(Self.answer(Player.shared.state))")
    }

    /// What Siri says. Off unless playing or connecting: a stopped station's
    /// last song isn't what's on. Connecting again to the same station still
    /// has its last song, until the stream sends its own (`Player.play`).
    static func answer(_ state: Player.State) -> String {
        guard let station = state.station,
              state.status == .playing || state.status == .loading
        else { return "Nothing's playing in Pudding." }
        switch (state.song, state.artist) {
        case let (song?, artist?): return "\(song) by \(artist)."
        case let (song?, nil): return "\(song)."
        default: return "\(station.name) is playing, but it hasn't sent the song's name."
        }
    }
}

struct PuddingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayStationIntent(),
            // A "play" that misses these goes to SiriKit's play-media request
            // instead (MediaIntent.swift), which takes near misses.
            phrases: [
                "Play \(\.$station) on \(.applicationName)",
                "Play \(\.$station) in \(.applicationName)",
                "Play a station on \(.applicationName)",
                "Play a station in \(.applicationName)",
            ],
            shortTitle: "Play Station",
            systemImageName: "radio")
        AppShortcut(
            intent: StopRadioIntent(),
            phrases: [
                "Stop \(.applicationName)",
                "Stop the radio in \(.applicationName)",
            ],
            shortTitle: "Stop Radio",
            systemImageName: "stop.fill")
        AppShortcut(
            intent: WhatsPlayingIntent(),
            phrases: [
                "What's playing on \(.applicationName)",
                "What's playing in \(.applicationName)",
                "What song is this on \(.applicationName)",
                "What song is this in \(.applicationName)",
                "What's this song on \(.applicationName)",
            ],
            shortTitle: "What's Playing",
            systemImageName: "music.note")
    }
}

/// Finds the stations a spoken or typed name means, allowing for how Siri
/// hears: it spells a made-up word as the real words it sounds like, so
/// "Downtuned Radio" comes back "down tune radio".
enum SpokenNames {
    /// Words too common to pick a station by on their own.
    private static let joiners: Set<String> = ["a", "an", "and", "of", "the", "in", "on", "at", "to"]

    /// Stations for a typed or spoken name: those it names exactly, else
    /// those holding it to within a letter per six (`distance`; a name under
    /// six letters must be held exactly), closest first, else those sharing
    /// any of its words. Only letters and digits count, regardless of case
    /// and accents, so "down tune" finds "Downtuned Radio" and "Lush" finds
    /// "SomaFM Lush".
    static func matches(_ text: String, in entities: [StationEntity]) -> [StationEntity] {
        let wanted = squeezed(text)
        guard !wanted.isEmpty else { return [] }
        let exact = entities.filter { squeezed($0.station.name) == wanted }
        if !exact.isEmpty { return exact }
        let scored = entities.map { distance(wanted, within: squeezed($0.station.name)) }
        if let best = scored.min(), best <= wanted.count / 6 {
            return zip(entities, scored).filter { $0.1 == best }.map(\.0)
        }
        let spoken = Set(words(text)).subtracting(joiners)
        return entities.filter { !spoken.isDisjoint(with: words($0.station.name)) }
    }

    /// Letters to add, remove or change in `name` to find `wanted` anywhere
    /// in it: 0 if `name` contains it.
    static func distance(_ wanted: String, within name: String) -> Int {
        let a = Array(wanted), b = Array(name)
        guard !a.isEmpty else { return 0 }
        guard !b.isEmpty else { return a.count }
        // Rows are letters of `wanted`, columns of `name`; the top row is all
        // zeros because the match may start anywhere in `name`.
        var row = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return row.min()!
    }

    /// Words with surrounding punctuation trimmed ("SomaFM:" is "somafm"),
    /// regardless of case and accents.
    private static func words(_ text: String) -> [String] {
        folded(text).split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    /// Letters and digits alone: "Rock'n'Roll" and "rock n roll" are one.
    private static func squeezed(_ text: String) -> String {
        folded(text).filter { $0.isLetter || $0.isNumber }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
