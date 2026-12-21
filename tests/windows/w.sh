#!/usr/bin/env bash
# Runs a command on the Windows test PC over SSH. Env: WIN_HOST (user@host, required), WIN_KEY (optional identity file).
set -uo pipefail
: "${WIN_HOST:?set WIN_HOST=user@host}"
ssh -o BatchMode=yes -o LogLevel=ERROR ${WIN_KEY:+-i "$WIN_KEY"} "$WIN_HOST" "$@" 2>&1 | grep -v -i "post-quantum\|store now, decrypt\|may need to be upgraded"
