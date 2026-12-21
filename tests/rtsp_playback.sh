#!/usr/bin/env bash
# MediaPlayback over a live RTSP path: the hardware property toggled while playing, then the publisher stopped and started again on the same path (rtsp_pub.sh restart): reconnect with the hardware decoder selected again. Usage: rtsp_playback.sh ; env HW_DEVICE (default cuda, empty for software only), PORT.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin rtsp_playback
rtsp_pub pb; sleep 2
out=$("$HERE/run.sh" rtsp_playback.gd GOZEN_FILE=$RTSP_BASE/pb HW_DEVICE="${HW_DEVICE-cuda}" RESTART_CMD="PORT=$PORT '$HERE/rtsp_pub.sh' restart pb 1")
code=$?
echo "$out" | grep -E "^RTSP_PLAYBACK"
errs=$(echo "$out" | grep -vE "^RTSP_PLAYBACK|^\[rtsp|^GoZen" | grep -cE "ERROR|Couldn't|Failed")
echo "RTSP_PLAYBACK_SH error_lines=$errs"
[ $code -eq 0 ]
