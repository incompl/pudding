#!/bin/sh
# Build Pudding Mobile and run it in the iOS Simulator.
#
# PUDDING_SIM=<device name or UDID> picks the simulator; by default it's the
# newest iPhone available.
set -eu
cd "$(dirname "$0")/.."

device=$(scripts/pick-sim.sh)

xcodebuild -quiet \
  -project ios/PuddingMobile.xcodeproj \
  -target PuddingMobile \
  -configuration Debug \
  -sdk iphonesimulator \
  ARCHS=arm64 \
  SYMROOT="$PWD/ios/build"

app="ios/build/Debug-iphonesimulator/PuddingMobile.app"
bundle_id=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$app/Info.plist")

xcrun simctl boot "$device" 2>/dev/null || true  # already booted is fine
open -a Simulator
xcrun simctl install "$device" "$app"
xcrun simctl launch --terminate-running-process "$device" "$bundle_id"
