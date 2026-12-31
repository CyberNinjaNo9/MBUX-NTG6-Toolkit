#!/bin/bash
# fullscreen.sh — CarPlay WIRED FULLSCREEN for HU6/NTG6 FUP4 (field-proven, 2026-12-30).
#
# Mechanism (two independent levers, BOTH required — window + stream must match aspect 2.667):
#   (A) ini  : carplay25.ini PhysicalWidth 195->288  => CarPlay STREAM 1920x720 (aspect 2.667). /var, persistent.
#   (B) binary: RemoteUI ELF window selector 1280x708 -> 1920x720 (2 MOVZ literals). The WINDOW fills the panel.
#   A-only = squeezed;  B-only = boxed/wrong-aspect;  A+B = fills the 1920x720 panel, correct aspect.
#
# MODES (need setup READY = root-channel live on :PORT):
#   bash fullscreen.sh status     # read current state (ini / on-disk md5 / bind / service) — READ-ONLY
#   bash fullscreen.sh ini        # apply lever A (ini PhysicalWidth=288, backup first) + restart RemoteUI
#   bash fullscreen.sh test       # apply lever B via BIND-MOUNT overlay (patched /tmp copy; reverts on reboot/umount)
#   bash fullscreen.sh persist    # apply lever B ON-DISK (remount-rw + atomic mv) = permanent across reboot
#   bash fullscreen.sh revert     # undo bind + on-disk patch + ini (restore stock)
#
# TYPICAL FLOW: `ini` -> `test` -> unplug Pi, connect phone, verify fullscreen -> re-plug Pi -> `persist`
#              -> power-cycle to confirm it survives.  BuildID-gated; aborts on any byte mismatch.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$KIT/mods/carplay-fullscreen/config.sh"
MODE="${1:-status}"
HU="$KIT/mods/carplay-fullscreen/hu_${MODE}.sh"
[ -f "$HU" ] || { echo "unknown mode '$MODE' (status|ini|test|persist|revert)"; exit 2; }

# constants header: Pi-side config.sh values -> HU-side shell vars the hu_*.sh use
HDR="RUI='$RUI'; RUI_MD5_STOCK='$RUI_MD5_STOCK'; RUI_MD5_PATCHED='$RUI_MD5_PATCHED'
FS_OFF1='$FS_OFF1'; FS_OFF2='$FS_OFF2'
FS_OFF1_ORIG='$FS_OFF1_ORIG'; FS_OFF1_NEW='$FS_OFF1_NEW'; FS_OFF1_B64='$FS_OFF1_B64'
FS_OFF2_ORIG='$FS_OFF2_ORIG'; FS_OFF2_NEW='$FS_OFF2_NEW'; FS_OFF2_B64='$FS_OFF2_B64'
CP_INI='$CP_INI'; CP_PHYSW_STOCK='$CP_PHYSW_STOCK'; CP_PHYSW_FULL='$CP_PHYSW_FULL'
FS_BK_DIR='$FS_BK_DIR'; RUI_ORIG='$RUI_ORIG'; CP_INI_BAK='$CP_INI_BAK'"

echo "=== fullscreen.sh mode=$MODE (target $RUI, BuildID ${RUI_BUILDID%%cd*}…) ==="
OUT=$( { cat "$KIT/utils/hu-lib.sh"; printf '%s\n' "$HDR"; cat "$HU"; } | TAG="fs_$MODE" bash "$KIT/utils/hu-run.sh" ); rc=$?
echo "$OUT"
if [ "$rc" -ne 0 ]; then echo "fullscreen.sh: HU run FAILED (rc=$rc) — is the channel up (setup.sh READY)? Nothing changed." >&2; exit "$rc"; fi
# audit: log any state-changing mode
case "$MODE" in ini|test|persist|revert)
  "$KIT/utils/record.sh" PATCH "fullscreen.sh $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true ;;
esac
