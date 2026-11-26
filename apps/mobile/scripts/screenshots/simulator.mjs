// The simulator half of the screenshot runner: build, a dedicated device, and
// launching the app into a fixture. Everything goes through `xcrun simctl`.
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';
import { decodePNG } from '../../../../packages/lib/png.mjs';

const run = promisify(execFile);
const simctl = async (...args) => (await run('xcrun', ['simctl', ...args], { maxBuffer: 64 << 20 })).stdout;

export const MOBILE = path.resolve(import.meta.dirname, '../..');
const APP = path.join(MOBILE, 'ios/build/Debug-iphonesimulator/PuddingMobile.app');

// The device every capture comes from. It is its own simulator, not whichever
// one `pnpm sim` uses, so the status bar override, the text size and the
// installed build never leak into the simulator you develop on. iPhone 17 Pro
// Max because its screen is 1320 × 2868, the App Store's 6.9" size, so a
// poster's capture is the size the store asks for in the first place.
const DEVICE_NAME = 'Pudding Screenshots';
const DEVICE_TYPE = 'com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max';
export const SCREEN = { width: 1320, height: 2868 };

/** Same build as scripts/sim.sh: Debug, because fixtures are Debug only. */
export async function build() {
  await run('xcodebuild', [
    '-quiet', '-project', 'ios/PuddingMobile.xcodeproj', '-target', 'PuddingMobile',
    '-configuration', 'Debug', '-sdk', 'iphonesimulator', 'ARCHS=arm64',
    `SYMROOT=${path.join(MOBILE, 'ios/build')}`,
  ], { cwd: MOBILE, maxBuffer: 64 << 20 });
}

/** Finds or creates the screenshot device, boots it, and installs the app. */
export async function prepare() {
  const { devices } = JSON.parse(await simctl('list', 'devices', 'available', '-j'));
  let udid = Object.values(devices).flat().find((d) => d.name === DEVICE_NAME)?.udid;
  if (!udid) {
    const { runtimes } = JSON.parse(await simctl('list', 'runtimes', 'available', '-j'));
    const ios = runtimes.filter((r) => r.platform === 'iOS')
      .sort((a, b) => a.version.localeCompare(b.version, undefined, { numeric: true }));
    const runtime = ios.at(-1);
    if (!runtime) throw new Error('No iOS simulator runtime. Install one: xcodebuild -downloadPlatform iOS');
    udid = (await simctl('create', DEVICE_NAME, DEVICE_TYPE, runtime.identifier)).trim();
    console.log(`Created the "${DEVICE_NAME}" simulator (${runtime.name})`);
  }
  await simctl('bootstatus', udid, '-b');
  // Apple's marketing status bar. Reasserted every run: it doesn't survive a
  // reboot of the device.
  await simctl('status_bar', udid, 'override', '--time', '9:41', '--dataNetwork', 'wifi',
    '--wifiMode', 'active', '--wifiBars', '3', '--cellularMode', 'active', '--cellularBars', '4',
    '--operatorName', '', '--batteryState', 'discharging', '--batteryLevel', '100');
  await simctl('install', udid, APP);
  const bundle = (await run('/usr/libexec/PlistBuddy', ['-c', 'Print CFBundleIdentifier', path.join(APP, 'Info.plist')])).stdout.trim();
  return { udid, bundle };
}

/**
 * Launches the app into `fixtureFile` and returns the settled capture.
 * `args` are launch arguments (`-themeMode light`), which land in
 * UserDefaults' argument domain without being saved.
 */
export async function capture(device, { fixtureFile, args = [], contentSize = 'large', out, mask = 'ignored', landscape = false }) {
  await simctl('ui', device.udid, 'content_size', contentSize);
  // A fresh process per scene, so no state carries over from the one before.
  await simctl('terminate', device.udid, device.bundle).catch(() => {});
  await run('xcrun', ['simctl', 'launch', device.udid, device.bundle, ...args], {
    env: { ...process.env, SIMCTL_CHILD_PUDDING_FIXTURE: fixtureFile },
  });
  try {
    const shot = await settle(device, out, mask);
    if (!landscape) return shot;
    // simctl captures the display as it's built, upright, whatever way the
    // interface is turned. The fixture asks for landscape-right, which leaves
    // the interface's top along the capture's right edge, so a quarter turn
    // counter-clockwise (sips turns clockwise, hence 270) stands it upright.
    await run('sips', ['--rotate', '270', out]);
    return decodePNG(await readFile(out));
  } finally {
    await simctl('terminate', device.udid, device.bundle).catch(() => {});
  }
}

/** Puts back what scenes change on the device, so it's left at defaults. */
export async function reset(device) {
  await simctl('ui', device.udid, 'content_size', 'large');
}

// A capture is accepted once two in a row agree, which waits out the launch,
// sheet presentations and image fades without guessing how long they take. A
// screen that never agrees has something moving forever (the marquee is held
// still by the fixture for exactly this reason) and fails rather than
// publishing whichever frame it happened to be on.
const SETTLE_GAP_MS = 400;
const SETTLE_TRIES = 25;

async function settle(device, out, mask) {
  const shot = async (file) => {
    await simctl('io', device.udid, 'screenshot', '--type=png', `--mask=${mask}`, file);
    return decodePNG(await readFile(file));
  };
  await sleep(1000);
  let previous = await shot(out);
  for (let i = 0; i < SETTLE_TRIES; i++) {
    await sleep(SETTLE_GAP_MS);
    const next = await shot(out);
    if (next.data.equals(previous.data)) return next;
    previous = next;
  }
  throw new Error(`${path.basename(out)} never stopped changing after ${SETTLE_TRIES} captures`);
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
