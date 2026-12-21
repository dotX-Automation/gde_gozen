#!/usr/bin/env bash
# Decodes each file per mode with hw.gd and prints decoder, device, format, frames, fps and a checksum (ysum30 must be equal across modes). Usage: matrix.sh files... ; env MODES (default "sw nvdec vaapi vulkan"; "auto" is the default device selection), GOZEN_FRAMES (default 120).
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
FR=${GOZEN_FRAMES:-120}
for f in "$@"; do
  for mode in ${MODES:-sw nvdec vaapi vulkan}; do
    case $mode in
      sw) E="GOZEN_HW=0";;
      auto|nvdec) E="GOZEN_HW=1";;
      vaapi)
        E="CUDA_VISIBLE_DEVICES= VK_LOADER_DRIVERS_SELECT=*none*"
        [ -d "$VADRV/dri" ] && E="$E LIBVA_DRIVERS_PATH=$VADRV/dri LD_LIBRARY_PATH=$VADRV";;
      vulkan) E="CUDA_VISIBLE_DEVICES= LIBVA_DRIVERS_PATH=/nonexistent";;
    esac
    out=$(env GOZEN_FILE=$(media "$f") GOZEN_FRAMES=$FR GOZEN_DEBUG=1 $E ${EXTRA_ENV:-} "$GODOT" --headless --path "$PROJ" --script res://hw.gd 2>&1)
    dec=$(echo "$out" | grep "GoZenVideo: Decoder" | tail -1 | sed -E 's/.*Decoder ([^,]+), device ([^:]+):.*/\1\/\2/')
    res=$(echo "$out" | grep "^RESULT" | sed -E 's/RESULT [^ ]+ //; s/ sws=[a-z]+//; s/open_ms=([0-9.]+)/open=\1/')
    err=$(echo "$out" | grep -E "^ERROR|SCRIPT ERROR|Problem|Failed to" | head -2 | tr '\n' ' ')
    printf "%-22s %-7s %-22s %s %s\n" "$(basename "$f")" "$mode" "$dec" "$res" "$err"
  done
done
