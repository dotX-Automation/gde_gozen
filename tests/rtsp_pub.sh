#!/usr/bin/env bash
# Publisher control for the test scripts that restart a source while they run. Usage: rtsp_pub.sh start <path> [file] | stop <path> | restart <path> [delay_s] (live source only), with PORT, PUB_SIZE and PUB_AUDIO as for rtsp_lib.sh.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$HERE/rtsp_lib.sh"
case $1 in
  start) rtsp_pub "$2" "${3:-}";;
  stop) rtsp_pub_stop "$2";;
  restart) rtsp_pub_stop "$2"; sleep "${3:-1}"; rtsp_pub "$2";;
esac
