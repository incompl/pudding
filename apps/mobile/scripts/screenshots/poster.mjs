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
const SHOT_HEIGHT = Math.round(SHOT_WIDTH * SCREEN.height / SCREEN.width);
const SHOT_TOP = FRAME.height - SHOT_HEIGHT - 44;

// The headline is centred in the band above the screen, as on desktop, and
// each margin has to keep at least this much. Two lines fit; a third fails.
const CAPTION_CLEARANCE = 20;

function html({ headline }, captureURL) {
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
    position: absolute; left: 28px; right: 28px; top: 0; height: ${SHOT_TOP}px;
    display: flex; align-items: center; justify-content: center; text-align: center;
  }
  /* Desktop's 54px on a 1280px frame is about 4% of its width; this is 9%,
     because a phone poster is seen as a thumbnail a third the size. */
  h1 { margin: 0; font-size: 38px; line-height: 1.08; font-weight: 780; letter-spacing: -0.032em; text-wrap: balance; }
  /* The capture comes masked to the screen's own rounded shape (simctl's
     --mask=alpha), so a drop-shadow follows the real corners and nothing here
     has to know their radius. Same two-layer lift as desktop's windows. */
  img {
    position: absolute; left: ${(FRAME.width - SHOT_WIDTH) / 2}px; top: ${SHOT_TOP}px;
    width: ${SHOT_WIDTH}px; height: ${SHOT_HEIGHT}px;
    filter: drop-shadow(0 16px 36px rgba(26, 32, 20, 0.42)) drop-shadow(0 2px 6px rgba(26, 32, 20, 0.30));
  }
</style>
<div class="caption"><h1>${escapeHTML(headline)}</h1></div>
<img src="${captureURL}">`;
}

const escapeHTML = (text) => text.replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[c]);

/** Each item is `{ poster, capture }`; returns the encoded PNG for each, in order. */
export async function renderPosters(items) {
  const browser = await webkit.launch();
  try {
    const page = await browser.newPage({ deviceScaleFactor: SCALE, viewport: FRAME });
    const out = [];
    for (const { poster, capture } of items) {
      const url = `data:image/png;base64,${(await readFile(capture)).toString('base64')}`;
      await page.setContent(html(poster, url), { waitUntil: 'load' });
      await page.evaluate(() => document.fonts.ready);
      const box = await page.evaluate(() => {
        const r = document.querySelector('h1').getBoundingClientRect();
        return { top: r.top, bottom: r.bottom };
      });
      const margins = [box.top, SHOT_TOP - box.bottom];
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
