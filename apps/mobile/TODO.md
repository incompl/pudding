# Pudding Mobile TODO

From the first full review (2026-11-18). Ordered by how likely each is to bite.

## Bugs

- [ ] **Verify interruption resume on a device.** `.paused` no longer stops;
      interruptions, headphones unplugged, and stream end/failure each come
      through their own notification. Still to check: unplug headphones, confirm it
      stops; kill Wi-Fi mid-play, confirm "Reconnecting…" then an error after
      ~30s, and that Wi-Fi back within 30s resumes on its own (the loader now
      matches desktop's reconnect policy and reports give-up itself, since
      AVPlayer treated it as a stall and hung on "Connecting…").
