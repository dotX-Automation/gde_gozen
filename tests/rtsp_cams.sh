#!/usr/bin/env bash
# Four live RTSP sources (paths cam1..cam4), one GoZenVideo reader thread each with hardware on, all decoding 150 frames and sharing the process-wide device. Usage: rtsp_cams.sh ; env HW_DEVICE (default cuda, empty for software only), CAMS (default 4), PORT.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin rtsp_cams
urls=""
for i in $(seq "${CAMS:-4}"); do rtsp_pub cam$i; urls="$urls,$RTSP_BASE/cam$i"; done
sleep 2
out=$("$HERE/run.sh" rtsp_cams.gd GOZEN_FILE=${urls#,} HW_DEVICE="${HW_DEVICE-cuda}")
code=$?
echo "$out" | grep -E "^RTSP_CAMS"
errs=$(echo "$out" | grep -cE "ERROR|WARNING|Couldn't|Failed")
echo "RTSP_CAMS_SH error_lines=$errs"
[ $code -eq 0 ] && [ "$errs" -eq 0 ]
