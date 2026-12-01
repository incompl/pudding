import Foundation
import Testing
@testable import PuddingMobile

/// The station list as an app setting: seeded from the bundled defaults on a
/// fresh install, and never lost to data this build can't read.
@Suite final class StationStorage {
    private let suite = "PuddingMobileTests.\(UUID().uuidString)"
    private let storage: UserDefaults
    let a = Station(name: "A", url: "https://ex.am/a")
    let b = Station(name: "B", url: "https://ex.am/b", image: "https://ex.am/b.png")

    init() {
        storage = UserDefaults(suiteName: suite)!
    }

    deinit {
        storage.removePersistentDomain(forName: suite)
    }

    private func saved() -> [Station]? {
        storage.data(forKey: Stations.key).flatMap { try? JSONDecoder().decode([Station].self, from: $0) }
    }

    @Test func freshInstallSeedsAndSavesTheDefaults() {
        let defaults = Stations.bundled()
        #expect(!defaults.isEmpty)
        #expect(Stations.load(from: storage) == defaults)
        #expect(saved() == defaults)
    }

    @Test func readsBackWhatWasSaved() {
        Stations.save([a, b], to: storage)
        #expect(Stations.load(from: storage) == [a, b])
    }

    /// Deleting every station isn't a fresh install.
    @Test func emptyListStaysEmpty() {
        Stations.save([], to: storage)
        #expect(Stations.load(from: storage).isEmpty)
    }

    /// Data from a future build, or corrupted, is copied aside before the next
    /// save replaces it, and the app carries on with the defaults.
    @Test(arguments: ["not json", #"{"version":2,"stations":[]}"#, #"[{"title":"A"}]"#])
    func keepsUnreadableDataAside(_ text: String) {
        let unreadable = Data(text.utf8)
        storage.set(unreadable, forKey: Stations.key)

        #expect(Stations.load(from: storage) == Stations.bundled())
        #expect(storage.data(forKey: Stations.unreadableKey) == unreadable)
        // Loading alone doesn't overwrite it.
        #expect(storage.data(forKey: Stations.key) == unreadable)

        Stations.save([a], to: storage)
        #expect(saved() == [a])
        #expect(storage.data(forKey: Stations.unreadableKey) == unreadable)
    }
}
