#!/usr/bin/env bash
# Streams perf_<codec>.mp4 as MPEG-TS over local TCP and decodes 150 frames with hardware on and off. Usage: live.sh [h264|hevc] ; env PORT (default 9999). PASS when both decodes reach 150 frames; with debug the log shows live=true.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
codec=${1:-h264}; port=${PORT:-9999}
parse=h264parse; [ "$codec" = hevc ] && parse=h265parse
rc=0
for hw in 1 0; do
  gst-launch-1.0 -q filesrc location="$MEDIA/perf_$codec.mp4" ! qtdemux ! $parse config-interval=-1 ! mpegtsmux ! tcpserversink host=127.0.0.1 port=$port sync=true >/dev/null 2>&1 &
  GP=$!; sleep 1
  out=$(GOZEN_HW=$hw GOZEN_DEBUG=1 "$HERE/run.sh" hw.gd GOZEN_FILE=tcp://127.0.0.1:$port GOZEN_FRAMES=150)
  kill $GP 2>/dev/null; wait $GP 2>/dev/null
  line=$(echo "$out" | grep -E "^RESULT")
  echo "live $codec hw=$hw: $line $(echo "$out" | grep -o 'live=[a-z]*' | head -1)"
  echo "$line" | grep -q "frames=150" || rc=1
done
exit $rc
