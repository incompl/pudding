// Screenshots of Pudding Mobile in staged states, and the App Store posters
// made from them. See README.md beside this file.
//
//   pnpm screenshots                  every UI-testing screen, portrait and
//                                     landscape, into a new folder
//   pnpm screenshots -- --only list   one screen (repeatable, or comma-separated)
//   pnpm posters                      rewrite app-store/posters
//   pnpm docs-screenshots             the website documentation's captures
//   --skip-build                      reuse the last Debug build
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { decodePNG } from '../../../../packages/lib/png.mjs';
import { renderPosters } from './poster.mjs';
import { docs, fixtureImages, posters, screens } from './scenes.mjs';
import { build, capture, MOBILE, prepare, reset } from './simulator.mjs';

const { values: opts, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    only: { type: 'string', multiple: true },
    'skip-build': { type: 'boolean' },
    out: { type: 'string' },
  },
});
const mode = positionals[0] ?? 'screens';
const sets = { screens, posters, docs };
if (!sets[mode]) throw new Error(`Unknown mode "${mode}": screens, posters or docs`);

const all = sets[mode];
const only = opts.only?.flatMap((s) => s.split(','));
const scenes = only ? all.filter((s) => only.includes(s.id)) : all;
const unknown = only?.filter((id) => !all.some((s) => s.id === id)) ?? [];
if (unknown.length) throw new Error(`No ${mode} scene named ${unknown.join(', ')}`);

const stamp = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
const runDir = path.resolve(opts.out ?? path.join(MOBILE, '.screenshots', `${mode}-${stamp}`));
await mkdir(path.join(runDir, 'fixtures'), { recursive: true });

if (!opts['skip-build']) {
  console.log('Building…');
  await build();
}
const device = await prepare();

// The testing set captures every scene both ways up; a poster or a docs page
// is portrait. A poster with `faces` is one capture per face, each its own
// launch.
const orientations = mode === 'screens' ? ['portrait', 'landscape'] : ['portrait'];
const jobs = scenes.flatMap((scene) => (scene.faces ?? [null]).flatMap((face) =>
  orientations.map((orientation) => ({ scene, face, orientation }))));

const captures = [];
for (const [i, { scene, face, orientation }] of jobs.entries()) {
  const landscape = orientation === 'landscape';
  const shot = face ?? scene;
  const id = `${scene.id}${face ? `-${face.id}` : ''}${landscape ? '-landscape' : ''}`;
  const name = mode === 'posters' ? `${id}-capture`
    : mode === 'docs' ? id
    : `${String(all.indexOf(scene) + 1).padStart(2, '0')}-${id}`;
  const fixtureFile = path.join(runDir, 'fixtures', `${id}.json`);
  await writeFile(fixtureFile, JSON.stringify(
    { images: fixtureImages, ...shot.fixture, ...(landscape && { orientation }) }, null, 2));
  const out = path.join(runDir, `${name}.png`);
  process.stdout.write(`[${i + 1}/${jobs.length}] ${id}… `);
  await capture(device, {
    fixtureFile, out, landscape,
    args: shot.args, contentSize: shot.contentSize,
    // Posters want the screen's own rounded corners to cast a shadow from,
    // and the docs show the same phone shape.
    mask: mode === 'screens' ? 'ignored' : 'alpha',
  });
  console.log('ok');
  captures.push({ scene, orientation, file: out, name });
}
await reset(device);

if (mode === 'screens') {
  await writeFile(path.join(runDir, 'index.html'), contactSheet(captures));
  console.log(`\n${captures.length} screenshots in ${runDir}\nContact sheet: ${path.join(runDir, 'index.html')}`);
} else if (mode === 'docs') {
  console.log(`\n${captures.length} captures in ${runDir}`);
} else {
  const groups = [...Map.groupBy(captures, (c) => c.scene)];
  const rendered = await renderPosters(groups.map(([scene, shots]) => ({ poster: scene, captures: shots.map((s) => s.file) })));
  const dir = path.join(MOBILE, 'app-store/posters');
  await mkdir(dir, { recursive: true });
  for (const [i, [scene]] of groups.entries()) {
    const target = path.join(dir, `${scene.id}.png`);
    const before = await readFile(target).catch(() => null);
    // Only a change in pixels rewrites the file, so git diff after a run is
    // the list of posters that actually moved.
    if (before && decodePNG(before).data.equals(decodePNG(rendered[i]).data)) {
      console.log(`unchanged  ${path.relative(MOBILE, target)}`);
      continue;
    }
    await writeFile(target, rendered[i]);
    await writeFile(path.join(runDir, `${scene.id}.png`), rendered[i]);
    console.log(`${before ? 'updated' : 'created'}    ${path.relative(MOBILE, target)}`);
  }
  console.log(`\nCaptures and fixtures in ${runDir}`);
}

// One row per scene, its portrait and landscape captures side by side.
function contactSheet(items) {
  const rows = Map.groupBy(items, (item) => item.scene);
  const cells = [...rows].map(([scene, shots]) => `<section><h2>${shots[0].name.replace(/-landscape$/, '')}${scene.contentSize ? ` · ${scene.contentSize}` : ''}${scene.args ? ` · ${scene.args.join(' ')}` : ''}</h2>
  <div>${shots.map(({ name, orientation }) => `<a class="${orientation}" href="${name}.png"><img src="${name}.png" loading="lazy"></a>`).join('')}</div></section>`);
  return `<!doctype html><meta charset="utf-8"><title>Pudding Mobile screenshots</title><style>
  body { margin: 24px; font: 13px -apple-system, sans-serif; background: #222; color: #ddd; }
  main { display: grid; grid-template-columns: repeat(auto-fill, minmax(560px, 1fr)); gap: 32px; }
  h2 { font-size: 13px; font-weight: 500; margin: 0 0 8px; word-break: break-all; }
  section > div { display: flex; gap: 12px; align-items: flex-start; }
  /* Same height for both: a phone on its side is as tall as one upright is wide. */
  a.portrait { flex: 0 0 160px; } a.landscape { flex: 0 0 348px; }
  img { width: 100%; border-radius: 12px; display: block; }
</style><main>
${cells.join('\n')}
</main>`;
}
