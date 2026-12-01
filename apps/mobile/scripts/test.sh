#!/bin/sh
# Run Pudding Mobile's unit tests (ios/PuddingMobileTests) in the iOS Simulator.
#
# PUDDING_SIM=<device name or UDID> picks the simulator, as for sim.sh.
set -eu
cd "$(dirname "$0")/.."

device=$(scripts/pick-sim.sh)
case "$device" in
  *-*-*-*-*) dest="id=$device" ;;
  *) dest="platform=iOS Simulator,name=$device" ;;
esac

xcodebuild test -quiet \
  -project ios/PuddingMobile.xcodeproj \
  -scheme PuddingMobile \
  -destination "$dest" \
  -derivedDataPath ios/build/test
