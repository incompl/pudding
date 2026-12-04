import AppIntents
import Foundation

// Siri, Shortcuts and Spotlight: "Hey Siri, spin Groove Salad on Pudding".
//
// App Shortcut phrases must name the app, and Siri matches the spoken station
// against each entity's title and synonyms, not fuzzily. So every station also
// answers to the shorter names only it has (see `SpokenNames`), which lets
// "Groove Salad" find "SomaFM Groove Salad". Anything Siri can't match falls
// to "Which station?" with the list to pick from.

/// A station as Siri and Shortcuts see it.
struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Station"
    static let defaultQuery = StationQuery()

    /// Stations are known by name and URL (see `Station.isSame`).
    let id: String
    let station: Station
    let synonyms: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(station.name)",
            synonyms: synonyms.map { "\($0)" })
    }

    /// Every saved station, each with the short names only it answers to.
    static func all(_ stations: [Station] = Stations.load()) -> [StationEntity] {
        let names = SpokenNames.synonyms(for: stations.map(\.name))
        return zip(stations, names).map { station, synonyms in
            StationEntity(id: "\(station.name)\n\(station.url)", station: station, synonyms: synonyms)
        }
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
        // As tapping its row: the station that's already on keeps playing.
        let player = Player.shared
        let on = player.state.status == .playing || player.state.status == .loading
        if !(on && station.station.isSame(as: player.state.station)) {
            player.play(station.station)
        }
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

struct PuddingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayStationIntent(),
            // "Play …" works, but Siri takes it as a music request, and when it
            // mishears "Pudding" it plays something in Apple Music instead of
            // saying it didn't understand. "Spin" isn't one of Siri's music
            // words, so a phrase it can't place fails rather than goes elsewhere.
            phrases: [
                "Play \(\.$station) on \(.applicationName)",
                "Play \(\.$station) in \(.applicationName)",
                "Play a station on \(.applicationName)",
                "Play a station in \(.applicationName)",
                "Spin \(\.$station) on \(.applicationName)",
                "Spin \(\.$station) in \(.applicationName)",
                "Spin a station on \(.applicationName)",
                "Spin a station in \(.applicationName)",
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
    }
}

/// The shorter names a station can be called by.
enum SpokenNames {
    /// A run of words can't start or end on one of these: "Suburbs of" is no
    /// one's name for "Suburbs of Goa".
    static let joiners: Set<String> = ["a", "an", "and", "&", "of", "the", "in", "on", "at", "to", "-"]

    /// For each name, every run of consecutive words in it that no other name
    /// contains, besides the whole name, which is already the title. "SomaFM
    /// Groove Salad" gets "Groove Salad", "Groove" and "Salad"; "SomaFM" is in
    /// every SomaFM station, so none of them get it. Two stations with the
    /// same name share their runs, and Siri asks which.
    static func synonyms(for names: [String]) -> [[String]] {
        let runs = names.map(Self.runs)
        var owners: [String: Set<String>] = [:]
        for (name, nameRuns) in zip(names, runs) {
            for run in nameRuns { owners[key(run), default: []].insert(key(name)) }
        }
        return zip(names, runs).map { name, nameRuns in
            var seen: Set<String> = [key(name)]
            return nameRuns.filter { run in
                owners[key(run)]?.count == 1 && seen.insert(key(run)).inserted
            }
        }
    }

    /// Runs of consecutive words, longest first, so a list of them reads from
    /// the most specific.
    static func runs(_ name: String) -> [String] {
        let words = words(name)
        guard !words.isEmpty else { return [] }
        var out: [String] = []
        for length in stride(from: words.count, through: 1, by: -1) {
            for start in 0...(words.count - length) {
                let run = words[start..<(start + length)]
                if joiners.contains(run.first!.lowercased()) || joiners.contains(run.last!.lowercased()) {
                    continue
                }
                out.append(run.joined(separator: " "))
            }
        }
        return out
    }

    /// Stations for a typed or spoken answer: those whose name or a short name
    /// is the answer, else those whose name contains it, else those sharing
    /// any of its words.
    static func matches(_ text: String, in entities: [StationEntity]) -> [StationEntity] {
        let wanted = key(text)
        guard !wanted.isEmpty else { return [] }
        let exact = entities.filter { e in
            key(e.station.name) == wanted || e.synonyms.contains { key($0) == wanted }
        }
        if !exact.isEmpty { return exact }
        let containing = entities.filter { key($0.station.name).contains(wanted) }
        if !containing.isEmpty { return containing }
        let spoken = Set(words(text).map { $0.lowercased() }).subtracting(joiners)
        return entities.filter { e in
            !spoken.isDisjoint(with: words(e.station.name).map { $0.lowercased() })
        }
    }

    /// Words with surrounding punctuation trimmed: "SomaFM:" is "SomaFM".
    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters.subtracting(["&", "-"])) }
            .filter { !$0.isEmpty }
    }

    /// Compares names regardless of case, accents and spacing.
    private static func key(_ text: String) -> String {
        words(text).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
