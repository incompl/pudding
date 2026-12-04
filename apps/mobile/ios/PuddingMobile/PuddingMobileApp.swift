import SwiftUI

@main
struct PuddingMobileApp: App {
    /// Takes Siri's play requests (MediaIntent.swift).
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    init() {
        #if DEBUG
        Fixture.stage()
        #endif
        // Siri learns the station names (MediaIntent.swift); a fresh
        // install's seeded list never goes through a save that would tell it.
        SiriStations.learn(Stations.load())
    }

    var body: some Scene {
        WindowGroup {
            StationList()
                // The window exists by now; push the saved mode onto it.
                .onAppear {
                    Theme.shared.apply()
                    #if DEBUG
                    Fixture.orient()
                    #endif
                }
        }
    }
}
