#!/usr/bin/env bash
# Generates every test clip into $WORK/media with GStreamer (x264, x265, vp9, svtav1) and Python 3. Usage: make_media.sh [group...] with groups base av perf ts high10 flip vfr opengop raw nalcut (default all, existing files are kept).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
T=$WORK/tmp
mkdir -p "$T"
cd "$MEDIA"
G="gst-launch-1.0 -q"
have() { [ -f "$1" ] || { echo "make $1"; return 1; }; echo "have $1"; }

# base: 10 s 1080p ball clips, 4:4:4 10-bit H.264, 4:4:4 12-bit HEVC and VP9, 10-bit HEVC and AV1.
base() {
  local S="videotestsrc pattern=ball num-buffers=300 ! video/x-raw,width=1920,height=1080,framerate=30/1"
  have h264.mp4 || $G $S,format=Y444_10LE ! x264enc speed-preset=veryfast key-int-max=60 ! video/x-h264,profile=high-4:4:4 ! h264parse ! mp4mux ! filesink location=h264.mp4
  have hevc.mp4 || $G $S,format=Y444_12LE ! x265enc speed-preset=veryfast key-int-max=60 ! h265parse ! mp4mux ! filesink location=hevc.mp4
  have hevc10.mp4 || $G $S,format=I420_10LE ! x265enc speed-preset=veryfast key-int-max=60 ! h265parse ! mp4mux ! filesink location=hevc10.mp4
  have vp9.webm || $G $S,format=Y444_12LE ! vp9enc deadline=1 cpu-used=8 keyframe-max-dist=60 ! matroskamux ! filesink location=vp9.webm
  have av1.mkv || $G $S,format=I420_10LE ! svtav1enc preset=10 ! av1parse ! matroskamux ! filesink location=av1.mkv
}

# av: av.mp4, 5 s of 320x240 30 fps H.264 (keyframe every 30) with an AAC tone (48000 Hz, 2 channels).
av() {
  have av.mp4 || $G mp4mux name=m ! filesink location=av.mp4 \
    videotestsrc pattern=ball num-buffers=150 ! video/x-raw,format=I420,width=320,height=240,framerate=30/1 ! x264enc key-int-max=30 ! h264parse ! m. \
    audiotestsrc num-buffers=240 samplesperbuffer=1000 ! audio/x-raw,rate=48000,channels=2 ! audioconvert ! avenc_aac ! aacparse ! m.
}

# perf: 20 s 1080p 4:2:0 8-bit H.264 (perf_h264.mp4, 600 frames, GOP 60) and HEVC with a burned-in clock.
perf() {
  local S="videotestsrc pattern=smpte num-buffers=600 horizontal-speed=7 ! video/x-raw,width=1920,height=1080,framerate=30/1 ! videoconvert ! timeoverlay font-desc=Sans,120 ! videoconvert ! video/x-raw,format=I420"
  have perf_h264.mp4 || $G $S ! x264enc speed-preset=medium bitrate=8000 key-int-max=60 ! h264parse ! mp4mux ! filesink location=perf_h264.mp4
  have perf_hevc.mp4 || $G $S ! x265enc speed-preset=fast bitrate=6000 key-int-max=60 ! h265parse ! mp4mux ! filesink location=perf_hevc.mp4
}

# high10: 720p High 10 H.264, 300 frames (h264_high10.mp4) and 600 frames with a keyframe every 30 (h264_high10_gop30.mp4), which NVDEC refuses.
high10() {
  local S="videotestsrc pattern=smpte horizontal-speed=7 num-buffers=%d ! video/x-raw,width=1280,height=720,framerate=30/1,format=I420_10LE"
  have h264_high10.mp4 || $G $(printf "$S" 300) ! x264enc speed-preset=veryfast key-int-max=60 ! video/x-h264,profile=high-10 ! h264parse ! mp4mux ! filesink location=h264_high10.mp4
  have h264_high10_gop30.mp4 || $G $(printf "$S" 600) ! x264enc speed-preset=veryfast key-int-max=30 ! video/x-h264,profile=high-10 ! h264parse ! mp4mux ! filesink location=h264_high10_gop30.mp4
}

# ts: part1.ts (perf_h264.mp4 remuxed), part2.ts (120 frames 1080p High 10), switch.ts (both concatenated, 8-bit then High 10, overlapping timestamps) and cut.ts (part1.ts without its first 15010 packets, so it starts mid-GOP).
ts() {
  perf
  have part1.ts || $G filesrc location=perf_h264.mp4 ! qtdemux ! h264parse config-interval=-1 ! mpegtsmux ! filesink location=part1.ts
  have part2.ts || $G videotestsrc pattern=smpte num-buffers=120 horizontal-speed=7 ! video/x-raw,width=1920,height=1080,framerate=30/1,format=I420_10LE ! x264enc speed-preset=veryfast key-int-max=60 ! video/x-h264,profile=high-10 ! h264parse config-interval=-1 ! mpegtsmux ! filesink location=part2.ts
  have switch.ts || cat part1.ts part2.ts > switch.ts
  have cut.ts || dd if=part1.ts of=cut.ts bs=188 skip=15010 status=none
}

# flip: flip.ts (High, High 10, High) and flip10.ts (High 10, High), 90 frames each part at 1080p 30 fps with a keyframe every 30, byte streams concatenated and muxed once so the timestamps run on.
flip() {
  part() {
    local fmt=I420 prof=high
    [ "$4" = 10 ] && fmt=I420_10LE prof=high-10
    $G videotestsrc num-buffers=90 pattern=$2 horizontal-speed=$3 \
      ! video/x-raw,width=1920,height=1080,framerate=30/1,format=I420 ! timeoverlay font-desc="Sans 48" ! videoconvert \
      ! video/x-raw,format=$fmt ! x264enc key-int-max=30 bframes=0 option-string=scenecut=0 speed-preset=veryfast \
      ! video/x-h264,profile=$prof,stream-format=byte-stream,alignment=au ! filesink location="$T/$1"
  }
  mux() {
    local out=$1; shift
    cat "$@" > "$T/cat.h264"
    $G filesrc location="$T/cat.h264" ! video/x-h264,stream-format=byte-stream,framerate=30/1 ! h264parse config-interval=-1 ! mpegtsmux ! filesink location="$out"
  }
  if [ ! -f flip.ts ] || [ ! -f flip10.ts ]; then
    echo "make flip.ts flip10.ts"
    part a8.h264 smpte 4 8; part b10.h264 colors 6 10; part c8.h264 smpte75 -5 8; part d10.h264 colors -6 10
    mux flip.ts "$T/a8.h264" "$T/b10.h264" "$T/c8.h264"
    mux flip10.ts "$T/d10.h264" "$T/a8.h264"
  fi
}

# vfr: 640 test frames at 30 fps with half of them dropped at random before x264, so the MP4 has variable frame rate (the drops differ per run).
vfr() {
  have vfr.mp4 || $G videotestsrc num-buffers=640 pattern=ball ! video/x-raw,width=640,height=360,framerate=30/1,format=I420 ! timeoverlay ! identity drop-probability=0.5 ! x264enc key-int-max=30 ! h264parse ! mp4mux ! filesink location=vfr.mp4
}

# opengop: opengop.ts (640x360 4:2:0 8-bit) and opengop444.ts (4:4:4 10-bit, which NVDEC refuses), 300 frames at 30 fps, x264 open GOP with B-frames (keyint 30).
opengop() {
  local v
  for v in "opengop I420 high" "opengop444 Y444_10LE high-4:4:4"; do
    set -- $v
    have $1.ts || $G videotestsrc num-buffers=300 pattern=ball ! video/x-raw,format=$2,width=640,height=360,framerate=30/1 ! timeoverlay ! x264enc key-int-max=30 bframes=3 b-adapt=false option-string=open-gop=1 ! video/x-h264,profile=$3 ! h264parse config-interval=-1 ! mpegtsmux ! filesink location=$1.ts
  done
}

# raw: raw Annex B elementary streams (perf_h264.h264, h264_high10_gop30.h264, perf_hevc.hevc), seekable sources with no container.
raw() {
  perf; high10
  have perf_h264.h264 || $G filesrc location=perf_h264.mp4 ! qtdemux ! h264parse ! video/x-h264,stream-format=byte-stream ! filesink location=perf_h264.h264
  have h264_high10_gop30.h264 || $G filesrc location=h264_high10_gop30.mp4 ! qtdemux ! h264parse ! video/x-h264,stream-format=byte-stream ! filesink location=h264_high10_gop30.h264
  have perf_hevc.hevc || $G filesrc location=perf_hevc.mp4 ! qtdemux ! h265parse ! video/x-h265,stream-format=byte-stream ! filesink location=perf_hevc.hevc
}

# nalcut: nalcut.mp4, perf_h264.mp4 with one non-reference sample (from decode-order sample 200 on) given an invalid NAL length, which the decoder skips.
nalcut() {
  perf
  have nalcut.mp4 || python3 -I "$HERE/nalcut.py" perf_h264.mp4 nalcut.mp4 200
}

groups=("$@")
[ ${#groups[@]} -eq 0 ] && groups=(base av perf high10 ts flip vfr opengop raw nalcut)
for g in "${groups[@]}"; do "$g"; done
ls -l "$MEDIA"
