// iPhone App Store posters: a headline over a scaled capture of the app.
//
// Desktop's posters (apps/desktop/e2e/screenshots/poster.mjs) lay each window
// in at 1:1 device pixels, because a Mac window is smaller than the store's
// frame. A phone isn't: the capture is already the full 1320 × 2868 the store
// asks for, so making room for a headline means scaling it down, and once it is
// scaled there's nothing for a separate compositing step to protect. So WebKit
// draws the whole poster, the capture included, and the look is carried over
// from desktop's rather than its code: the same ground (the Pistachio accent
// pair as a vertical ramp), the same display type and the same lift.
import { readFile } from 'node:fs/promises';
import { webkit } from '@playwright/test';
import { decodePNG, encodePNG } from '../../../../packages/lib/png.mjs';
import { SCREEN } from './simulator.mjs';

// 440 × 956 CSS px at 3x is 1320 × 2868: the 6.9" iPhone size App Store
// Connect requires, and the size the capture already is.
const SCALE = 3;
const FRAME = { width: SCREEN.width / SCALE, height: SCREEN.height / SCALE };

// The screen, as drawn on the poster. The capture keeps its proportions, so
// the width decides everything else.
const SHOT_WIDTH = 336;
const ASPECT = SCREEN.height / SCREEN.width;
const SHOT_BOTTOM = 44;

// A poster with several faces tiles them two by two, filled down each column
// (desktop's themes poster puts one mode per column), with one gap on both axes.
// The grid fills exactly the single screen's box, top and bottom, so every
// poster's headline sits in the same band and the set's phones start and stand
// on the same lines as the carousel swipes.
const GRID_GAP = 20;

/** Where each capture sits, in CSS px. */
function slots(count) {
  const single = Math.round(SHOT_WIDTH * ASPECT);
  const top = FRAME.height - single - SHOT_BOTTOM;
  if (count === 1) return [{ left: (FRAME.width - SHOT_WIDTH) / 2, top, width: SHOT_WIDTH, height: single }];
  if (count !== 4) throw new Error(`A poster tiles one capture or four, not ${count}`);
  const height = (single - GRID_GAP) / 2;
  const width = height / ASPECT;
  const left = (FRAME.width - width * 2 - GRID_GAP) / 2;
  return [0, 1, 2, 3].map((i) => ({
    left: left + Math.floor(i / 2) * (width + GRID_GAP),
    top: top + (i % 2) * (height + GRID_GAP),
    width, height,
  }));
}

// The headline is centred in the band above the screen, as on desktop, and
// each margin has to keep at least this much. Two lines fit; a third fails.
const CAPTION_CLEARANCE = 20;

function html({ headline }, captureURLs) {
  const placed = slots(captureURLs.length);
  const band = Math.min(...placed.map((slot) => slot.top));
  return `<!doctype html><meta charset="utf-8"><title>poster</title><style>
  html, body { margin: 0; padding: 0; }
  body {
    width: ${FRAME.width}px; height: ${FRAME.height}px; overflow: hidden; position: relative;
    /* Desktop's poster ground: the Pistachio pair, --accent at the top down
       to --accent-dim, with dark type because the whole ramp is light. */
    background: linear-gradient(180deg, #b5d17a 0%, #7e9152 100%);
    color: #0f1311;
    font-family: -apple-system, BlinkMacSystemFont, sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  .caption {
    position: absolute; left: 28px; right: 28px; top: 0; height: ${band}px;
    display: flex; align-items: center; justify-content: center; text-align: center;
  }
  /* Desktop's 54px on a 1280px frame is about 4% of its width; this is 9%,
     because a phone poster is seen as a thumbnail a third the size. */
  h1 { margin: 0; font-size: 38px; line-height: 1.08; font-weight: 780; letter-spacing: -0.032em; text-wrap: balance; }
  /* The capture comes masked to the screen's own rounded shape (simctl's
     --mask=alpha), so a drop-shadow follows the real corners and nothing here
     has to know their radius. Same two-layer lift as desktop's windows. */
  img {
    position: absolute;
    filter: drop-shadow(0 16px 36px rgba(26, 32, 20, 0.42)) drop-shadow(0 2px 6px rgba(26, 32, 20, 0.30));
  }
</style>
<div class="caption"><h1>${escapeHTML(headline)}</h1></div>
${captureURLs.map((url, i) => `<img src="${url}" style="left: ${placed[i].left}px; top: ${placed[i].top}px; ` +
  `width: ${placed[i].width}px; height: ${placed[i].height}px;">`).join('\n')}`;
}

const escapeHTML = (text) => text.replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[c]);

/** Each item is `{ poster, captures }`; returns the encoded PNG for each, in order. */
export async function renderPosters(items) {
  const browser = await webkit.launch();
  try {
    const page = await browser.newPage({ deviceScaleFactor: SCALE, viewport: FRAME });
    const out = [];
    for (const { poster, captures } of items) {
      const shots = await Promise.all(captures.map((file) => readFile(file)));
      // The faces of a poster exist to differ. Two identical captures mean a
      // launch argument never reached the app, and the poster would show one
      // colour twice under a headline about choosing colours.
      const pixels = shots.map((bytes) => decodePNG(bytes).data);
      for (const [i, a] of pixels.entries()) {
        const twin = pixels.findIndex((b, j) => j > i && b.equals(a));
        if (twin >= 0) throw new Error(`${poster.id}: ${poster.faces[i].id} and ${poster.faces[twin].id} captured identically`);
      }
      const urls = shots.map((bytes) => `data:image/png;base64,${bytes.toString('base64')}`);
      const band = Math.min(...slots(urls.length).map((slot) => slot.top));
      await page.setContent(html(poster, urls), { waitUntil: 'load' });
      await page.evaluate(() => document.fonts.ready);
      const box = await page.evaluate(() => {
        const r = document.querySelector('h1').getBoundingClientRect();
        return { top: r.top, bottom: r.bottom };
      });
      const margins = [box.top, band - box.bottom];
      if (Math.min(...margins) < CAPTION_CLEARANCE) {
        throw new Error(`${poster.id}'s headline leaves ${margins.map((m) => m.toFixed(1)).join('px and ')}px ` +
          `around it, under the ${CAPTION_CLEARANCE}px each side needs. Shorten the copy.`);
      }
      const shot = decodePNG(await page.screenshot({ type: 'png' }));
      if (shot.width !== SCREEN.width || shot.height !== SCREEN.height) {
        throw new Error(`Poster ${poster.id} came out ${shot.width}×${shot.height}, not ${SCREEN.width}×${SCREEN.height}`);
      }
      // App Store screenshots can't carry an alpha channel at all, opaque or
      // not, so the PNG is written as plain RGB (colour type 2).
      const rgba = shot.channels === 4 ? shot.data : toRGBA(shot);
      out.push(encodePNG(shot.width, shot.height, rgba, [], { rgb: true }));
    }
    return out;
  } finally {
    await browser.close();
  }
}

function toRGBA({ width, height, channels, data }) {
  const rgba = Buffer.alloc(width * height * 4, 255);
  for (let i = 0; i < width * height; i++) data.copy(rgba, i * 4, i * channels, i * channels + 3);
  return rgba;
}
