// A contact sheet of station tiles: each image fitted on the square the app
// fills for it (UIImage.edgeFill), on the page, in both themes. For judging the
// fill rule across many logos at once instead of the few on one phone.
//
//   node scripts/tile-sheet.mjs                     the default stations and
//                                                   the screenshot fixtures
//   --m3u <file>        stations whose tvg-logo art to fetch (repeatable;
//                       an exported station list works)
//   --images <dir>      local images to add (repeatable)
//   --out <dir>         the folder (default .screenshots/tiles); reruns
//                       into the same folder keep earlier labels
//   --label <name>      this run's name on the sheet (default "current")
//   --skip-build        reuse the last test build
//
// The fills come from the real Swift code, run in the simulator by
// PuddingMobileTests/TileSheetTests.swift; this script fetches the art,
// runs that test, and lays out what it wrote. Run it once, change the rule,
// run it again with another --label, and the sheet shows both side by side.
import { execFileSync } from 'node:child_process';
import { copyFile, mkdir, readdir, readFile, writeFile } from 'node:fs/promises';
import { existsSync, statSync } from 'node:fs';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { fileURLToPath } from 'node:url';

const MOBILE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ROOT = path.resolve(MOBILE, '../..');

const { values: opts } = parseArgs({
  options: {
    m3u: { type: 'string', multiple: true },
    images: { type: 'string', multiple: true },
    out: { type: 'string' },
    label: { type: 'string' },
    'skip-build': { type: 'boolean' },
  },
});
const custom = opts.m3u || opts.images;
const m3us = opts.m3u ?? (custom ? [] : [path.join(ROOT, 'packages/lib/default-streams.m3u8')]);
const imageDirs = opts.images ?? (custom ? [] : [path.join(MOBILE, 'scripts/screenshots/images')]);
const out = path.resolve(opts.out ?? path.join(MOBILE, '.screenshots/tiles'));
const label = opts.label ?? 'current';
const images = path.join(out, 'images');
await mkdir(images, { recursive: true });

// Station art, named after the station so the sheet says whose it is.
for (const file of m3us) {
  const lines = (await readFile(file, 'utf8')).split('\n');
  for (const line of lines) {
    const m = line.match(/^#EXTINF:[^,]*tvg-logo="([^"]+)"[^,]*,(.*)$/);
    if (!m || !/^https?:/.test(m[1])) continue;
    const [, url, name] = m;
    const ext = path.extname(new URL(url).pathname).toLowerCase() || '.img';
    const dest = path.join(images, `${name.trim().replace(/[/\\:]/g, '-')}${ext}`);
    if (existsSync(dest)) continue;
    process.stdout.write(`Fetching ${name.trim()}… `);
    try {
      const res = await fetch(url, { headers: { 'User-Agent': 'Pudding' } });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      await writeFile(dest, Buffer.from(await res.arrayBuffer()));
      console.log('ok');
    } catch (e) {
      console.log(`skipped (${e.message})`);
    }
  }
}
for (const dir of imageDirs) {
  for (const file of await readdir(dir)) {
    if (/\.(png|jpe?g|gif|webp|heic)$/i.test(file)) await copyFile(path.join(dir, file), path.join(images, file));
  }
}

console.log(`Running the fill rule as "${label}"…`);
const device = execFileSync(path.join(MOBILE, 'scripts/pick-sim.sh'), { encoding: 'utf8' }).trim();
const dest = /^[0-9A-F-]{36}$/i.test(device) ? `id=${device}` : `platform=iOS Simulator,name=${device}`;
execFileSync('xcodebuild', [
  opts['skip-build'] ? 'test-without-building' : 'test', '-quiet',
  '-project', path.join(MOBILE, 'ios/PuddingMobile.xcodeproj'),
  '-scheme', 'PuddingMobile',
  '-destination', dest,
  '-derivedDataPath', path.join(MOBILE, 'ios/build/test'),
  '-only-testing:PuddingMobileTests/TileSheet',
], {
  stdio: 'inherit',
  env: { ...process.env, TEST_RUNNER_TILE_SHEET_DIR: out, TEST_RUNNER_TILE_SHEET_LABEL: label },
});

// Every label run into this folder, oldest first, so a later run reads as
// "after".
const runs = [];
for (const file of (await readdir(out)).filter((f) => /^fills-.*\.json$/.test(f))) {
  const full = path.join(out, file);
  runs.push({
    label: file.slice('fills-'.length, -'.json'.length),
    fills: JSON.parse(await readFile(full, 'utf8')),
    time: statSync(full).mtimeMs,
  });
}
runs.sort((a, b) => a.time - b.time);
const files = [...new Set(runs.flatMap((r) => Object.keys(r.fills)))].sort();

const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const tile = (file, fill) => fill
  ? `<div class="tile" style="background:${fill}"><img src="images/${encodeURIComponent(file)}" onload="if (this.naturalWidth === this.naturalHeight) this.classList.add('square')"></div><code>${fill}</code>`
  : '<div class="tile none"></div><code>—</code>';
const html = `<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Station tiles</title>
<style>
  body { margin: 0; padding: 16px; font: 13px -apple-system, system-ui, sans-serif; background: #888; color: #111; }
  table { border-collapse: collapse; }
  th { text-align: left; padding: 6px 10px; font-weight: 600; }
  td { padding: 10px; vertical-align: top; text-align: center; }
  td.name { text-align: left; max-width: 160px; overflow-wrap: anywhere; }
  td.dark { background: #000; color: #aaa; }
  td.light { background: #fff; color: #555; }
  .tile { width: 120px; height: 120px; border-radius: 10px; overflow: hidden; display: grid; place-items: center; margin-bottom: 4px; }
  .tile img { width: 100%; height: 100%; object-fit: contain; }
  /* A square image covers its tile in the app, hiding the fill; inset here
     so the fill shows as a frame around it, to judge the seam. */
  .tile img.square { width: 70%; height: 70%; }
  code { font-size: 11px; }
</style>
<table>
<tr><th>Image</th>${runs.map((r) => `<th>${esc(r.label)} · dark</th>`).join('')}${runs.map((r) => `<th>${esc(r.label)} · light</th>`).join('')}</tr>
${files.map((f) => `<tr><td class="name">${esc(f)}</td>${
  runs.map((r) => `<td class="dark">${tile(f, r.fills[f]?.dark)}</td>`).join('')}${
  runs.map((r) => `<td class="light">${tile(f, r.fills[f]?.light)}</td>`).join('')}</tr>`).join('\n')}
</table>
`;
await writeFile(path.join(out, 'index.html'), html);
console.log(`\n${files.length} images, ${runs.length} run(s): ${path.join(out, 'index.html')}`);
