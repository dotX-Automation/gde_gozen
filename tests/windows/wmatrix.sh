#!/usr/bin/env bash
# Decodes each media file on the Windows PC per mode (sw, cuda, d3d11) and prints decoder/device, result and errors. Usage: wmatrix.sh files... ; env GOZEN_FRAMES (default 150).
FR=${GOZEN_FRAMES:-150}
for f in "$@"; do
  for mode in sw cuda d3d11; do
    case $mode in
      sw) E="GOZEN_HW=0";;
      cuda) E="GOZEN_HW=1";;
      d3d11) E="CUDA_VISIBLE_DEVICES=-1";;
    esac
    out=$("$(dirname "${BASH_SOURCE[0]}")/wrun.sh" hw.gd GOZEN_FILE=$f GOZEN_FRAMES=$FR GOZEN_DEBUG=1 $E)
    dec=$(echo "$out" | grep "GoZenVideo: Decoder" | tail -1 | sed -E 's/.*Decoder ([^,]+), device ([^:]+):.*/\1\/\2/')
    res=$(echo "$out" | grep "^RESULT" | sed -E 's/RESULT [^ ]+ //; s/ sws=[a-z]+//; s/open_ms=([0-9.]+)/open=\1/')
    err=$(echo "$out" | grep -E "^ERROR|SCRIPT ERROR|Problem|Failed to" | head -2 | tr '\n' ' ')
    printf "%-22s %-6s %-22s %s %s\n" "$f" "$mode" "$dec" "$res" "$err"
  done
done
