import Foundation
import Testing
@testable import PuddingMobile

/// Settings' Import / Export: "Copy M3U Playlist" writes `Stations.exportM3U`,
/// and "Paste M3U Playlist" reads with `Stations.parseM3U`, drops repeats with
/// `StationStore.distinct`, then Replaces or Adds through the store.

// MARK: Reading (paste)

@Suite struct ParseM3U {
    @Test func readsNameAndArtFromExtinf() {
        let text = """
            #EXTM3U
            #EXTINF:-1 tvg-logo="https://ex.am/logo.jpg",Left Coast 70s
            https://ex.am/seventies.pls
            """
        #expect(Stations.parseM3U(text) == [
            Station(name: "Left Coast 70s", url: "https://ex.am/seventies.pls", image: "https://ex.am/logo.jpg"),
        ])
    }

    @Test func readsBareURLsWithoutHeader() {
        let text = "http://one.ex.am/stream\nhttps://two.ex.am:8000/live?x=1\n"
        #expect(Stations.parseM3U(text) == [
            Station(name: "one.ex.am", url: "http://one.ex.am/stream"),
            Station(name: "two.ex.am:8000", url: "https://two.ex.am:8000/live?x=1"),
        ])
    }

    @Test func nameIsUsedOnlyOnce() {
        let text = """
            #EXTINF:-1,Named
            https://a.ex.am/1
            https://b.ex.am/2
            """
        #expect(Stations.parseM3U(text).map(\.name) == ["Named", "b.ex.am"])
    }

    @Test func plainCommentKeepsPendingName() {
        let text = """
            #EXTINF:-1 tvg-logo="https://ex.am/a.png",Kept
            #EXTVLCOPT:network-caching=1000
            https://ex.am/stream
            """
        #expect(Stations.parseM3U(text) == [
            Station(name: "Kept", url: "https://ex.am/stream", image: "https://ex.am/a.png"),
        ])
    }

    @Test func nonURLLineDropsPendingName() {
        let text = """
            #EXTINF:-1 tvg-logo="https://ex.am/a.png",Lost
            Music/song.mp3
            https://ex.am/stream
            """
        #expect(Stations.parseM3U(text) == [Station(name: "ex.am", url: "https://ex.am/stream")])
    }

    /// Only http(s) plays here; a skipped stream still uses up its name.
    @Test func skipsNonWebStreams() {
        let text = """
            #EXTINF:-1,Local
            file:///Users/me/Music/a.mp3
            #EXTINF:-1,RTSP
            rtsp://ex.am/live
            https://ex.am/stream
            """
        #expect(Stations.parseM3U(text) == [Station(name: "ex.am", url: "https://ex.am/stream")])
    }

    /// Desktop's art can be a file on that Mac; it's dropped, the station kept.
    @Test func dropsNonWebArt() {
        let text = """
            #EXTINF:-1 tvg-logo="file:///Users/me/art.jpg",Station
            https://ex.am/stream
            """
        #expect(Stations.parseM3U(text) == [Station(name: "Station", url: "https://ex.am/stream")])
    }

    @Test func emptyArtAndNameAreAbsent() {
        let text = """
            #EXTINF:-1 tvg-logo="",
            https://ex.am/stream
            """
        #expect(Stations.parseM3U(text) == [Station(name: "ex.am", url: "https://ex.am/stream")])
    }

    @Test func commaInQuotedArtDoesNotSplitName() {
        let text = """
            #EXTINF:-1 tvg-logo="https://ex.am/a,b.png",Name
            https://ex.am/stream
            """
        let s = Stations.parseM3U(text)
        #expect(s.map(\.name) == ["Name"])
        #expect(s.map(\.image) == ["https://ex.am/a,b.png"])
    }

    @Test func nameKeepsItsOwnCommas() {
        let text = "#EXTINF:-1,Rock, Paper, Scissors\nhttps://ex.am/s\n"
        #expect(Stations.parseM3U(text).map(\.name) == ["Rock, Paper, Scissors"])
    }

    @Test func toleratesCRLFAndIndentation() {
        let text = "#EXTM3U\r\n  #EXTINF:-1,  Spaced  \r\n\t https://ex.am/s \r\n\r\n"
        #expect(Stations.parseM3U(text) == [Station(name: "Spaced", url: "https://ex.am/s")])
    }

    @Test(arguments: ["", "hello world", "#EXTM3U\n", "#EXTM3U\n#EXTINF:-1,Orphan\n"])
    func findsNothingInTextWithoutStreams(_ text: String) {
        #expect(Stations.parseM3U(text).isEmpty)
    }

    /// The defaults are desktop's file, so this also checks the two apps read
    /// the same M3U: every URL line in it becomes a named station with art.
    @Test func readsBundledDefaults() throws {
        let url = try #require(Bundle.main.url(forResource: "default-streams", withExtension: "m3u8"))
        let text = try String(contentsOf: url, encoding: .utf8)
        let urlLines = text.split(whereSeparator: \.isNewline).filter { $0.contains("://") && !$0.hasPrefix("#") }
        let stations = Stations.parseM3U(text)
        #expect(!stations.isEmpty)
        #expect(stations.count == urlLines.count)
        for s in stations {
            #expect(s.name != Stations.fallbackName(s.url), "\(s.url) has no name")
            #expect(s.image != nil, "\(s.name) has no art")
        }
    }
}

// MARK: Writing (copy)

@Suite struct ExportM3U {
    @Test func writesDesktopShape() {
        let out = Stations.exportM3U([
            Station(name: "With Art", url: "https://ex.am/a", image: "https://ex.am/a.png"),
            Station(name: "Without", url: "http://ex.am:8000/b"),
        ])
        #expect(out == """
            #EXTM3U
            #EXTINF:-1 tvg-logo="https://ex.am/a.png",With Art
            https://ex.am/a
            #EXTINF:-1,Without
            http://ex.am:8000/b

            """)
    }

    @Test func emptyListIsJustTheHeader() {
        #expect(Stations.exportM3U([]) == "#EXTM3U\n")
    }

    /// Desktop takes the name from after the first comma, quoted or not.
    @Test func encodesCommaAndQuoteInArt() {
        let out = Stations.exportM3U([
            Station(name: "N", url: "https://ex.am/s", image: #"https://ex.am/a,"b".png"#),
        ])
        #expect(out.contains(#"tvg-logo="https://ex.am/a%2C%22b%22.png",N"#))
    }

    @Test func foldsNewlinesInName() {
        let out = Stations.exportM3U([Station(name: "Two\nLines\r\nHere", url: "https://ex.am/s")])
        #expect(out.contains("#EXTINF:-1,Two Lines Here\n"))
    }

    @Test func roundTrips() {
        let stations = [
            Station(name: "SomaFM Groove Salad", url: "https://somafm.com/groovesalad.pls",
                    image: "https://somafm.com/logos/400/groovesalad400.jpg"),
            Station(name: "Rock, Paper, Scissors", url: "http://ex.am:8000/live?mount=a#x"),
            Station(name: "Café ☕️ 日本", url: "https://ex.am/%E2%98%95"),
            Station(name: "#1 Hits", url: "https://ex.am/hits"),
        ]
        #expect(Stations.parseM3U(Stations.exportM3U(stations)) == stations)
    }

    /// Encoded art isn't the original string, but it's still the same picture.
    @Test func encodedArtReadsBackAsWebURL() throws {
        let station = Station(name: "N", url: "https://ex.am/s", image: "https://ex.am/a,b.png")
        let back = try #require(Stations.parseM3U(Stations.exportM3U([station])).first)
        #expect(back.image == "https://ex.am/a%2Cb.png")
        #expect(back.isSame(as: station))
    }

    @Test func unnamedStationReadsBackWithSameName() {
        let station = Station(name: Stations.fallbackName("https://ex.am:9000/s"), url: "https://ex.am:9000/s")
        #expect(Stations.parseM3U(Stations.exportM3U([station])) == [station])
    }
}

// MARK: Helpers

@Suite struct URLHelpers {
    @Test(arguments: [
        ("https://ex.am/path", "ex.am"),
        ("http://ex.am:8000/live", "ex.am:8000"),
        ("https://ex.am?q=1", "ex.am"),
        ("https://ex.am#frag", "ex.am"),
        ("https://user@ex.am/x", "user@ex.am"),
        ("http:///nohost", "http:///nohost"),
        ("no scheme", "no scheme"),
    ])
    func fallbackName(_ url: String, _ name: String) {
        #expect(Stations.fallbackName(url) == name)
    }

    @Test(arguments: [
        ("https://ex.am/s", "https://ex.am/s"),
        ("  HTTP://ex.am/s  ", "HTTP://ex.am/s"),
        ("http://192.168.1.2:8000", "http://192.168.1.2:8000"),
    ])
    func acceptsWebURLs(_ text: String, _ url: String) {
        #expect(Stations.webURL(text) == url)
    }

    @Test(arguments: ["ftp://ex.am/s", "file:///a.mp3", "https://", "ex.am/s", "", "not a url"])
    func rejectsOthers(_ text: String) {
        #expect(Stations.webURL(text) == nil)
    }
}

// MARK: Replace and Add

@MainActor
@Suite struct Distinct {
    let a = Station(name: "A", url: "https://ex.am/a")
    let b = Station(name: "B", url: "https://ex.am/b")

    @Test func dropsRepeatsKeepingFirst() {
        let aArt = Station(name: "A", url: "https://ex.am/a", image: "https://ex.am/a.png")
        #expect(StationStore.distinct([aArt, b, a, b]) == [aArt, b])
    }

    /// Same URL under another name is another station, as the player sees it.
    @Test func nameAndURLTogetherMakeAStation() {
        let a2 = Station(name: "A Again", url: a.url)
        let a3 = Station(name: a.name, url: "https://ex.am/a2")
        #expect(StationStore.distinct([a, a2, a3]) == [a, a2, a3])
    }

    @Test func excludesKnown() {
        #expect(StationStore.distinct([a, b], excluding: [a]) == [b])
        #expect(StationStore.distinct([a, b], excluding: [a, b]).isEmpty)
    }
}

@MainActor
@Suite struct StoreImport {
    let a = Station(name: "A", url: "https://ex.am/a")
    let b = Station(name: "B", url: "https://ex.am/b")
    let c = Station(name: "C", url: "https://ex.am/c")

    /// A store that records its saves instead of writing UserDefaults.
    private func store(_ stations: [Station]) -> (StationStore, Saves) {
        let saves = Saves()
        return (StationStore(stations: stations, persist: { saves.lists.append($0) }), saves)
    }

    @Test func replaceBecomesTheListAndSaves() {
        let (store, saves) = store([a, b])
        store.replace(with: [c, a, c])
        #expect(store.rows.map(\.station) == [c, a])
        #expect(saves.lists == [[c, a]])
    }

    @Test func replaceGivesFreshRowIDs() {
        let (store, _) = store([a])
        let before = store.rows.map(\.id)
        store.replace(with: [a])
        #expect(store.rows.map(\.id) != before)
    }

    @Test func addAppendsOnlyNewStations() {
        let aArt = Station(name: "A", url: a.url, image: "https://ex.am/a.png")
        let (store, saves) = store([a, b])
        let ids = store.rows.map(\.id)
        #expect(store.newStations([aArt, c, b, c]) == [c])
        store.add(contentsOf: [aArt, c, b, c])
        #expect(store.rows.map(\.station) == [a, b, c])
        #expect(Array(store.rows.map(\.id).prefix(2)) == ids)
        #expect(saves.lists == [[a, b, c]])
    }

    @Test func addingNothingNewLeavesListAlone() {
        let (store, _) = store([a, b])
        #expect(store.newStations([b, a]).isEmpty)
        store.add(contentsOf: [b, a])
        #expect(store.rows.map(\.station) == [a, b])
    }

    /// Copy then Paste ▸ Replace on another phone gives the same list.
    @Test func copyThenPasteReplaceRestoresList() {
        let stations = [
            Station(name: "One, Two", url: "https://ex.am/1", image: "https://ex.am/1.png"),
            Station(name: "ex.am:8000", url: "http://ex.am:8000/"),
            Station(name: "Three", url: "https://ex.am/3"),
        ]
        let (from, _) = store(stations)
        let copied = Stations.exportM3U(from.rows.map(\.station))
        let (to, _) = store([a])
        to.replace(with: StationStore.distinct(Stations.parseM3U(copied)))
        #expect(to.rows.map(\.station) == stations)
    }
}

@MainActor
private final class Saves {
    var lists: [[Station]] = []
}
