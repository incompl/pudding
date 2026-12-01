import Foundation
import Testing
import UniformTypeIdentifiers
@testable import PuddingMobile

/// The stream path: ICY titles out of the audio (IcyParser), cleaned and split
/// into artist and song (StreamText), playlist links resolved to a stream
/// (StreamURL), the audio AVPlayer rereads (AudioWindow), reconnecting
/// (Reconnect), and what Now Playing shows (Player.State.songText).

// MARK: ICY framing

/// An ICY response body: after every `metaint` bytes of audio, a length byte
/// and that many 16-byte units of metadata, NUL-padded. `meta` gives block
/// n's title, or nil for an empty block (length 0).
private func icyBody(metaint: Int, audio: [UInt8], meta: (Int) -> String?) -> Data {
    var out = Data()
    var block = 0
    var i = 0
    while i < audio.count {
        let chunk = audio[i..<min(i + metaint, audio.count)]
        out.append(contentsOf: chunk)
        i += chunk.count
        guard chunk.count == metaint else { break }
        if let title = meta(block) {
            var text = Data("StreamTitle='\(title)';".utf8)
            let units = (text.count + 15) / 16
            text.append(Data(count: units * 16 - text.count))
            out.append(UInt8(units))
            out.append(text)
        } else {
            out.append(0)
        }
        block += 1
    }
    return out
}

/// Feeds `body` in pieces of the given sizes (the last repeated), collecting
/// what comes out.
private func feed(_ body: Data, metaint: Int, in sizes: [Int]) -> (audio: Data, titles: [String]) {
    var parser = IcyParser(metaint: metaint)
    var audio = Data()
    var titles: [String] = []
    var i = body.startIndex
    var n = 0
    while i < body.endIndex {
        let size = sizes[min(n, sizes.count - 1)]
        let piece = body[i..<min(i + size, body.endIndex)]
        let (sound, found) = parser.feed(piece)
        audio.append(sound)
        titles += found
        i += piece.count
        n += 1
    }
    return (audio, titles)
}

@Suite struct IcyFraming {
    let audio = (0..<200).map { UInt8($0 % 251) }
    /// A title on blocks 0 and 3, a change on 5, the rest empty.
    var body: Data {
        icyBody(metaint: 16, audio: audio) {
            switch $0 {
            case 0, 3: "Artist - Song"
            case 5: "Next One"
            default: nil
            }
        }
    }

    @Test func stripsMetadataAndCapturesTitles() {
        var parser = IcyParser(metaint: 16)
        let (sound, titles) = parser.feed(body)
        #expect(sound == Data(audio))
        #expect(titles == ["Artist - Song", "Artist - Song", "Next One"])
    }

    /// URLSession hands over chunks of any size, cut anywhere: inside the
    /// audio, on the length byte, or partway through the metadata.
    @Test(arguments: [1, 2, 3, 7, 15, 16, 17, 33, 64])
    func anyChunkSizeGivesTheSameResult(_ size: Int) {
        let (sound, titles) = feed(body, metaint: 16, in: [size])
        #expect(sound == Data(audio))
        #expect(titles == ["Artist - Song", "Artist - Song", "Next One"])
    }

    @Test func everySplitPointGivesTheSameResult() {
        let body = body
        for cut in 1..<body.count {
            let (sound, titles) = feed(body, metaint: 16, in: [cut, body.count])
            #expect(sound == Data(audio), "cut at \(cut)")
            #expect(titles == ["Artist - Song", "Artist - Song", "Next One"], "cut at \(cut)")
        }
    }

    @Test func emptyBlocksCarryNoTitle() {
        var parser = IcyParser(metaint: 8)
        let (sound, titles) = parser.feed(icyBody(metaint: 8, audio: audio) { _ in nil })
        #expect(sound == Data(audio))
        #expect(titles.isEmpty)
    }

    @Test func titlesInOneChunkComeOldestFirst() {
        var parser = IcyParser(metaint: 2)
        let body = icyBody(metaint: 2, audio: Array(0..<8)) { ["A", "B", "C", "D"][$0] }
        #expect(parser.feed(body).titles == ["A", "B", "C", "D"])
    }

    /// A slice of a larger Data doesn't start at index 0.
    @Test func readsASliceOfLargerData() {
        let padded = Data([0xff, 0xff, 0xff]) + body
        var parser = IcyParser(metaint: 16)
        let (sound, titles) = parser.feed(padded[3...])
        #expect(sound == Data(audio))
        #expect(titles.count == 3)
    }

    @Test func emptyChunkIsNothing() {
        var parser = IcyParser(metaint: 16)
        let (sound, titles) = parser.feed(Data())
        #expect(sound.isEmpty)
        #expect(titles.isEmpty)
    }
}

// MARK: ICY titles

/// The same cases as desktop's stream_title_parsing (icy.rs), plus Swift's own.
@Suite struct IcyTitle {
    private func t(_ s: String) -> String? { IcyParser.streamTitle(in: Data(s.utf8)) }

    @Test func readsTheTitle() {
        #expect(t("StreamTitle='Artist - Song';StreamUrl='';") == "Artist - Song")
    }

    @Test func bareApostropheDoesNotEndIt() {
        #expect(t("StreamTitle='Don't Stop';StreamUrl='';") == "Don't Stop")
    }

    /// liquidsoap backslash-escapes; an escaped `\';` doesn't end the title.
    @Test func undoesEscapes() {
        #expect(t(#"StreamTitle='W\'s - Dungeon Chains';StreamUrl='';"#) == "W's - Dungeon Chains")
        #expect(t(#"StreamTitle='odd \'; mid-title';StreamUrl='';"#) == "odd '; mid-title")
        #expect(t(#"StreamTitle='back\\';"#) == #"back\"#)
        #expect(t(#"StreamTitle='say \"hi\"';"#) == #"say "hi""#)
    }

    @Test func otherBackslashesAreLiteral() {
        #expect(t(#"StreamTitle='AC\DC - Thunder';"#) == #"AC\DC - Thunder"#)
    }

    @Test(arguments: ["StreamTitle='';", "StreamTitle='   ';", "StreamUrl='x';", ""])
    func missingOrEmptyIsNil(_ s: String) {
        #expect(t(s) == nil)
    }

    @Test func dropsNULPadding() {
        #expect(IcyParser.streamTitle(in: Data("StreamTitle='A';".utf8) + Data(count: 8)) == "A")
    }

    @Test func readsLatin1WhenNotUTF8() {
        var block = Data("StreamTitle='Luned".utf8)
        block.append(0xec)  // ì in Latin-1, invalid UTF-8
        block.append(Data(" Ore 7,45';".utf8))
        #expect(IcyParser.streamTitle(in: block) == "Lunedì Ore 7,45")
    }

    @Test func readsUTF8() {
        #expect(t("StreamTitle='Björk – Jóga 山';") == "Björk – Jóga 山")
    }

    @Test func trimsWhitespace() {
        #expect(t("StreamTitle='  Song  ';") == "Song")
    }

    /// A block that lost its `';` runs to the last quote.
    @Test func truncatedBlockRunsToLastQuote() {
        #expect(t("StreamTitle='Cut Short'") == "Cut Short")
        #expect(t("StreamTitle='No end at all") == nil)
    }
}

// MARK: Title text

@Suite struct StreamTextClean {
    @Test(arguments: [
        ("&#23665;", "山"),
        ("&#x5c71;", "山"),
        ("&#X5C71;", "山"),
        ("Tom &amp; Jerry", "Tom & Jerry"),
        ("&AMP;", "&"),
        ("&lt;3 &gt;", "<3 >"),
        ("&quot;Hi&quot; &apos;", "\"Hi\" '"),
        ("a&nbsp;b", "a b"),
    ])
    func decodesEntities(_ raw: String, _ clean: String) {
        #expect(StreamText.clean(raw) == clean)
    }

    @Test(arguments: ["&foo;", "&#0;", "&#xD800;", "&#99999999999;", "AT&T", "&#;"])
    func leavesUnknownEntitiesAlone(_ raw: String) {
        #expect(StreamText.clean(raw) == raw)
    }

    @Test(arguments: [
        ("'Artist - Song'", "Artist - Song"),
        ("  ' padded '  ", "padded"),
        ("&#39;Encoded&#39;", "Encoded"),
        ("'", "'"),
        ("Rock 'n'", "Rock 'n'"),
        ("'Open", "'Open"),
    ])
    func unwrapsSourceQuotes(_ raw: String, _ clean: String) {
        #expect(StreamText.clean(raw) == clean)
    }
}

@Suite struct StreamTextSplit {
    @Test(arguments: [
        ("Artist - Song", "Artist", "Song"),
        ("A - B - C", "A", "B - C"),
        ("Artist  -  Song", "Artist", "Song"),
    ])
    func splitsOnTheFirstSeparator(_ title: String, _ artist: String, _ song: String) {
        let split = StreamText.split(title)
        #expect(split.artist == artist)
        #expect(split.song == song)
    }

    @Test(arguments: ["Song", "Artist-Song", " - Song"])
    func noSeparatorIsAllSong(_ title: String) {
        let split = StreamText.split(title)
        #expect(split.artist == nil)
        #expect(split.song == title)
    }

    @Test func nothingAfterTheSeparatorKeepsTheWholeTitle() {
        let split = StreamText.split("Artist - ")
        #expect(split.artist == "Artist")
        #expect(split.song == "Artist - ")
    }

    @Test func emptyIsNoSong() {
        let split = StreamText.split("")
        #expect(split.artist == nil)
        #expect(split.song == nil)
    }
}

// MARK: Playlist links

@Suite struct PlaylistLinks {
    private func first(_ body: String) -> String? { StreamURL.firstStream(in: body)?.absoluteString }

    /// Desktop's playlist_parsing (icy.rs).
    @Test func readsPLSAndM3U() {
        #expect(first("[playlist]\nNumberOfEntries=1\nFile1=http://ex.am/ple\nTitle1=X\n") == "http://ex.am/ple")
        #expect(first("#EXTM3U\n#EXTINF:-1,Station\nhttps://ex.am/stream\n") == "https://ex.am/stream")
        #expect(first("[playlist]\nNumberOfEntries=0\n") == nil)
    }

    @Test func prefersHTTPS() {
        #expect(first("File1=http://ex.am/a\nFile2=https://ex.am/b\n") == "https://ex.am/b")
        #expect(first("http://ex.am/a\nhttps://ex.am/b\n") == "https://ex.am/b")
    }

    @Test func otherPLSKeysAreNotStreams() {
        #expect(first("Title1=http://ex.am/title\nFile1=http://ex.am/s\n") == "http://ex.am/s")
    }

    @Test func toleratesCaseSpacingAndCRLF() {
        #expect(first("[playlist]\r\nFILE1 = http://ex.am/s\r\n") == "http://ex.am/s")
    }

    @Test(arguments: ["", "rtsp://ex.am/s", "File1=mms://ex.am/s", "just text"])
    func findsNothingWithoutAWebStream(_ body: String) {
        #expect(first(body) == nil)
    }
}

// MARK: Audio window

@Suite struct AudioWindowReads {
    private func bytes(_ r: Range<Int>) -> Data { Data(r.map { UInt8($0 % 256) }) }

    @Test func emptyWindowWaits() {
        #expect(AudioWindow(size: 10).read(at: 0, upTo: 5) == .bytes(Data()))
    }

    @Test func answersWhatItHas() {
        var w = AudioWindow(size: 10)
        w.append(bytes(0..<6))
        #expect(w.read(at: 0, upTo: 4) == .bytes(bytes(0..<4)))
        #expect(w.read(at: 2, upTo: 100) == .bytes(bytes(2..<6)))
        #expect(w.read(at: 6, upTo: 10) == .bytes(Data()))
    }

    @Test func keepsUpToTwiceItsSize() {
        var w = AudioWindow(size: 10)
        w.append(bytes(0..<20))
        #expect(w.start == 0)
        #expect(w.read(at: 0, upTo: 20) == .bytes(bytes(0..<20)))
    }

    @Test func trimsBackToItsSize() {
        var w = AudioWindow(size: 10)
        w.append(bytes(0..<21))
        #expect(w.start == 11)
        #expect(w.end == 21)
        #expect(w.read(at: 10, upTo: 12) == .behind)
        #expect(w.read(at: 11, upTo: 13) == .bytes(bytes(11..<13)))
    }

    /// Offsets stay right across many appends and trims.
    @Test func offsetsSurviveManyTrims() {
        var w = AudioWindow(size: 10)
        var total = 0
        for size in [7, 1, 13, 4, 9, 30, 2, 7, 11, 16] {
            w.append(bytes(total..<(total + size)))
            total += size
            #expect(w.end == Int64(total))
            #expect(w.audio.count <= 20)
            #expect(w.read(at: w.start, upTo: w.end) == .bytes(bytes(Int(w.start)..<total)))
        }
    }

    @Test func farPastTheEdgeGetsZeros() {
        var w = AudioWindow(size: 10)
        w.append(bytes(0..<5))
        let past = w.end + AudioWindow.probe + 1
        #expect(w.read(at: past, upTo: 1 << 40) == .past(zeros: AudioWindow.probeReply))
        #expect(w.read(at: past, upTo: past + 10) == .past(zeros: 10))
        // Just inside the probe distance, it waits for the audio.
        #expect(w.read(at: w.end + AudioWindow.probe, upTo: 1 << 40) == .bytes(Data()))
    }
}

// MARK: Reconnect

@Suite struct ReconnectPolicy {
    @Test func backsOffToTheCap() {
        var r = Reconnect()
        let t0 = ContinuousClock.now
        let delays = (0..<6).map { r.dropped(at: t0 + .seconds($0)) }
        #expect(delays == [.milliseconds(500), .seconds(1), .seconds(2), .seconds(4), .seconds(4), .seconds(4)])
    }

    /// The budget is time since the first drop, however many attempts.
    @Test func givesUpThirtySecondsAfterTheDrop() {
        var r = Reconnect()
        let t0 = ContinuousClock.now
        #expect(r.dropped(at: t0) != nil)
        #expect(r.droppedAt == t0)
        #expect(r.dropped(at: t0 + .milliseconds(29_999)) != nil)
        #expect(r.droppedAt == t0)
        #expect(r.dropped(at: t0 + .seconds(30)) == nil)
    }

    @Test func audioEndsTheOutage() {
        var r = Reconnect()
        let t0 = ContinuousClock.now
        _ = r.dropped(at: t0)
        _ = r.dropped(at: t0 + .seconds(1))
        r.connected()
        #expect(r.droppedAt == nil)
        // A new outage starts over: first delay, fresh 30s budget.
        let t1 = t0 + .seconds(60)
        #expect(r.dropped(at: t1) == .milliseconds(500))
        #expect(r.dropped(at: t1 + .seconds(29)) != nil)
    }
}

// MARK: Content type

@Suite struct StreamContentType {
    @Test(arguments: ["audio/aac", "audio/aacp", "audio/x-aac", "audio/x-hx-aac-adts", "AUDIO/AACP"])
    func aacFlavorsAreAAC(_ mime: String) {
        #expect(StreamLoader.contentType(mime) == "public.aac-audio")
    }

    @Test(arguments: ["audio/mpeg", "audio/mp3", "audio/x-mpeg-3", "audio/mpg"])
    func mp3FlavorsAreMP3(_ mime: String) {
        #expect(StreamLoader.contentType(mime) == UTType.mp3.identifier)
    }

    @Test(arguments: ["application/ogg", "audio/ogg"])
    func oggIsOggAudio(_ mime: String) {
        #expect(StreamLoader.contentType(mime) == "org.xiph.ogg-audio")
    }

    @Test(arguments: ["audio/flac", "audio/x-flac"])
    func flacIsFLAC(_ mime: String) {
        #expect(StreamLoader.contentType(mime) == "org.xiph.flac")
    }

    /// A server that doesn't say, or says something that isn't audio, is
    /// taken to be sending MP3, not given a made-up or plain-data type.
    @Test(arguments: [nil, "application/octet-stream", "audio/x-made-up", "text/html"])
    func unknownIsMP3(_ mime: String?) {
        #expect(StreamLoader.contentType(mime) == UTType.mp3.identifier)
    }
}

// MARK: Now Playing text

@Suite struct NowPlayingText {
    private func state(
        _ status: Player.Status, song: String? = nil, artist: String? = nil,
        error: String? = nil, hasPlayed: Bool = false
    ) -> Player.State {
        Player.State(status: status, song: song, artist: artist, error: error, hasPlayed: hasPlayed)
    }

    @Test func playingShowsTheSong() {
        #expect(state(.playing, song: "S", artist: "A").songText == SongText(song: "S", artist: "A", isError: false))
        #expect(state(.playing).songText == nil)
    }

    @Test func connectingShowsWaiting() {
        #expect(state(.loading).songText == SongText(song: "Connecting…", artist: nil, isError: false))
    }

    /// Resuming after a pause keeps the last song up, not "Connecting…".
    @Test func resumingKeepsTheSong() {
        #expect(state(.loading, song: "S", artist: "A").songText == SongText(song: "S", artist: "A", isError: false))
    }

    /// A drop once heard says so, rather than keeping the song.
    @Test func droppingShowsReconnecting() {
        #expect(state(.loading, song: "S", artist: "A", hasPlayed: true).songText
            == SongText(song: "Reconnecting…", artist: nil, isError: false))
    }

    @Test func errorShowsWhy() {
        #expect(state(.error, artist: "A", error: "Gone").songText == SongText(song: "Gone", artist: nil, isError: true))
        #expect(state(.error).songText?.song == "Couldn't play this station")
    }

    @Test func stoppedKeepsTheLastSong() {
        #expect(state(.stopped, song: "S", artist: "A").songText == SongText(song: "S", artist: "A", isError: false))
        #expect(state(.stopped).songText == nil)
    }

    @Test func copyText() {
        #expect(SongText(song: "S", artist: "A", isError: false).copyText == "S - A")
        #expect(SongText(song: "S", artist: nil, isError: false).copyText == "S")
        #expect(SongText(song: "Gone", artist: "A", isError: true).copyText == "Gone")
    }
}
