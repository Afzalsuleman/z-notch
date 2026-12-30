#!/usr/bin/env bash
# Renders every screen of every theme with sample data: scripts/snapshots.sh <output folder>
set -euo pipefail
out="$(mkdir -p "${1:?output folder}" && cd "$1" && pwd)"
cd "$(dirname "$0")/.."; . scripts/env.sh
swift build --scratch-path .build/test --product ZNotch >/dev/null
run() { PERCH_DATA_DIR="$(mktemp -d)" .build/test/debug/ZNotch --snapshots "$@"; }
jobs=(); run "$out/dock" --dock --light & jobs+=($!) # the other themes have one look
for t in dock iron doom potter film; do run "$out/$t" "--$t" & jobs+=($!); done
for j in "${jobs[@]}"; do wait "$j"; done
