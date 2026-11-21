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
- [ ] **Check Dynamic Type on a device.** Content text now scales; the
      headers stay fixed like UIKit's nav bar. Look at Now Playing at the
      accessibility sizes, where the hanging song may crowd the play button.
- [ ] **App icon.** No asset catalog or icon yet; needed before TestFlight.

## Minor

- [ ] `ImageCache` refetches failed URLs on every row appearance. Fine at ~20
      stations. (Memory is now a dictionary of images scaled to 1200px, not an
      `NSCache` of full-size ones.)
- [ ] Now Playing's edge swipe fires on a threshold rather than tracking the
      finger, so it feels unlike the system back gesture.
