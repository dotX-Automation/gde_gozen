#!/usr/bin/env bash
# Stalls cuvidDecodePicture call <call> for 3 s (fault shim) and cancels open() during the stall. Usage: opencancel.sh <file> <call>. PASS when opencancel.gd passes, the stall came after the decoder selection (inside the final seek) and the cancelled seek printed no error.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
log=$WORK/opencancel.log
"$HERE/run.sh" opencancel.gd LD_LIBRARY_PATH=$FAULT FAULT_AT="$2" FAULT_COUNT=1 FAULT_SLEEP_MS=3000 FAULT_MARK=$FAULT/stall.mark GOZEN_FILE="$1" GOZEN_DEBUG=1 TIMEOUT=120 > "$log" 2>&1
code=$?
sel=$(grep -n "Selected pixel format" "$log" | head -1 | cut -d: -f1); stall=$(grep -n "FAULT injected" "$log" | head -1 | cut -d: -f1)
errs=$(grep -cE "Couldn't seek|^ERROR" "$log")
grep -E "^OPENCANCEL|GoZenVideo: (Seek|Open) cancelled|Couldn't seek" "$log"
ok=FAIL; [ $code -eq 0 ] && [ -n "$sel" ] && [ -n "$stall" ] && [ "$stall" -gt "$sel" ] && [ "$errs" -eq 0 ] && ok=PASS
echo "OPENCANCEL_SH error_lines=$errs RESULT=$ok"
[ $ok = PASS ]
