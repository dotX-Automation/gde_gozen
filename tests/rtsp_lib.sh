#!/usr/bin/env bash
# Sourced by the rtsp_*.sh tests, after common.sh: the mediamtx container (Docker, host network, TCP transport, reachable from the LAN on PORT, its HTTP API on 127.0.0.1:API_PORT) and the GStreamer publishers. Env: PORT (default 8555, must be free), API_PORT (default 9997, must be free), RTSP_BASE (set by suite.sh once it owns the container; the tests then start nothing), RTSP_HOST (host name in the printed URL, default the first local address).
PORT=${PORT:-8555}
API_PORT=${API_PORT:-9997}
PIDS=$WORK/tmp; mkdir -p "$PIDS"

# rtsp_skip_reason: prints why the RTSP tests cannot run here, nothing when they can.
rtsp_skip_reason() {
  command -v docker >/dev/null && docker image inspect bluenviron/mediamtx >/dev/null 2>&1 || { echo "Docker with the bluenviron/mediamtx image is missing"; return; }
  gst-inspect-1.0 rtspclientsink >/dev/null 2>&1 || echo "GStreamer rtspclientsink is missing"
}

# rtsp_up: starts the container unless RTSP_BASE is set, exports RTSP_BASE (the URL other machines can open), RTSP_NAME (the container) and RTSP_API (the API's path query URL, followed by /<path>), and sets RTSP_OWNER=1 when it started the container.
rtsp_up() {
  [ -n "${RTSP_BASE:-}" ] && return 0
  local p
  for p in $PORT $API_PORT; do
    if ss -ltn | grep -q ":$p "; then echo "port $p is in use"; return 1; fi
  done
  RTSP_NAME=gozen_rtsp_$$
  docker run --rm -d --name "$RTSP_NAME" --network=host -e MTX_RTSPADDRESS=:$PORT -e MTX_RTSPTRANSPORTS=tcp -e MTX_RTMP=no -e MTX_HLS=no -e MTX_WEBRTC=no -e MTX_SRT=no -e MTX_MOQ=no -e MTX_API=yes -e MTX_APIADDRESS=127.0.0.1:$API_PORT bluenviron/mediamtx >/dev/null || return 1
  RTSP_OWNER=1
  RTSP_BASE=rtsp://${RTSP_HOST:-$(hostname -I | awk '{print $1}')}:$PORT
  RTSP_API=http://127.0.0.1:$API_PORT/v3/paths/get
  export RTSP_BASE RTSP_NAME RTSP_API
  echo "RTSP server: $RTSP_BASE/<path> (host network, TCP transport)"
  sleep 1
}

# rtsp_down: stops the publishers started here and the container when this shell started it.
rtsp_down() {
  for f in "$PIDS"/pub_*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; rm -f "$f"; done
  [ -n "${RTSP_OWNER:-}" ] && docker stop "$RTSP_NAME" >/dev/null 2>&1
}

# rtsp_pub <path> [file]: starts a publisher on <path> and records its PID. With no file it is a live 320x240 30 fps x264 source with a keyframe every 30 frames (env PUB_SIZE=<w>x<h> sets the size, PUB_AUDIO=1 adds a 48000 Hz stereo AAC test tone), with a file it plays that MPEG-TS once, paced to its timestamps (the path exists from its first frame on).
rtsp_pub() {
  local p=$1 f=${2:-} url=rtsp://127.0.0.1:$PORT/$1
  rtsp_pub_stop "$p"
  if [ -z "$f" ]; then
    local size=${PUB_SIZE:-320x240} audio=
    [ -n "${PUB_AUDIO:-}" ] && audio="audiotestsrc is-live=true ! audio/x-raw,rate=48000,channels=2 ! audioconvert ! avenc_aac ! s."
    gst-launch-1.0 -q videotestsrc is-live=true pattern=ball ! video/x-raw,format=I420,width=${size%x*},height=${size#*x},framerate=30/1 ! x264enc tune=zerolatency speed-preset=ultrafast key-int-max=30 ! rtspclientsink name=s location=$url protocols=tcp $audio >/dev/null 2>&1 &
  else
    gst-launch-1.0 -q filesrc location="$f" ! tsdemux ! h264parse config-interval=-1 ! clocksync ! rtspclientsink location=$url protocols=tcp >/dev/null 2>&1 &
  fi
  echo $! > "$PIDS/pub_$p.pid"
}

# rtsp_pub_stop <path>: stops the publisher of <path>.
rtsp_pub_stop() {
  [ -f "$PIDS/pub_$1.pid" ] && kill "$(cat "$PIDS/pub_$1.pid")" 2>/dev/null && wait "$(cat "$PIDS/pub_$1.pid")" 2>/dev/null
  rm -f "$PIDS/pub_$1.pid"
}

# rtsp_begin <name>: skips (SKIP line, exit 0) when the prerequisites are missing, else starts the server and arms the cleanup.
rtsp_begin() {
  local why; why=$(rtsp_skip_reason)
  [ -n "$why" ] && { echo "SKIP $1: $why"; exit 0; }
  rtsp_up || exit 1
  trap rtsp_down EXIT
}
