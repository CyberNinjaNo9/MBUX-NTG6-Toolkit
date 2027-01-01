#!/bin/bash
# aa-fullscreen.sh — Native 1920x720 square-pixel Android Auto FULLSCREEN for HU6/NTG6 FUP4.
#
# Field-proven, persisted, and cold power-cycle verified on 2020 GLC (X253, 10.25", DisplayType enum 1)
# alongside CarPlay fullscreen.
#
# Mechanism (both levers required):
#   (A) ini   : aap39.ini / aap36.ini — add [ScreenInfo1080] (1920x1080 cropped via verticalMargin=360,
#               pixelAspectRatio=1.0) + tsWidth=1920 + displayWidth=1920. Causes libconn_aap_video_ntg6.so
#               to produce a native 1920x720 Cinemo EGLStream surface (required for full-width touch).
#   (B) binary: RemoteUI ELF — stream config -> 1920x720, CVideoResolutionManager 1080p->720p route
#               (0x455e78), and CConfigModifier DisplayInfo/TouchScreenInfo -> 1920x720.
#
# MODES (need setup READY = root-channel live on :PORT):
#   PROFILE=glc bash aa-fullscreen.sh status    # READ-ONLY state check (default PROFILE=glc)
#   PROFILE=glc bash aa-fullscreen.sh ini       # apply lever A (backup + update aap39.ini/aap36.ini)
#   PROFILE=glc bash aa-fullscreen.sh test      # apply lever B via BIND-MOUNT overlay (reverts on reboot)
#   PROFILE=glc bash aa-fullscreen.sh persist   # apply lever B ON-DISK (remount-rw + atomic mv)
#   PROFILE=glc bash aa-fullscreen.sh revert    # undo bind + restore pre-AA RemoteUI + restore ini backups
#
# Works on either stock RemoteUI OR CarPlay-fullscreen-patched RemoteUI (preserving CarPlay fullscreen).
# TYPICAL FLOW: `ini` -> `test` -> unplug Pi, connect Android phone, verify video + right-1/3 touch ->
#              re-plug Pi -> `persist` -> cold power-cycle verify.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$KIT/mods/android-auto-fullscreen/config.sh" || exit $?
MODE="${1:-status}"
case "$MODE" in
  status|ini|test|persist|revert) ;;
  *) echo "unknown mode '$MODE' (status|ini|test|persist|revert)" >&2; exit 2 ;;
esac
HU="$KIT/mods/android-auto-fullscreen/hu_${MODE}.sh"
[ -f "$HU" ] || { echo "missing HU script: $HU" >&2; exit 2; }

HDR="PROFILE='$PROFILE'; RUI='$RUI'; RUI_MD5_STOCK='$RUI_MD5_STOCK'
RUI_MD5_CARPLAY='$RUI_MD5_CARPLAY'; RUI_MD5_COMBINED='$RUI_MD5_COMBINED'
AA_PATCHES='$AA_PATCHES'
AA_INI_DIR='$AA_INI_DIR'; AA_INI_FILES='$AA_INI_FILES'
AA_DENSITY='$AA_DENSITY'; AA_ACTUAL_DENSITY='$AA_ACTUAL_DENSITY'
FS_BK_DIR='$FS_BK_DIR'; RUI_ORIG='$RUI_ORIG'; RUI_PRE_AA='$RUI_PRE_AA'"

case "$MODE" in
  persist|revert) HU_TIMEOUT="${TIMEOUT:-120}" ;;
  *)              HU_TIMEOUT="${TIMEOUT:-45}" ;;
esac

echo "=== aa-fullscreen.sh profile=$PROFILE mode=$MODE (target $RUI, BuildID ${RUI_BUILDID:0:8}…) ==="
OUT=$( { cat "$KIT/utils/hu-lib.sh"; printf '%s\n' "$HDR"; cat "$HU"; } | TIMEOUT="$HU_TIMEOUT" TAG="aa_${PROFILE}_${MODE}" bash "$KIT/utils/hu-run.sh" ); rc=$?
printf '%s\n' "$OUT"
if [ "$rc" -ne 0 ]; then
  echo "aa-fullscreen.sh: HU run FAILED (rc=$rc) — is the channel up (setup.sh READY)? Nothing changed." >&2
  exit "$rc"
fi
case "$MODE" in ini|test|persist|revert)
  "$KIT/utils/record.sh" PATCH "aa-fullscreen.sh profile=$PROFILE $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true ;;
esac
