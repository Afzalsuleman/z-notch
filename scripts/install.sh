#!/usr/bin/env bash
# Builds Z Notch for this Mac, puts it into Applications and opens it. Run it again after "git pull" to update.
# ZNOTCH_DIR=<folder> installs somewhere else, ZNOTCH_OPEN=0 does not open it.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || { echo "Z Notch needs macOS 14 or later."; exit 1; }
xcrun --find swift >/dev/null 2>&1 || { echo "Apple's Command Line Tools are missing. Run: xcode-select --install"; exit 1; }
dest=${ZNOTCH_DIR:-/Applications}; [ -n "${ZNOTCH_DIR:-}" ] || [ -w "$dest" ] || dest="$HOME/Applications"
mkdir -p "$dest"; dest=$(cd "$dest" && pwd -P); app="$dest/Z Notch.app"
if [ -e "$app" ] && [ "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.perch.app ]; then echo "$app is a different app, stopped."; exit 1; fi

echo "Building Z Notch, this takes a few minutes the first time..."
ARCHS=$(uname -m) scripts/build.sh

# The new copy is complete before the old one goes, and nothing of the old one stays (a blocked download keeps its mark otherwise).
new="$dest/.Z Notch.new.app"; rm -rf "$new"; ditto "dist/Z Notch.app" "$new"
run="$app/Contents/MacOS/ZNotch"
if pkill -f "^$run" 2>/dev/null; then sleep 1; pkill -9 -f "^$run" 2>/dev/null || true; fi
rm -rf "$app"; mv "$new" "$app"
echo "Installed $app"
[ "${ZNOTCH_OPEN:-1}" = 0 ] || { open "$app"; echo "Z Notch is open: look at the top centre of your screen."; }
