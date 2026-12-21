#!/usr/bin/env bash
# Runs a PowerShell script (argument or stdin) on the Windows test PC, encoded to avoid cmd.exe quoting.
s=${1:-$(cat)}
b=$(printf '%s' "$s" | iconv -t UTF-16LE | base64 -w0)
exec "$(dirname "${BASH_SOURCE[0]}")/w.sh" "powershell -NoProfile -NonInteractive -EncodedCommand $b"
