# Pudding Mobile TODO

From the first full review (2026-11-18). Ordered by how likely each is to bite.

## Bugs

- [ ] **Verify interruption resume on a device.** `.paused` no longer stops;
      interruptions, headphones unplugged, and stream end/failure each come
      through their own notification. Check: play, trigger Siri or call the
      phone, confirm it resumes; unplug headphones, confirm it stops; kill
      Wi-Fi mid-play, confirm an error shows rather than "playing" in silence.

## Improvements

- [ ] **Give audio back to other apps.** `stop()` never calls
      `setActive(false, options: .notifyOthersOnDeactivation)`, so a paused
      podcast doesn't resume when the radio stops.
- [ ] **http stations.** `StationForm` accepts `http://`, then ATS blocks it
      with Apple's error text. Under the https-only decision, either reject http
      in the form with a clear message or translate the ATS error.
- [ ] **Playlist fetch timeout.** `StreamURL.resolve` uses
      `URLSession.shared` (60s default), so a slow .pls host shows
      "Connecting…" for a minute. Use ~10s.
- [ ] **Station identity in one place.** The name + URL match is repeated in
      `StationRow.isActive`, `StationStore.open` and `StationStore.update`;
      put it in a helper on `Station`.
- [ ] **Accessibility.** Rows use `.onTapGesture`, so VoiceOver doesn't call
      them buttons (`.accessibilityAddTraits(.isButton)`). Fonts are fixed
      `.system(size:)`, so Dynamic Type doesn't scale anything; decide whether
      that's deliberate.
- [ ] **App icon.** No asset catalog or icon yet; needed before TestFlight.

## Minor

- [ ] `ImageCache` refetches failed URLs on every row appearance. Fine at ~20
      stations. (Memory is now a dictionary of images scaled to 1200px, not an
      `NSCache` of full-size ones.)
- [ ] Now Playing's edge swipe fires on a threshold rather than tracking the
      finger, so it feels unlike the system back gesture.
