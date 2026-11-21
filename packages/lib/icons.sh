#!/bin/sh
# Regenerate every app icon from logo.svg. Run after editing the logo; commit
# the output so app builds never need to render the SVG.
#
# - Desktop: `tauri icon` writes apps/desktop/src-tauri/icons/ (icon.json sets
#   the background of its iOS sizes).
# - Mobile: the 1024px iOS image becomes the single-size asset catalog icon,
#   flattened because App Store validation rejects an alpha channel. sips
#   has no "drop alpha", so it goes through a quality-100 JPEG (max error
#   6/255, invisible) rather than adding an image tool dependency.
#   The orb is 800px of the 1024 canvas, sized for macOS; Apple's own circular
#   iOS icons (Safari, Fitness) fill ~81%, so the iOS copy is cropped to 988px
#   of black margin and scaled back up, making the orb ~830px.
# - Website: the favicon is the SVG itself.
set -eu
lib="$(cd "$(dirname "$0")" && pwd)"
root="$lib/../.."

pnpm --filter @pudding/desktop tauri icon "$lib/icon.json"

out="$root/apps/mobile/ios/PuddingMobile/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sips -s format jpeg -s formatOptions 100 "$root/apps/desktop/src-tauri/icons/ios/AppIcon-512@2x.png" --out "$tmp/flat.jpg" >/dev/null
sips -c 988 988 "$tmp/flat.jpg" >/dev/null
sips -z 1024 1024 -s format png "$tmp/flat.jpg" --out "$out" >/dev/null
if sips -g hasAlpha "$out" | grep -q 'hasAlpha: yes'; then
  echo "icons.sh: $out still has an alpha channel" >&2
  exit 1
fi

cp "$lib/logo.svg" "$root/apps/website/public/favicon.svg"
