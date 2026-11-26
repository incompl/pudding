import SwiftUI

@main
struct PuddingMobileApp: App {
    init() {
        #if DEBUG
        Fixture.stage()
        #endif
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
