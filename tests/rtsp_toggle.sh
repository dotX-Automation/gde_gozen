#!/usr/bin/env bash
# Runs rtsp_toggle.gd against a live RTSP source (see rtsp_lib.sh): hardware on, off, on and a reselection on one connection, without a reconnect and with no error line on stderr. Usage: rtsp_toggle.sh ; env HW_DEVICE (device the host decodes H.264 with, default cuda, empty for software only), PORT.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin rtsp_toggle
rtsp_pub tg; sleep 2
out=$("$HERE/run.sh" rtsp_toggle.gd GOZEN_FILE=$RTSP_BASE/tg HW_DEVICE="${HW_DEVICE-cuda}")
code=$?
echo "$out" | grep -E "^RTSP_TOGGLE"
errs=$(echo "$out" | grep -cE "ERROR|WARNING|Couldn't|Failed")
echo "RTSP_TOGGLE_SH error_lines=$errs"
[ $code -eq 0 ] && [ "$errs" -eq 0 ]
