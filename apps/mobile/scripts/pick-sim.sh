#!/bin/sh
# Prints the simulator to use: $PUDDING_SIM (a device name or UDID) when set,
# else the newest iPhone available.
set -eu
if [ -n "${PUDDING_SIM:-}" ]; then
  echo "$PUDDING_SIM"
  exit 0
fi
xcrun simctl list devices available -j | node -e '
  const { devices } = JSON.parse(require("fs").readFileSync(0, "utf8"));
  const ios = Object.keys(devices).filter((r) => r.includes("iOS")).sort().reverse();
  for (const r of ios) {
    const phone = devices[r].find((d) => d.name.startsWith("iPhone"));
    if (phone) { console.log(phone.udid); process.exit(0); }
  }
  process.exit(1);
' || {
  echo "No iPhone simulator found. Install one: xcodebuild -downloadPlatform iOS" >&2
  exit 1
}
