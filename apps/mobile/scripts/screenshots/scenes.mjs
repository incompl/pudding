// What the runner photographs. A scene is a fixture (the JSON Fixture.swift
// reads) plus what the simulator is set to around it: launch arguments for the
// theme, and the text size. `screens` are the UI-testing set; `posters` are the
// App Store images, each one a scene with a headline.
//
// Every station, song and artist here is invented. The art is the photography
// tracked in apps/desktop/images, the same pictures desktop's screenshot
// library uses, served to the app from disk under made-up web URLs.
import path from 'node:path';

const IMAGES = path.resolve(import.meta.dirname, '../../../desktop/images');
const art = (n) => `https://art.example.com/station-${n}.jpg`;
const images = {
  [art(1)]: path.join(IMAGES, 'sample album art 1.jpg'),
  [art(2)]: path.join(IMAGES, 'sample album art 2.jpg'),
  [art(3)]: path.join(IMAGES, 'sample album art 3.jpg'),
};

const station = (name, slug, image) => ({ name, url: `https://stream.example.com/${slug}`, ...(image && { image }) });

// Three with art and the rest on monograms, the mix a real list has.
const STATIONS = [
  station('Night Bus FM', 'nightbus', art(3)),
  station('Low Tide Radio', 'lowtide', art(2)),
  station('Velvet Hour', 'velvet', art(1)),
  station('Kitchen Table Folk', 'kitchen'),
  station('Static & Salt', 'static'),
  station('Morning Kettle', 'kettle'),
  station('Deep Pile Lounge', 'deeppile'),
  station('Second Shift Jazz', 'secondshift'),
];

const LONG_NAME = 'The Extraordinarily Long-Winded Late Night Listening Society Broadcasting Service';
const LONG_SONG = 'Variations on a Theme We Forgot Halfway Through (Extended Twelve-Minute Rehearsal Take)';
const LONG_ARTIST = 'The Reasonably Well-Known Orchestra of Somewhere Nobody Can Pronounce';

const playing = (stationIndex, song = 'Slow Lights', artist = 'Marina Okafor') =>
  ({ status: 'playing', station: stationIndex, song, artist });

const light = ['-themeMode', 'light'];

// The UI-testing set: the states the app can be in, and the content that
// stresses its layout. Every scene starts from a fresh launch.
export const screens = [
  // The list.
  { id: 'list', fixture: { stations: STATIONS } },
  { id: 'list-light', args: light, fixture: { stations: STATIONS } },
  { id: 'list-playing', fixture: { stations: STATIONS, player: playing(0) } },
  { id: 'list-playing-light', args: light, fixture: { stations: STATIONS, player: playing(0) } },
  { id: 'list-loading', fixture: { stations: STATIONS, player: { status: 'loading', station: 1 } } },
  { id: 'list-error', fixture: { stations: STATIONS, player: { status: 'error', station: 1, error: 'The network connection was lost.' } } },
  { id: 'list-stopped', fixture: { stations: STATIONS, player: { status: 'stopped', station: 2, song: 'Slow Lights', artist: 'Marina Okafor' } } },
  { id: 'list-empty', fixture: { stations: [] } },
  { id: 'list-many', fixture: { stations: Array.from({ length: 40 }, (_, i) => STATIONS[i % STATIONS.length]).map((s, i) => ({ ...s, name: `${s.name} ${i + 1}`, url: `${s.url}-${i}` })), player: playing(2) } },
  { id: 'list-search', fixture: { stations: STATIONS, query: 'ra' } },
  { id: 'list-search-none', fixture: { stations: STATIONS, query: 'zzz' } },
  { id: 'list-edit', fixture: { stations: STATIONS, editMode: true, player: playing(0) } },

  // Long and unusual text.
  { id: 'list-long', fixture: {
    stations: [station(LONG_NAME, 'long', art(1)), station(LONG_NAME.toUpperCase(), 'long-caps'), ...STATIONS],
    player: playing(0, LONG_SONG, LONG_ARTIST),
  } },
  { id: 'list-long-error', fixture: {
    stations: [station(LONG_NAME, 'long', art(1)), ...STATIONS],
    player: { status: 'error', station: 0, error: 'A server with the specified hostname could not be found, and three retries over the last thirty seconds all failed the same way.' },
  } },
  { id: 'list-scripts', fixture: {
    stations: [
      station('山下達郎のサンデー・ソングブック', 'jp', art(2)),
      station('Радио Ночной Автобус', 'ru'),
      station('إذاعة المساء', 'ar'),
      station('🎷 Jazz & ☕ Coffee', 'emoji'),
      station('(BBC) Radio 6', 'paren'),
      ...STATIONS.slice(0, 3),
    ],
    player: playing(0, 'クリスマス・イブ', '山下達郎'),
  } },

  // Now Playing.
  { id: 'nowplaying', fixture: { stations: STATIONS, player: playing(0), screen: 'nowPlaying' } },
  { id: 'nowplaying-light', args: light, fixture: { stations: STATIONS, player: playing(0), screen: 'nowPlaying' } },
  { id: 'nowplaying-no-song', fixture: { stations: STATIONS, player: { status: 'playing', station: 1 }, screen: 'nowPlaying' } },
  { id: 'nowplaying-song-only', fixture: { stations: STATIONS, player: { status: 'playing', station: 1, song: 'Station Identification' }, screen: 'nowPlaying' } },
  { id: 'nowplaying-no-art', fixture: { stations: STATIONS, player: playing(3), screen: 'nowPlaying' } },
  { id: 'nowplaying-loading', fixture: { stations: STATIONS, player: { status: 'loading', station: 0 }, screen: 'nowPlaying' } },
  { id: 'nowplaying-reconnecting', fixture: { stations: STATIONS, player: { status: 'loading', station: 0, song: 'Slow Lights', artist: 'Marina Okafor', hasPlayed: true }, screen: 'nowPlaying' } },
  { id: 'nowplaying-stopped', fixture: { stations: STATIONS, player: { status: 'stopped', station: 0, song: 'Slow Lights', artist: 'Marina Okafor' }, screen: 'nowPlaying' } },
  { id: 'nowplaying-error', fixture: { stations: STATIONS, player: { status: 'error', station: 0, error: 'The network connection was lost.' }, screen: 'nowPlaying' } },
  { id: 'nowplaying-long', fixture: {
    stations: [station(LONG_NAME, 'long', art(1))],
    player: playing(0, LONG_SONG, LONG_ARTIST), screen: 'nowPlaying',
  } },
  { id: 'nowplaying-long-no-art', fixture: {
    stations: [station(LONG_NAME, 'long')],
    player: playing(0, LONG_SONG, LONG_ARTIST), screen: 'nowPlaying',
  } },

  // Sheets.
  { id: 'settings', fixture: { stations: STATIONS, screen: 'settings' } },
  { id: 'settings-light', args: light, fixture: { stations: STATIONS, screen: 'settings' } },
  { id: 'add-station', fixture: { stations: STATIONS, screen: 'add', editMode: true } },
  { id: 'edit-station', fixture: { stations: STATIONS, screen: 'edit', editStation: 0, editMode: true } },
  { id: 'edit-station-long', fixture: {
    stations: [station(LONG_NAME, 'a-very/long/path/to/a/stream/that/goes/on/and/on.pls', art(1))],
    screen: 'edit', editStation: 0, editMode: true,
  } },

  // The largest text sizes, where truncation and wrapping show up first.
  { id: 'list-text-xxxl', contentSize: 'extra-extra-extra-large', fixture: { stations: STATIONS, player: playing(0) } },
  { id: 'list-text-ax5', contentSize: 'accessibility-extra-extra-extra-large', fixture: { stations: STATIONS, player: playing(0) } },
  { id: 'nowplaying-text-ax5', contentSize: 'accessibility-extra-extra-extra-large', fixture: { stations: STATIONS, player: playing(0), screen: 'nowPlaying' } },
];

// The lead poster's Now Playing, which the themes poster repeats in each
// appearance. The cover is desktop's lead-poster photograph (HERO_COVER in
// apps/desktop/scripts/gen-screenshot-library.mjs), so the two stores' first
// images read as one product.
const HERO_NOW_PLAYING = {
  stations: [station('Pudding FM', 'pudding', art(2)), ...STATIONS],
  player: playing(0, 'The Deep Sweetness', 'Fictional People'),
  screen: 'nowPlaying',
};

// The four appearances of the themes poster: desktop's THEME_FACES
// (apps/desktop/e2e/screenshots/scenes.mjs), so the two stores make the same
// claim with the same colours. One mode per column, dark on the left, as there.
// Each face sets only its own mode's accent, because that is how the app keeps
// one (darkAccent / lightAccent in Theme.swift).
const THEME_FACES = [
  { id: 'dark-pistachio', mode: 'dark', theme: 'pistachio' },
  { id: 'dark-blackberry', mode: 'dark', theme: 'blackberry' },
  { id: 'light-fruitpunch', mode: 'light', theme: 'fruitpunch' },
  { id: 'light-raspberry', mode: 'light', theme: 'raspberry' },
];

// App Store posters, in store order: the number in the file name is the
// position. Most are one capture of the full screen with a headline above it;
// one with `faces` is several captures, one per face, tiled two by two.
export const posters = [
  {
    id: '01-now-playing',
    headline: 'Internet radio, beautifully simple.',
    fixture: HERO_NOW_PLAYING,
  },
  {
    id: '02-stations',
    headline: 'Your station list. Nothing else.',
    fixture: {
      stations: [station('Pudding FM', 'pudding', art(2)), ...STATIONS],
      player: playing(0, 'The Deep Sweetness', 'Fictional People'),
    },
  },
  {
    // Desktop's 05-themes on a phone: the same screen four times, nothing
    // different but the colours.
    id: '03-themes',
    headline: 'Light or dark mode.',
    faces: THEME_FACES.map((face) => ({
      id: face.id,
      args: ['-themeMode', face.mode, face.mode === 'dark' ? '-darkAccent' : '-lightAccent', face.theme],
      fixture: HERO_NOW_PLAYING,
    })),
  },
];

export const fixtureImages = images;
