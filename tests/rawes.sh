#!/usr/bin/env bash
# Runs rawes.gd (seekable raw elementary streams: reselections, toggles, a mid-stream hardware fault, GPU-less) with the debug log on. Needs the media of make_media.sh raw and, for the fault cases, make_fault.sh. Prints PASS or FAIL per case and exits non-zero on any FAIL.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
rc=0
H=perf_h264.h264
run() {
  local name=$1; shift
  local out; out=$(GOZEN_DEBUG=1 "$HERE/run.sh" rawes.gd "$@")
  local code=$?
  echo "== $name exit=$code $(echo "$out" | grep -E '^RAWES ' | sed -E 's/ read_mb=.*//; s/ ms=[0-9]+//')"
  [ $code -eq 0 ] || rc=1
}
HW=${HW_DEVICE:-cuda}
run none GOZEN_FILE=$H ACTIONS= EXPECT=$HW
run reselect GOZEN_FILE=$H ACTIONS=60:reselect EXPECT=$HW
run toggle GOZEN_FILE=$H ACTIONS=60:off,120:on,200:reselect EXPECT=$HW,,$HW
run hi10 GOZEN_FILE=h264_high10_gop30.h264 ACTIONS=40:off,80:on,120:reselect EXPECT= MAX_GAP=31
run hevc GOZEN_FILE=perf_hevc.hevc ACTIONS=60:off,120:on,200:reselect EXPECT=$HW,,$HW
run nohw GOZEN_FILE=$H CUDA_VISIBLE_DEVICES= LIBVA_DRIVERS_PATH=/nonexistent 'VK_LOADER_DRIVERS_SELECT=*none*' ACTIONS=60:off,120:on,200:reselect EXPECT=
if [ -f "$FAULT/libnvcuvid.so.1" ] && [ "$HW" = cuda ]; then
  run fault GOZEN_FILE=$H LD_LIBRARY_PATH=$FAULT FAULT_AT=100 ACTIONS= EXPECT=cuda,
  run fault_reselect GOZEN_FILE=$H LD_LIBRARY_PATH=$FAULT FAULT_AT=100 FAULT_COUNT=40 ACTIONS=300:reselect EXPECT=cuda,,cuda
fi
exit $rc
