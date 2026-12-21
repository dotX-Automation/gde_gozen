#!/usr/bin/env bash
# Sourced by the other scripts: resolves the repo root, Godot, the work dir and the media dir, and defines the run helpers.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
GODOT=${GODOT:-godot}
WORK=${WORK:-$HERE/.work}
MEDIA=$WORK/media
PROJ=$HERE/project
FAULT=$WORK/fault
VADRV=$WORK/vadrv/root/usr/lib/x86_64-linux-gnu
mkdir -p "$WORK" "$MEDIA"

# media <name|path|url>: a bare file name is taken from the media dir.
media() {
  case $1 in */*) echo "$1";; *) echo "$MEDIA/$1";; esac
}

# gd <script.gd>: runs a test script headless in the test project (the environment carries its parameters).
gd() {
  "$GODOT" --headless --path "$PROJ" --script "res://$1"
}
