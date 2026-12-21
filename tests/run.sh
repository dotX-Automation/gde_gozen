#!/usr/bin/env bash
# Runs one test script. Usage: run.sh <script.gd> [VAR=value...]. A bare GOZEN_FILE or REF_FILE name is taken from the media dir. Exit code is the script's.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
s=$1; shift
for kv in "$@"; do
  k=${kv%%=*}; v=${kv#*=}
  case $k in GOZEN_FILE|REF_FILE) v=$(media "$v");; esac
  export "$k=$v"
done
timeout "${TIMEOUT:-600}" "$GODOT" --headless --path "$PROJ" --script "res://$s" 2>&1 | grep -v "^Godot Engine\|^$\|resources still in use\|leaked at exit\|ObjectDB instances"
exit "${PIPESTATUS[0]}"
