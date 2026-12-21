#!/usr/bin/env bash
# Copies the addon into the test project and imports it twice (the first import of a fresh project may segfault at exit). Usage: refresh.sh [--import-only]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
if [ "${1:-}" != --import-only ]; then
  rm -rf "$PROJ/addons" "$PROJ/.godot"
  mkdir -p "$PROJ/addons"
  cp -r "${ADDON:-$ROOT/addons/gde_gozen}" "$PROJ/addons/"
fi
( "$GODOT" --headless --import --path "$PROJ" >/dev/null 2>&1 ) || true
"$GODOT" --headless --import --path "$PROJ" >/dev/null 2>&1
echo "import ok"
