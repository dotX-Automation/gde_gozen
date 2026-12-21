#!/usr/bin/env bash
# Runs flip.gd (every frame's device and checksum against a software decode) on specs. Usage: flip.sh [file expect frames]... with expect the collapsed device sequence (for example cuda,,cuda); extra environment (RESELECT_AT, HW_OFF_AT, FAULT_AT, LD_LIBRARY_PATH...) passes through. Prints a PASS or FAIL line per spec.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
rc=0
while [ $# -ge 3 ]; do
  out=$(GOZEN_DEBUG=${GOZEN_DEBUG:-0} "$HERE/run.sh" flip.gd GOZEN_FILE="$1" EXPECT="$2" EXPECT_FRAMES="$3")
  code=$?
  echo "== $1 expect='$2' frames=$3"
  echo "$out" | grep -E "^FLIP|^ERROR|SCRIPT ERROR" | head -10
  [ $code -eq 0 ] || rc=1
  shift 3
done
exit $rc
