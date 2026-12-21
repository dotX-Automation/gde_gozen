#!/usr/bin/env bash
# Runs the asserting tests on one host and prints PASS or FAIL per case. Env: GPU_ASLEEP=1 also makes hw_types hybrid check that the NVIDIA GPU stays suspended, and adds devices_wait, which runs before devices after waiting up to 60 s for the NVIDIA GPU to suspend (meaningful only when the first cuInit is slow, a hybrid laptop whose NVIDIA GPU is suspended), HW_DEVICE (device the host decodes H.264 with: cuda, the default, vaapi, vulkan, or empty for software only), GODOT, WORK. The RTSP cases (rtsp*.sh and live_fault.sh, one mediamtx container for the run, PORT default 8555, API_PORT default 9997) print SKIP without Docker, the mediamtx image or GStreamer's rtspclientsink. Needs make_media.sh (all groups) and refresh.sh first; the fault cases need make_fault.sh and an NVIDIA host (HW_DEVICE=cuda), the open-toggle case python3.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
export HW_DEVICE=${HW_DEVICE-cuda}
fails=0
rtsp_off=$(rtsp_skip_reason)
t() {
  local name=$1; shift
  if out=$("$@" 2>&1); then echo "PASS $name"; else echo "FAIL $name"; echo "$out" | tail -15 | sed 's/^/    /'; fails=$((fails + 1)); fi
}
r() { "$HERE/run.sh" "$@"; }

t check r check.gd
t "hw_types list" bash -c 'out=$("$0" hw_types.gd HWT_DEFAULT=cuda,vaapi,vulkan 2>&1) && echo "$out" && grep -q "unknown hardware device type \"bogus\"" <<<"$out" && grep -q "unsupported hardware device type \"qsv\"" <<<"$out" && ! grep -q d3d11va <<<"$out"' "$HERE/run.sh"
nv_status_file() {
  local f
  for f in /sys/bus/pci/devices/*/power/runtime_status; do
    [ "$(cat "${f%/power/runtime_status}/vendor" 2>/dev/null)" = 0x10de ] || continue
    echo "$f"; return 0
  done
  return 1
}
nv_suspended() {
  local f
  f=$(nv_status_file) && [ "$(cat "$f")" = suspended ]
}
t "hw_types decode" r hw_types.gd HWT_DECODE=1 GOZEN_FILE=perf_h264.mp4 FLIP_FILE="$MEDIA/flip10.ts"
if [ "$HW_DEVICE" = cuda ] && [ -d "$VADRV/dri" ]; then
  nv=""
  if [ -n "${GPU_ASLEEP:-}" ]; then
    for i in $(seq 30); do nv_suspended && break; sleep 2; done
    if nv_suspended; then nv=$(nv_status_file); else echo "SKIP hw_types hybrid asleep check: NVIDIA GPU did not suspend"; fi
  fi
  t "hw_types hybrid" r hw_types.gd HWT_HYBRID=1 GOZEN_FILE=perf_h264.mp4 LIBVA_DRIVERS_PATH="$VADRV/dri" LD_LIBRARY_PATH="$VADRV" HWT_NV_STATUS="$nv"
elif [ "$HW_DEVICE" = cuda ]; then
  echo "SKIP hw_types hybrid: $VADRV/dri missing"
fi
if [ "$HW_DEVICE" = cuda ]; then
  if [ -n "${GPU_ASLEEP:-}" ]; then
    for i in $(seq 30); do nv_suspended && break; sleep 2; done
    if nv_suspended; then
      t devices_wait r devices_wait.gd GOZEN_FILE=perf_h264.mp4
    else
      echo "SKIP devices_wait: NVIDIA GPU did not suspend"
    fi
  fi
  t devices r devices.gd DEV_EXPECT=cuda=open DEV_NAME_HAS=cuda=NVIDIA
fi
for f in perf_h264.mp4 part1.ts; do
  t "toggle $f" r toggle.gd GOZEN_FILE=$f
  t "toggle_end $f last" r toggle_end.gd GOZEN_FILE=$f
  t "toggle_end $f at 200" r toggle_end.gd GOZEN_FILE=$f AT=200
  t "seekland $f" r seekland.gd GOZEN_FILE=$f
done
t "toggle_end cut.ts last" r toggle_end.gd GOZEN_FILE=cut.ts
t "seekland cut.ts" r seekland.gd GOZEN_FILE=cut.ts EXPECT_FRAME_COUNT=480
t "seekland part1.ts vs mp4" r seekland.gd GOZEN_FILE=part1.ts REF_FILE=perf_h264.mp4 EXPECT_FRAME_COUNT=600
t "toggle h264_high10 (refused)" r toggle.gd GOZEN_FILE=h264_high10.mp4 HW_DEVICE=
for f in cut.ts part1.ts perf_h264.mp4; do t "lastseek $f" r lastseek.gd GOZEN_FILE=$f; done
t "lastseek vfr.mp4" r lastseek.gd GOZEN_FILE=vfr.mp4
t "vfr" r vfr.gd GOZEN_FILE=vfr.mp4
t "convert switch.ts hw" r convert.gd GOZEN_FILE=switch.ts CONVERT_MIN_FRAMES=650
t "convert switch.ts sw" r convert.gd GOZEN_FILE=switch.ts CONVERT_MIN_FRAMES=650 GOZEN_HW=0
if [ "$HW_DEVICE" = cuda ]; then
  t "flip flip.ts" "$HERE/flip.sh" flip.ts "cuda,,cuda" 270
  t "flip flip10.ts" "$HERE/flip.sh" flip10.ts ",cuda" 180
  t rawes "$HERE/rawes.sh"
  t "skipidx nalcut.mp4" r skipidx.gd GOZEN_FILE=nalcut.mp4 REF_FILE=perf_h264.mp4 GOZEN_HW=1 EXPECT_DECODED=599 EXPECT_DEVICES=cuda@0
  if [ -f "$FAULT/libnvcuvid.so.1" ]; then
    t "flip fault perf_h264.mp4" env LD_LIBRARY_PATH="$FAULT" FAULT_AT=100 FAULT_COUNT=5 "$HERE/flip.sh" perf_h264.mp4 "cuda," 600
    t "seekfault perf_h264.mp4" "$HERE/seekfault.sh" perf_h264.mp4 12 ""
    t "opencancel part1.ts" "$HERE/opencancel.sh" perf_h264.mp4 5
  fi
fi
t "mp_toggle" r mp_toggle.gd GOZEN_FILE=perf_h264.mp4
t "mp_closed" r mp_closed.gd GOZEN_FILE=perf_h264.mp4 TRUNC_FILE="$WORK/trunc.mp4"
t "mp_metadata" r mp_metadata.gd GOZEN_FILE=av.mp4
t "live tcp" "$HERE/live.sh" h264
python3 "$HERE/ts_server.py" "$MEDIA/part1.ts" >/dev/null 2>&1 & TS=$!
for i in $(seq 100); do ss -ltn | grep -q ":9998 " && break; sleep 0.1; done
t "mp_open_toggle" r mp_open_toggle.gd
kill $TS 2>/dev/null
if [ -n "$rtsp_off" ]; then
  for n in rtsp rtsp_toggle rtsp_sticky rtsp_flip rtsp_cams rtsp_playback live_fault; do echo "SKIP $n: $rtsp_off"; done
elif ! rtsp_up; then
  echo "FAIL rtsp server"; fails=$((fails + 1))
else
  trap rtsp_down EXIT
  t rtsp "$HERE/rtsp.sh"
  t rtsp_toggle "$HERE/rtsp_toggle.sh"
  t rtsp_sticky "$HERE/rtsp_sticky.sh"
  case $HW_DEVICE in
    cuda) t rtsp_flip "$HERE/rtsp_flip.sh";;
    "") t rtsp_flip env EXPECT= "$HERE/rtsp_flip.sh";;
    *) echo "SKIP rtsp_flip: its device sequence is only asserted for cuda and software";;
  esac
  t rtsp_cams "$HERE/rtsp_cams.sh"
  t rtsp_playback "$HERE/rtsp_playback.sh"
  t live_fault "$HERE/live_fault.sh"
fi
echo "failures: $fails"
exit $((fails > 0))
