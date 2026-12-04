import Testing
@testable import PuddingMobile

/// The stations a name Siri heard, or one typed in answer to "Which
/// station?", finds (Siri.swift).
@Suite struct StationMatchTests {
    let entities = StationEntity.all([
        Station(name: "SomaFM Groove Salad", url: "https://ex.am/gs"),
        Station(name: "SomaFM Groove Salad Classic", url: "https://ex.am/gsc"),
        Station(name: "SomaFM Lush", url: "https://ex.am/lush"),
        Station(name: "SomaFM Suburbs of Goa", url: "https://ex.am/goa"),
        Station(name: "Vintage Obscura Radio", url: "https://ex.am/vo"),
        Station(name: "Downtuned Radio", url: "https://ex.am/dt"),
        Station(name: "Rock'n'Roll & Jazz", url: "https://ex.am/rr"),
    ])

    private func match(_ text: String) -> [String] {
        SpokenNames.matches(text, in: entities).map(\.station.name)
    }

    @Test func aFullNameIsExact() {
        #expect(match("somafm lush") == ["SomaFM Lush"])
        #expect(match("SomaFM Groove Salad") == ["SomaFM Groove Salad"])
    }

    @Test func partOfANameFindsIt() {
        #expect(match("Lush") == ["SomaFM Lush"])
        #expect(match("Classic") == ["SomaFM Groove Salad Classic"])
        #expect(match("suburbs of goa") == ["SomaFM Suburbs of Goa"])
    }

    /// "Groove Salad" is in both, so Siri asks which.
    @Test func ambiguousOffersEach() {
        #expect(match("Groove Salad") == ["SomaFM Groove Salad", "SomaFM Groove Salad Classic"])
    }

    /// How Siri spells a made-up word: as the real words it sounds like.
    @Test func spacesAndSlipsDontCount() {
        #expect(match("down tuned radio") == ["Downtuned Radio"])
        #expect(match("Down-Tuned") == ["Downtuned Radio"])
        #expect(match("down tune radio") == ["Downtuned Radio"])
        #expect(match("vintage obscure") == ["Vintage Obscura Radio"])
        #expect(match("rock n roll") == ["Rock'n'Roll & Jazz"])
        #expect(match("rock n roll and jazz") == ["Rock'n'Roll & Jazz"])
    }

    /// Under six letters, one letter off is too loose: "lash" would find
    /// "Lush", and "the" any name with "th", "he" or "te" in it.
    @Test func aShortNameMustBeExact() {
        #expect(match("lash") == [])
        #expect(match("lushh") == [])
    }

    @Test func fallsBackToAnyWord() {
        #expect(match("classic rock station") == ["SomaFM Groove Salad Classic"])
        #expect(match("the") == [])
        #expect(match("   ") == [])
    }

    @Test func distanceFindsANameInsideAnother() {
        #expect(SpokenNames.distance("lush", within: "somafmlush") == 0)
        #expect(SpokenNames.distance("downtune", within: "downtunedradio") == 0)
        #expect(SpokenNames.distance("downtuneradio", within: "downtunedradio") == 1)
        #expect(SpokenNames.distance("kitten", within: "sitting") == 2)
        #expect(SpokenNames.distance("", within: "abc") == 0)
        #expect(SpokenNames.distance("abc", within: "") == 3)
    }

    @Test func idsTellApartStationsWithOneName() {
        let two = StationEntity.all([
            Station(name: "Lush", url: "https://ex.am/a"),
            Station(name: "Lush", url: "https://ex.am/b"),
        ])
        #expect(two[0].id != two[1].id)
    }
}

/// What Siri says to "What's playing on Pudding?" (Siri.swift).
@Suite struct WhatsPlayingTests {
    let station = Station(name: "SomaFM Lush", url: "https://ex.am/lush")

    private func answer(_ status: Player.Status, song: String? = nil, artist: String? = nil) -> String {
        var state = Player.State()
        state.status = status
        state.station = station
        state.song = song
        state.artist = artist
        return WhatsPlayingIntent.answer(state)
    }

    @Test func songAndArtist() {
        #expect(answer(.playing, song: "Teardrop", artist: "Massive Attack")
            == "Teardrop by Massive Attack.")
    }

    @Test func songOnly() {
        #expect(answer(.playing, song: "Teardrop") == "Teardrop.")
    }

    @Test func noTitleNamesTheStation() {
        #expect(answer(.loading) == "SomaFM Lush is playing, but it hasn't sent the song's name.")
    }

    /// A stopped station's last song isn't what's on.
    @Test func stoppedIsNothing() {
        #expect(answer(.stopped, song: "Teardrop") == "Nothing's playing in Pudding.")
        #expect(answer(.error, song: "Teardrop") == "Nothing's playing in Pudding.")
        #expect(WhatsPlayingIntent.answer(Player.State()) == "Nothing's playing in Pudding.")
    }
}
