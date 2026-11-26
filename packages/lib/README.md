# @pudding/lib

Things the Pudding apps share.

- `default-streams.m3u8`: the stations a fresh install starts with. Desktop
  embeds it at compile time (`include_str!` in `src-tauri/src/lib.rs`); mobile's
  "Bundle web build" phase copies it into the app for `Stations.swift` to seed
  from. Read the header before adding a station: each one needs the operator's
  permission on record.
- `logo.svg`: the source of every app icon and the website favicon. After
  editing it, run `pnpm gen:icons` (`icons.sh`, with `icon.json` for the
  `tauri icon` settings) and commit the generated files.
- `png.mjs`: a dependency-free PNG decoder and encoder, for comparing decoded
  pixels and writing App Store images with no alpha channel. Used by desktop's
  screenshot suite and `pnpm caliper`, and by mobile's screenshot runner.
