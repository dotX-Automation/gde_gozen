#!/usr/bin/env bash
# Runs rtsp_sticky.gd (the injected cuvidDecodePicture failure logs one FFmpeg line, not counted) against a live RTSP source: reselect_decoder() on a live connection (always), and the sticky software fallback after an injected NVDEC failure (needs make_fault.sh and HW_DEVICE=cuda, else that case prints SKIP). Usage: rtsp_sticky.sh ; env HW_DEVICE (default cuda), PORT.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin rtsp_sticky
rtsp_pub st; sleep 2
rc=0
run() {
  out=$("$HERE/run.sh" rtsp_sticky.gd GOZEN_FILE=$RTSP_BASE/st HW_DEVICE="${HW_DEVICE-cuda}" "$@")
  code=$?
  echo "$out" | grep -E "^RTSP_STICKY"
  errs=$(echo "$out" | grep -v "cuvidDecodePicture" | grep -cE "ERROR|WARNING|Couldn't|Failed")
  echo "  error_lines=$errs"; [ "$errs" -eq 0 ] || echo "$out" | grep -v cuvidDecodePicture | grep -E "ERROR|WARNING|Failed"
  [ $code -eq 0 ] && [ "$errs" -eq 0 ] || rc=1
}
run FAULT=0
if [ "${HW_DEVICE-cuda}" = cuda ] && [ -f "$FAULT/libnvcuvid.so.1" ]; then
  run FAULT=1 LD_LIBRARY_PATH=$FAULT FAULT_AT=100 FAULT_COUNT=${FAULT_COUNT:-5}
else
  echo "SKIP rtsp_sticky fault: needs HW_DEVICE=cuda and the shim of make_fault.sh"
fi
exit $rc
