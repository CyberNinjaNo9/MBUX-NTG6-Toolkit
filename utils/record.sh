#!/bin/bash
# record.sh — append a timestamped entry to the Pi-side AUDIT LOG of HU changes (~/mbtk_changelog/CHANGES.log).
# WHY: there is NO firmware restore on this HU. Every change to the HU MUST be recorded here so we can
# audit (and reverse) later. The log is append-only and lives on the Pi (persistent, survives HU resets).
# The payload tools auto-record their own changes; use THIS for anything manual (e.g., a coding write).
#   bash utils/record.sh CODING "0x036E DASHCAM activated byte22.bit2 set (minimal write), tester 0x0EF0"
#   bash utils/record.sh NOTE   "freeform note"
# Categories in use: PATCH REVERT SCPKEY FIREWALL OBSERVER CODING PULL NOTE
set -u
LOGDIR="${MBTK_CHANGELOG:-$HOME/mbtk_changelog}"; mkdir -p "$LOGDIR"
CAT="${1:-NOTE}"; shift 2>/dev/null || true; MSG="${*:-}"
printf '%s | %-8s | %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CAT" "$MSG" >> "$LOGDIR/CHANGES.log"
echo "recorded:"; tail -1 "$LOGDIR/CHANGES.log"
