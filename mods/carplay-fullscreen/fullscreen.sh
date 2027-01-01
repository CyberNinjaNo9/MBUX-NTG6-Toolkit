#!/bin/bash
# fullscreen.sh — CarPlay WIRED FULLSCREEN for HU6/NTG6 FUP4 (field-proven on GLE enum 2 & GLC enum 1).
#
# Mechanism (two independent levers, BOTH required — window + stream must match aspect 2.667):
#   (A) ini   : carplay25.ini PhysicalWidth (GLE 195->288; GLC 162.53->243.73 + Width 1280->1920 for touch).
#   (B) binary: RemoteUI ELF window selector -> 1920x720 (MOVZ literals). The WINDOW fills the panel.
#   A-only = squeezed;  B-only = boxed/wrong-aspect;  A+B = fills the 1920x720 panel, correct aspect.
#
# MODES (need setup READY = root-channel live on :PORT):
#   bash fullscreen.sh status                  # read current state (default PROFILE=gle) — READ-ONLY
#   PROFILE=glc bash fullscreen.sh status      # same for 2020 GLC (X253, 10.25", DisplayType enum 1)
#   PROFILE=glc bash fullscreen.sh ini         # apply lever A (ini PhysicalWidth + Width, backup first)
#   PROFILE=glc bash fullscreen.sh test        # apply lever B via BIND-MOUNT overlay (reverts on reboot)
#   PROFILE=glc bash fullscreen.sh persist     # apply lever B ON-DISK (remount-rw + atomic mv)
#   PROFILE=glc bash fullscreen.sh revert      # undo bind + on-disk patch + ini (restore stock)
#
# TYPICAL FLOW: `ini` -> `test` -> unplug Pi, connect phone, verify fullscreen -> re-plug Pi -> `persist`
#              -> power-cycle to confirm it survives.  BuildID-gated; aborts on any byte mismatch.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$KIT/mods/carplay-fullscreen/config.sh" || exit $?
MODE="${1:-status}"
HU="$KIT/mods/carplay-fullscreen/hu_${MODE}.sh"
[ -f "$HU" ] || { echo "unknown mode '$MODE' (status|ini|test|persist|revert)"; exit 2; }

# constants header: Pi-side config.sh values -> HU-side shell vars the hu_*.sh use
HDR="PROFILE='$PROFILE'; RUI='$RUI'; RUI_MD5_STOCK='$RUI_MD5_STOCK'; RUI_MD5_PATCHED='$RUI_MD5_PATCHED'
FS_OFF1='$FS_OFF1'; FS_OFF2='$FS_OFF2'
FS_OFF1_ORIG='$FS_OFF1_ORIG'; FS_OFF1_NEW='$FS_OFF1_NEW'; FS_OFF1_B64='$FS_OFF1_B64'
FS_OFF2_ORIG='$FS_OFF2_ORIG'; FS_OFF2_NEW='$FS_OFF2_NEW'; FS_OFF2_B64='$FS_OFF2_B64'
CP_INI='$CP_INI'; CP_PHYSW_STOCK='$CP_PHYSW_STOCK'; CP_PHYSW_FULL='$CP_PHYSW_FULL'
CP_WIDTH_STOCK='$CP_WIDTH_STOCK'; CP_WIDTH_FULL='$CP_WIDTH_FULL'
FS_BK_DIR='$FS_BK_DIR'; RUI_ORIG='$RUI_ORIG'; CP_INI_BAK='$CP_INI_BAK'"

echo "=== fullscreen.sh profile=$PROFILE mode=$MODE (target $RUI, BuildID ${RUI_BUILDID%%cd*}…) ==="
OUT=$( { cat "$KIT/utils/hu-lib.sh"; printf '%s\n' "$HDR"; cat "$HU"; } | TAG="fs_${PROFILE}_${MODE}" bash "$KIT/utils/hu-run.sh" ); rc=$?
echo "$OUT"
if [ "$rc" -ne 0 ]; then echo "fullscreen.sh: HU run FAILED (rc=$rc) — is the channel up (setup.sh READY)? Nothing changed." >&2; exit "$rc"; fi
# audit: log any state-changing mode
case "$MODE" in ini|test|persist|revert)
  "$KIT/utils/record.sh" PATCH "fullscreen.sh profile=$PROFILE $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true ;;
esac
