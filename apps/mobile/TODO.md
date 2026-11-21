# Pudding Mobile TODO

From the first full review (2026-11-18). Ordered by how likely each is to bite.

## Bugs

- [ ] **Verify interruption resume on a device.** `.paused` no longer stops;
      interruptions, headphones unplugged, and stream end/failure each come
      through their own notification. Check: play, trigger Siri or call the
      phone, confirm it resumes; unplug headphones, confirm it stops; kill
      Wi-Fi mid-play, confirm an error shows rather than "playing" in silence.
