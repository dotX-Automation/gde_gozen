#!/usr/bin/env bash
# MediaPlayback against live RTSP faults (live_fault.gd): a publisher killed, the server frozen with docker pause, close() during a reconnect and during a freeze, and a video and audio source restarted at another resolution. Usage: live_fault.sh ; env PORT, API_PORT as for rtsp_lib.sh.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin live_fault
"$HERE/run.sh" live_fault.gd PUB_CMD="PORT=$PORT '$HERE/rtsp_pub.sh'"
code=$?
docker unpause "${RTSP_NAME:-}" >/dev/null 2>&1
exit $code
