import Testing
@testable import PuddingMobile

/// The names Siri listens for (Siri.swift): "play Groove Salad in Pudding"
/// has to find "SomaFM Groove Salad".
@Suite struct SpokenNameTests {
    let soma = ["SomaFM Groove Salad", "SomaFM Lush", "SomaFM Suburbs of Goa", "Vintage Obscura Radio"]

    private func synonyms(_ name: String, among names: [String]) -> [String] {
        SpokenNames.synonyms(for: names)[names.firstIndex(of: name)!]
    }

    @Test func dropsTheSharedPrefix() {
        let names = synonyms("SomaFM Groove Salad", among: soma)
        #expect(names == ["SomaFM Groove", "Groove Salad", "Groove", "Salad"])
        #expect(synonyms("SomaFM Lush", among: soma) == ["Lush"])
    }

    @Test func neverOffersAWordAnotherStationHas() {
        for name in soma {
            #expect(!synonyms(name, among: soma).contains("SomaFM"))
        }
    }

    @Test func runsDontStartOrEndOnAJoiner() {
        let names = synonyms("SomaFM Suburbs of Goa", among: soma)
        #expect(names.contains("Suburbs of Goa"))
        #expect(!names.contains("Suburbs of"))
        #expect(!names.contains("of Goa"))
        #expect(!names.contains("of"))
    }

    @Test func aLoneStationHasEveryRun() {
        #expect(synonyms("Vintage Obscura Radio", among: soma)
            == ["Vintage Obscura", "Obscura Radio", "Vintage", "Obscura", "Radio"])
    }

    /// "Radio" in two names belongs to neither.
    @Test func sharedWordsAnywhereAreDropped() {
        let names = ["KEXP Radio", "Vintage Obscura Radio"]
        #expect(synonyms("KEXP Radio", among: names) == ["KEXP"])
        #expect(!synonyms("Vintage Obscura Radio", among: names).contains("Radio"))
    }

    @Test func comparesWithoutCaseOrPunctuation() {
        let names = ["SomaFM: Lush", "somafm Groove Salad"]
        #expect(synonyms("SomaFM: Lush", among: names) == ["Lush"])
    }

    /// Same name twice: both keep the short names, and Siri asks which.
    @Test func sameNameTwiceSharesTheirRuns() {
        let names = ["SomaFM Lush", "SomaFM Lush", "SomaFM Drone Zone"]
        let all = SpokenNames.synonyms(for: names)
        #expect(all[0] == ["Lush"])
        #expect(all[1] == ["Lush"])
    }
}

/// Answers to "Which station?".
@Suite struct StationMatchTests {
    let entities = StationEntity.all([
        Station(name: "SomaFM Groove Salad", url: "https://ex.am/gs"),
        Station(name: "SomaFM Groove Salad Classic", url: "https://ex.am/gsc"),
        Station(name: "SomaFM Lush", url: "https://ex.am/lush"),
        Station(name: "Vintage Obscura Radio", url: "https://ex.am/vo"),
    ])

    private func match(_ text: String) -> [String] {
        SpokenNames.matches(text, in: entities).map(\.station.name)
    }

    @Test func aFullOrShortNameIsExact() {
        #expect(match("somafm lush") == ["SomaFM Lush"])
        #expect(match("Lush") == ["SomaFM Lush"])
        #expect(match("Classic") == ["SomaFM Groove Salad Classic"])
    }

    /// "Groove Salad" is in both, so it's no one's short name: Siri asks.
    @Test func ambiguousOffersEach() {
        #expect(match("Groove Salad") == ["SomaFM Groove Salad", "SomaFM Groove Salad Classic"])
    }

    @Test func fallsBackToAnyWord() {
        #expect(match("obscura station") == ["Vintage Obscura Radio"])
        #expect(match("the") == [])
        #expect(match("   ") == [])
    }

    @Test func idsTellApartStationsWithOneName() {
        let two = StationEntity.all([
            Station(name: "Lush", url: "https://ex.am/a"),
            Station(name: "Lush", url: "https://ex.am/b"),
        ])
        #expect(two[0].id != two[1].id)
    }
}
