import SwiftUI

@main
struct PuddingMobileApp: App {
    init() {
        #if DEBUG
        Fixture.stage()
        #endif
        // Siri learns the station names (Siri.swift); a fresh install's
        // seeded list never goes through a save that would tell it.
        PuddingShortcuts.updateAppShortcutParameters()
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
