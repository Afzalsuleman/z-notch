#!/usr/bin/env bash
# Checks the real window and services. Z Notch's panel opens and closes at the top of the screen for a few seconds.
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/env.sh
swift build --scratch-path .build/test --product ZNotch >/dev/null
PERCH_DATA_DIR="$(mktemp -d)" .build/test/debug/ZNotch --selftest
