#!/usr/bin/env bash
# Runs matrix.sh on another Linux host (a live-USB laptop with an AMD or Intel GPU) over SSH. Usage: remote_linux.sh <media files...> ; env LINUX_HOST (user@host, required), LINUX_KEY (optional identity file), REMOTE_DIR (default gozen-hw-test, relative to the remote home), REMOTE_GODOT (Godot 4.8 binary on the host, default godot), MODES (default "sw auto vulkan"). Copies the test project (with the addon refreshed by refresh.sh) and the named media, imports once, runs the matrix.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
: "${LINUX_HOST:?set LINUX_HOST=user@host}"
ssh_o=(-o BatchMode=yes ${LINUX_KEY:+-i "$LINUX_KEY"})
d=${REMOTE_DIR:-gozen-hw-test}
"$HERE/refresh.sh"
ssh "${ssh_o[@]}" "$LINUX_HOST" "mkdir -p $d/project $d/.work/media"
rsync -a -e "ssh ${ssh_o[*]}" --exclude .work --exclude android --exclude windows --exclude project/.godot --exclude '*.uid' "$HERE/" "$LINUX_HOST:$d/"
for f in "$@"; do rsync -a -e "ssh ${ssh_o[*]}" "$(media "$f")" "$LINUX_HOST:$d/.work/media/"; done
ssh "${ssh_o[@]}" "$LINUX_HOST" "cd $d && export GODOT=${REMOTE_GODOT:-godot} && ./refresh.sh --import-only && MODES='${MODES:-sw auto vulkan}' ./matrix.sh $*"
