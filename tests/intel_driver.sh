#!/usr/bin/env bash
# Extracts Intel's iHD VAAPI driver (Debian/Ubuntu packages, no root needed) into $WORK/vadrv, which matrix.sh's vaapi mode then uses.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
mkdir -p "$WORK/vadrv/root"
cd "$WORK/vadrv"
apt download intel-media-va-driver-non-free libigdgmm12
for d in *.deb; do dpkg -x "$d" root; done
ls "$VADRV/dri"
