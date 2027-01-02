#!/bin/bash
# baseline.sh — capture the HU PRE-CHANGE baseline into the Pi audit log. Run ONCE at READY,
# BEFORE any state-changing payload. Read-only (no HU changes). Needs setup.sh == READY.
set -u
_PORT_OVERRIDE="${PORT:-}"
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
[ -n "$_PORT_OVERRIDE" ] && PORT="$_PORT_OVERRIDE"
BIND_HOST="${BIND_HOST:-0.0.0.0}"
if sudo -n fuser -k "${PORT}/tcp" >/dev/null 2>&1 || fuser -k "${PORT}/tcp" >/dev/null 2>&1; then sleep 1; fi
PORT="$PORT" BIND_HOST="$BIND_HOST" WAIT="${WAIT:-90}" MBTK_CHANGELOG="${MBTK_CHANGELOG:-$HOME/mbtk_changelog}" python3 -I "$KIT/utils/baseline.py"; rc=$?
echo "baseline.sh rc=$rc (audit log: ${MBTK_CHANGELOG:-$HOME/mbtk_changelog})"
exit "$rc"
