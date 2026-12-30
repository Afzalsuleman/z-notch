#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/env.sh
swift test --scratch-path .build/test "$@"
