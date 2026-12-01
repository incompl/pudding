#!/bin/sh
# Run Pudding Mobile's unit tests (ios/PuddingMobileTests) in the iOS Simulator,
# then print a one-line result (and any failures) from the result bundle:
# xcodebuild's -quiet output says nothing at all when everything passes.
#
# PUDDING_SIM=<device name or UDID> picks the simulator, as for sim.sh.
set -eu
cd "$(dirname "$0")/.."

device=$(scripts/pick-sim.sh)
case "$device" in
  *-*-*-*-*) dest="id=$device" ;;
  *) dest="platform=iOS Simulator,name=$device" ;;
esac

results=ios/build/test/last.xcresult
# xcodebuild refuses to write over an existing bundle.
rm -rf "$results"

status=0
xcodebuild test -quiet \
  -project ios/PuddingMobile.xcodeproj \
  -scheme PuddingMobile \
  -destination "$dest" \
  -derivedDataPath ios/build/test \
  -resultBundlePath "$results" || status=$?

# A build failure leaves no bundle; xcodebuild has already said why.
if [ -d "$results" ]; then
  xcrun xcresulttool get test-results summary --path "$results" | python3 -c '
import json, sys
d = json.load(sys.stdin)
print("\n%(result)s: %(passedTests)d passed, %(failedTests)d failed, %(skippedTests)d skipped" % d)
for f in d.get("testFailures", []):
    print("  ✗ %(testName)s: %(failureText)s" % f)
'
fi
exit $status
