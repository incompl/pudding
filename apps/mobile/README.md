# Pudding Mobile

Pudding's internet radio for iPhone: play, add, edit, reorder, remove and search
stations.

## Shape

- **A native SwiftUI app** (`ios/`). There's no Tauri or Rust on mobile.
  Desktop needs Rust for decoding local files, and the radio-only app doesn't.
- **Audio is AVPlayer** (`Player.swift`), on the system audio session, which
  gives background play, lock-screen controls, AirPlay and call interruptions.
- **Stations are app settings** stored natively, not a portable M3U file like
  desktop's stream list. A fresh install seeds them from desktop's defaults
  (`packages/lib/default-streams.m3u8`).

Libraries and frameworks get added when the code in hand needs them, not ahead
of time.

## Running

```sh
pnpm sim          # build and run in the iOS Simulator
pnpm test         # unit tests (ios/PuddingMobileTests), in the Simulator
```

Needs Xcode with an iOS simulator runtime (`xcodebuild -downloadPlatform iOS`).
`PUDDING_SIM=<name or UDID>` picks a specific simulator for either.

The tests use Swift Testing and run hosted in the app, so they can reach its
internals with `@testable import`. Anything that saves hands the store its own
`persist` rather than writing the simulator's real station list.

AirPlay can't run in the Simulator, so `AirPlayTests` checks what the app hands
the system: the Now Playing info and artwork, and how playback reacts to the
receiver and to route changes. Before a release, check on a real Apple TV:

- The station plays, and keeps playing when you pick the Apple TV.
- The station logo shows, not a blank music note.
- A song change shows the new song and artist together.
- Opening the player on the TV doesn't cut the audio.
- Picking the phone again carries on; unplugging headphones stops.

Screenshots of the app in staged states (long names, errors, large text, …) and
the App Store posters come from `pnpm mobile:screenshots` and
`pnpm mobile:posters`; see [scripts/screenshots](scripts/screenshots/README.md).

## How the pieces connect

- `ios/PuddingMobile/` is an Xcode folder-synced group: Swift files dropped in
  are compiled without editing `project.pbxproj`. `ios/PuddingMobileTests/`
  works the same way for the test target.
- The **Bundle default stations** phase copies
  `packages/lib/default-streams.m3u8` into the app for `Stations.swift` to seed
  from.
- `ios/Info.plist` holds only keys that build settings can't express. It's
  merged into the generated Info.plist.
