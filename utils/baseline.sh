#!/bin/bash
# baseline.sh — capture the HU PRE-CHANGE baseline into the Pi audit log. Run ONCE at READY,
# BEFORE any state-changing payload. Read-only (no HU changes). Needs setup.sh == READY.
set -u
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
sudo fuser -k "${PORT}/tcp" >/dev/null 2>&1; sleep 1
PORT="$PORT" WAIT="${WAIT:-90}" MBTK_CHANGELOG="${MBTK_CHANGELOG:-$HOME/mbtk_changelog}" python3 -I "$KIT/utils/baseline.py"; rc=$?
echo "baseline.sh rc=$rc (audit log: ${MBTK_CHANGELOG:-$HOME/mbtk_changelog})"
exit "$rc"
