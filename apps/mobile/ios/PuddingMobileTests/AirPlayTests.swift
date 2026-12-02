import AVFoundation
import MediaPlayer
import Testing
import UIKit
@testable import PuddingMobile

/// What Player hands the system for AirPlay. The hop to a receiver can't run
/// in the Simulator, but every AirPlay bug so far was in what we send it:
/// the Now Playing info, its artwork, how often it's sent, and how playback
/// reacts to the receiver and to route changes. Checking on a real Apple TV
/// stays manual (see README).

private let station = Station(name: "Radio", url: "https://ex.am/s", image: "https://ex.am/s.png")

// MARK: Now Playing info

@Suite struct NowPlayingInfo {
    private func info(song: String? = nil, artist: String? = nil) -> [String: Any] {
        Player.nowPlayingInfo(Player.State(status: .playing, station: station, song: song, artist: artist),
                              artwork: nil) ?? [:]
    }

    @Test func songAndArtistWithTheStationAsAlbum() {
        let i = info(song: "S", artist: "A")
        #expect(i[MPMediaItemPropertyTitle] as? String == "S")
        #expect(i[MPMediaItemPropertyArtist] as? String == "A")
        #expect(i[MPMediaItemPropertyAlbumTitle] as? String == "Radio")
    }

    @Test func noSongIsTheStationName() {
        let i = info()
        #expect(i[MPMediaItemPropertyTitle] as? String == "Radio")
        #expect(i[MPMediaItemPropertyArtist] as? String == "")
    }

    @Test func songWithoutArtistNamesTheStation() {
        #expect(info(song: "S")[MPMediaItemPropertyArtist] as? String == "Radio")
    }

    @Test func isALiveAudioStream() {
        let i = info()
        #expect(i[MPNowPlayingInfoPropertyIsLiveStream] as? Bool == true)
        #expect(i[MPNowPlayingInfoPropertyMediaType] as? UInt == MPNowPlayingInfoMediaType.audio.rawValue)
    }

    @Test func artworkGoesInWhenGiven() {
        let art = Player.artwork(UIImage())
        let i = Player.nowPlayingInfo(Player.State(station: station), artwork: art)
        #expect(i?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork === art)
        #expect(info()[MPMediaItemPropertyArtwork] == nil)
    }

    @Test func noStationClearsIt() {
        #expect(Player.nowPlayingInfo(Player.State(), artwork: nil) == nil)
    }
}

// MARK: Artwork

/// An Apple TV showed a blank note for the cached thumbnail; it gets a plain
/// bitmap at the size it asks for.
@Suite struct NowPlayingArtwork {
    private let picture = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200)).image { ctx in
        UIColor.red.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
    }

    @Test func scalesDownToFitTheSizeAsked() throws {
        let image = try #require(Player.artwork(picture).image(at: CGSize(width: 100, height: 100)))
        #expect(image.size == CGSize(width: 100, height: 50))
        #expect(image.scale == 1)
    }

    @Test func neverScalesUp() throws {
        let image = try #require(Player.artwork(picture).image(at: CGSize(width: 2000, height: 2000)))
        #expect(image.size == CGSize(width: 400, height: 200))
    }

    @Test func zeroSizeIsFullSize() throws {
        let image = try #require(Player.artwork(picture).image(at: .zero))
        #expect(image.size == CGSize(width: 400, height: 200))
    }

    /// MediaPlayer asks for the image on its own queue; a closure isolated to
    /// the main actor trapped there.
    @Test func drawsOffTheMainActor() async {
        let art = Player.artwork(picture)
        let size = await Task.detached { art.image(at: CGSize(width: 50, height: 50))?.size }.value
        #expect(size == CGSize(width: 50, height: 25))
    }
}

// MARK: Stream titles

@Suite struct StreamTitles {
    @Test func setsArtistAndSongTogether() {
        let next = Player.State(status: .playing, station: station, song: "Old", artist: "Was")
            .titled("'Tom &amp; Jerry - New'")
        #expect(next.artist == "Tom & Jerry")
        #expect(next.song == "New")
        #expect(next.status == .playing)
    }
}

// MARK: The player

/// These share `Player.shared`, so they run one at a time, each from a state
/// staged without the network.
@MainActor @Suite(.serialized) struct AirPlayPlayer {
    private let player = Player.shared

    init() {
        player.stop()
        player.stage(Player.State(status: .playing, station: station, song: "S", artist: "A", hasPlayed: true))
    }

    /// Left on, an Apple TV fetches the stream URL itself, and a
    /// `pudding-stream:` URL only opens in this app: it spun forever.
    @Test func sendsTheAudioFromThisDevice() {
        #expect(player.allowsExternalPlayback == false)
    }

    /// An Apple TV sends play when its player opens; restarting cut the audio.
    @Test func playWhilePlayingIsIgnored() {
        player.resume()
        #expect(player.state.status == .playing)
        #expect(player.state.song == "S")
    }

    @Test func aSongChangeIsSentOnce() {
        let before = player.nowPlayingWrites
        player.stage(player.state.titled("B - T"))
        #expect(player.nowPlayingWrites == before + 1)
    }

    private func routeChange(_ reason: AVAudioSession.RouteChangeReason) {
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification, object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
    }

    /// Headphones out or Bluetooth gone: stop rather than play out loud.
    @Test func losingTheDeviceStops() {
        routeChange(.oldDeviceUnavailable)
        #expect(player.state.status == .stopped)
        player.stop()
    }

    /// Picking AirPlay (or any new output) carries on playing.
    @Test(arguments: [
        AVAudioSession.RouteChangeReason.newDeviceAvailable, .override, .categoryChange,
        .routeConfigurationChange,
    ])
    func otherRouteChangesKeepPlaying(_ reason: AVAudioSession.RouteChangeReason) {
        routeChange(reason)
        #expect(player.state.status == .playing)
        player.stop()
    }
}
