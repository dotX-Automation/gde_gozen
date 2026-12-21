#!/usr/bin/env bash
# Publishes flip.ts (8-bit, High 10, 8-bit, 270 frames) once over RTSP in real time and reads it on one connection from the start: the reader converts in place at each format change and keeps decoding. Usage: rtsp_flip.sh ; env EXPECT (collapsed device sequence, default "cuda,,cuda", use "" with no GPU), PORT. Needs make_media.sh flip.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin rtsp_flip
ready=$WORK/tmp/flip.ready; rm -f "$ready"
"$HERE/run.sh" rtsp_flip.gd GOZEN_FILE=$RTSP_BASE/fl EXPECT="${EXPECT-cuda,,cuda}" EXPECT_FRAMES=270 READY_FILE="$ready" GOZEN_DEBUG=${GOZEN_DEBUG:-0} > "$WORK/tmp/flip.out" 2>&1 &
reader=$!
for i in $(seq 100); do [ -f "$ready" ] && break; sleep 0.1; done
rtsp_pub fl "$MEDIA/flip.ts"
wait $reader; code=$?
out=$(cat "$WORK/tmp/flip.out")
echo "$out" | grep -E "^RTSP_FLIP"
[ -n "${GOZEN_DEBUG:-}" ] && [ "$GOZEN_DEBUG" = 1 ] && echo "$out" | tail -30
errs=$(echo "$out" | grep -cE "^ERROR|WARNING|Couldn't")
echo "RTSP_FLIP_SH error_lines=$errs"
[ $code -eq 0 ] && [ "$errs" -eq 0 ]
