# Mobile screenshots and App Store posters

From the repository root:

```sh
pnpm mobile:screenshots                       # every UI state, both ways up
pnpm mobile:screenshots -- --only list-long   # some of them (comma-separated)
pnpm mobile:posters                           # rewrite apps/mobile/app-store/posters
```

`--skip-build` reuses the last Debug build. `--out <dir>` picks the folder;
by default each run gets its own under `apps/mobile/.screenshots/` (ignored by
git), with an `index.html` contact sheet and the fixture JSON for every scene.

## How it works

The app stages the state itself. `Fixture.swift` (Debug builds only) reads a
JSON file named by the `PUDDING_FIXTURE` environment variable at launch and
uses it for the station list, the player state, the open screen (list, Now
Playing, Settings, Add or Edit Station), Edit mode and the search text. Nothing
staged is saved, and the player never reaches AVPlayer or the network. Without
the variable the app is unchanged. Two things come from the simulator rather
than the fixture: the theme, through launch arguments (`-themeMode light` lands
in UserDefaults' argument domain, which `Theme` reads), and the text size,
through `simctl ui content_size`.

`scenes.mjs` holds the mock data and every scene. All captures come from one
dedicated simulator, **Pudding Screenshots** (an iPhone 17 Pro Max), created on
the first run. Keeping it separate means the status-bar override (9:41, full
signal and battery) and text-size changes never touch the simulator you develop
on. Each scene is a fresh launch, and a capture is accepted once two in a row
match. Marquees are held at their start in fixture mode, because a line that
scrolls forever would never settle.

Station art is the photography in `apps/desktop/images`. Stations keep made-up
`https://art.example.com/…` URLs, because the Edit Station form shows the URL,
and the image cache is seeded from the files on disk.

## Landscape

Every testing scene is captured twice, portrait and landscape, and the contact
sheet shows the pair side by side. Posters are portrait only. `simctl` has no
way to rotate a device, so a landscape fixture carries `"orientation":
"landscape"` and the app turns its own window (`requestGeometryUpdate`, to
landscape-right). The capture still comes off the display upright, with the
interface on its side, so the runner rotates the PNG a quarter turn to match.

## Posters

An iPhone capture is already the store's full 1320 × 2868 (the 6.9" size), so
unlike desktop's posters, which lay windows in at 1:1, this one has to be scaled
down to make room for the headline. WebKit renders the whole poster: desktop's
Pistachio ramp and display type, with the capture masked to the screen's
rounded shape (`simctl io screenshot --mask=alpha`) and a drop shadow. The
output is checked for the right size and written with no alpha channel, as App
Store Connect requires. A poster file is only rewritten when its pixels change,
so `git diff` after a run lists the posters that moved.

## What is shared with desktop

- `packages/lib/png.mjs`, the PNG codec.
- The poster's look, copied rather than imported: desktop's chrome is built
  around 1:1 compositing and its multi-window layouts, which a scaled phone
  capture doesn't need.

Everything else is separate. Desktop drives a Tauri app over its e2e bridge
and captures macOS windows, and mobile launches a simulator app into a fixture.

## Adding a scene

Add an entry to `screens` (or `posters`) in `scenes.mjs`. A poster with
`faces` instead of a `fixture` (see `03-themes`) is one launch per face, each
with its own `args` and `fixture`, tiled two by two and filled down each column.
The run fails if any two faces capture identically, which means a launch
argument never reached the app. If it needs a state
the fixture can't express yet, add a field to `Fixture` and set it up in
`Fixture.stage()` or `StationList.init`.
