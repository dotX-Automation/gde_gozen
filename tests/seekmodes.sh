#!/usr/bin/env bash
# Runs the seekland.gd sweep on each file in three modes: software, GPU-less with hardware on (every device hidden) and the default hardware. frame_count and the sweep must be exact and identical across modes, with no stderr output. Usage: seekmodes.sh files...
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
rc=0
for f in "$@"; do
  for mode in sw gpuless hw; do
    case $mode in
      sw) E="GOZEN_HW=0";;
      gpuless) E="GOZEN_HW=1 CUDA_VISIBLE_DEVICES= LIBVA_DRIVERS_PATH=/nonexistent VK_LOADER_DRIVERS_SELECT=*none*";;
      hw) E="GOZEN_HW=1";;
    esac
    err=$WORK/seekmodes.err
    out=$(env $E GOZEN_FILE=$(media "$f") TIMEOUT=900 "$HERE/run.sh" seekland.gd 2>"$err")
    code=$?
    echo "$f $mode exit=$code $(echo "$out" | grep -E '^SEEKLAND ' | sed -E 's/avg_seek_ms=[0-9.]+ //') stderr=$(wc -l < "$err")"
    [ $code -eq 0 ] || rc=1
  done
done
exit $rc
