#!/usr/bin/env bash
# Builds the download from the local branch "public" and nothing else: dist/Z-Notch.zip. Nothing is sent.
set -euo pipefail
cd "$(dirname "$0")/.."; out="$PWD/dist"; mkdir -p "$out"
copy="$(mktemp -d)"; git archive public | tar -x -C "$copy"
(cd "$copy" && scripts/build.sh)
if [ -e "$copy/dist/Z Notch.app/Contents/Resources/Assets" ]; then echo "Media in the download, stopped."; exit 1; fi
ditto -c -k --keepParent "$copy/dist/Z Notch.app" "$out/Z-Notch.zip"
echo "Built $out/Z-Notch.zip ($(du -h "$out/Z-Notch.zip" | cut -f1 | tr -d ' '))"
