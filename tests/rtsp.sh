#!/usr/bin/env bash
# Opens a live RTSP stream (mediamtx in Docker, host network, plus a GStreamer publisher) with hardware on and off, ROUNDS times each. Usage: rtsp.sh ; env PORT (default 8555, must be free), ROUNDS (default 3). PASS when every open decodes 30 frames. Prints SKIP and exits 0 without Docker or rtspclientsink.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
rtsp_begin rtsp
rtsp_pub t; sleep 2
rc=0
for i in $(seq "${ROUNDS:-3}"); do for hw in 1 0; do
  line=$(GOZEN_HW=$hw "$HERE/run.sh" hw.gd GOZEN_FILE=$RTSP_BASE/t GOZEN_FRAMES=30 | grep -E "RESULT|ERROR" | tr '\n' ' ')
  echo "rtsp round=$i hw=$hw: $line"
  echo "$line" | grep -q "frames=30 " || rc=1
done; done
echo "RTSP_RESULT=$([ $rc = 0 ] && echo PASS || echo FAIL)"
exit $rc
