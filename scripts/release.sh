#!/usr/bin/env bash
# Builds the download from the local branch "public" and nothing else: dist/Z-Notch.dmg. Nothing is sent.
# dmg-window.dsstore is the Finder layout of the opened image: the app on the left, Applications on the right.
set -euo pipefail
cd "$(dirname "$0")/.."; out="$PWD/dist"; mkdir -p "$out"
copy="$(mktemp -d)"; git archive public | tar -x -C "$copy"
(cd "$copy" && scripts/build.sh)
if [ -e "$copy/dist/Z Notch.app/Contents/Resources/Assets" ]; then echo "Media in the download, stopped."; exit 1; fi
image="$copy/image"; mkdir "$image"
ditto "$copy/dist/Z Notch.app" "$image/Z Notch.app"; ln -s /Applications "$image/Applications"; cp "$copy/scripts/dmg-window.dsstore" "$image/.DS_Store"
hdiutil create -quiet -ov -volname "Z Notch" -srcfolder "$image" -fs HFS+ -format UDZO "$out/Z-Notch.dmg"
echo "Built $out/Z-Notch.dmg ($(du -h "$out/Z-Notch.dmg" | cut -f1 | tr -d ' '))"
