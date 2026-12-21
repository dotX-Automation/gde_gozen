#!/usr/bin/env bash
# Runs a test script of the Windows test project (see the README for the layout under the home folder). Usage: wrun.sh <script.gd|--import> [KEY=VALUE...]; a GOZEN_FILE without a backslash is taken from the media folder. Env: WIN_GODOT (default godot\Godot_v4.8-stable_win64_console.exe, relative to the test folder), WIN_DIR (default gozen-test).
set -uo pipefail
s=$1; shift
exe='$T\'"${WIN_GODOT:-godot\\Godot_v4.8-stable_win64_console.exe}"
ps='$ProgressPreference="SilentlyContinue"; $T="$HOME\'"${WIN_DIR:-gozen-test}"'"; '
for kv in "$@"; do
  k=${kv%%=*}; v=${kv#*=}
  [ "$k" = GOZEN_FILE ] && [[ "$v" != *\\* ]] && v='$T\media\'"$v"
  ps+="\$env:$k=\"$v\"; "
done
if [ "$s" = --import ]; then
  ps+="& \"$exe\" --headless --import --path \"\$T\\proj\" 2>&1 | Out-Null; \"IMPORT1=\$LASTEXITCODE\"; & \"$exe\" --headless --import --path \"\$T\\proj\" 2>&1 | Out-Null; \"IMPORT2=\$LASTEXITCODE\""
else
  ps+="& \"$exe\" --headless --path \"\$T\\proj\" --script res://$s 2>&1 | % { \"\$_\" }; \"EXIT=\$LASTEXITCODE\""
fi
exec "$(dirname "${BASH_SOURCE[0]}")/ps.sh" "$ps"
