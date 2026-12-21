#!/usr/bin/env bash
# Runs seekfault.gd under the fault shim (persistent fault from cuvidDecodePicture call <fault_at>). Usage: seekfault.sh <file> <fault_at> [expect_device]. Extra environment (SEEK_TO, EXPECT_AT, AFTER) passes through.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
"$HERE/run.sh" seekfault.gd LD_LIBRARY_PATH=$FAULT FAULT_AT="$2" GOZEN_FILE="$1" EXPECT_DEVICE="${3:-}" | grep -E "^SEEKFAULT|GoZenVideo|Couldn|SCRIPT ERROR" | head -12
exit "${PIPESTATUS[0]}"
