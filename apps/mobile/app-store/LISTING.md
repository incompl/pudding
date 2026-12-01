# App Store listing copy

Draft. Copy each field below into App Store Connect. Every field is one
paragraph per line, so a paste keeps its line breaks. Apple's limit is in each
heading; re-count with `wc -m` after editing, since the subtitle and keywords
are close to theirs.

The description exists to answer Guideline 4.3 on the product page itself: the
store is full of radio apps, and nearly all of them are a station directory
with a player attached. A reviewer has to be able to tell from the first
paragraph and the bullet list below it that Pudding is the other kind: no
directory, your own stream URLs, and nothing between you and the station. Keep
that ordering — the differentiators come before the feature inventory, not
after it.

---

## App name (30 max)

Pudding Internet Radio

## Subtitle (30 max)

Your stations, nothing else

## Promotional text (170 max)

A minimal radio player for the stations you already love. Paste a stream URL, give it a name, and it's on your list. No account, no in-app purchases, no ads, no tracking.

## Keywords (100 max, comma separated, no spaces)

icecast,shoutcast,stream,m3u,pls,hls,aac,mp3,airplay,fm,live,station

## Copyright

2026 Greg Smith

## Description (4000 max)

Pudding is an internet radio player for the stations you already love.

WHAT MAKES PUDDING DIFFERENT

Most radio apps are a directory of thousands of stations with a player attached, and the station you actually want is either missing or buried. Pudding is for people who already know what they want to hear:

• Bring your own stations. Paste any stream URL from a station's website, give it a name and an optional image, and it's on your list.
• Minimal presentation. Your station list is the whole app, so there is nothing to browse past.
• Not a middleman. Pudding connects directly to the stream you entered. Nothing passes through a Pudding server, and there are no ads spliced in.
• Your list travels. Copy your list as an M3U playlist or paste one in. It's an open format that works in Pudding Desktop and other players.

FEATURES

• MP3, AAC, and HLS streams, plus .pls and .m3u links
• Live song and artist from ICY metadata, the standard SHOUTcast and Icecast stations use
• AirPlay and lock screen, with station art and the current song
• Press and hold the song to copy it or ask Siri about it on supported devices
• Light and dark themes in several flavors
• A few default stations to start with, included with the broadcasters' permission, which you can delete like any other

PRIVACY

Pudding collects nothing: no account, no telemetry, no ads. Your stations stay on your iPhone.

---

## Posters

`apps/mobile/app-store/posters/`, uploaded in filename order. Every one is
1320 × 2868 (the 6.9" size) with no alpha, composed by
`scripts/screenshots/poster.mjs` from fixture launches in the simulator —
regenerate with `pnpm mobile:posters`, never by hand. Headlines live in
`scripts/screenshots/scenes.mjs`.

The set is the description's argument in pictures, so each poster is here to
carry one claim from it. A reviewer reading Guideline 4.3 off the product page
sees the differentiator in the caption and the proof in the screen below it,
without installing the app.

| # | Poster | Caption | The claim it carries |
|---|---|---|---|
| 01 | `01-now-playing.png` | Internet radio. Beautifully simple. | The app at its best: Now Playing with full-size station art, the live song and artist, and one button. "Art first." The cover is desktop's lead-poster photograph, so the two stores' first images read as one product. |
| 02 | `02-stations.png` | Build your own station list. | "No directory": the station list is the whole app. Eleven stations, every one with art, and the current station above the search box. |
| 03 | `03-add-station.png` | Add a station by pasting its URL. | "Bring your own stations", the differentiator itself: Add Station filled in and ready, over the list in Edit mode. |
| 04 | `04-themes.png` | Pick your flavor. | Light and dark, each with flavors. Desktop's 05-themes on a phone: the same Now Playing four times, nothing different but the colours. |

Claims no poster carries, on purpose:

- **M3U import and export.** It's two rows in Settings, and the result is on
  the clipboard — a poster of it reads as a settings screen, not as a feature.
  It stays in the description's differentiators.
- **Background play, lock screen, AirPlay.** Each happens on a surface outside
  the app (the lock screen, Control Center, the route sheet), which the fixture
  runner doesn't capture and which looks like every other audio app anyway.
- **No account, no ads, direct connections.** An absence has nothing to
  photograph. These are description and privacy-label material.
