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
case "$MODE" in
  status|ini|test|persist|revert) ;;
  *) echo "unknown mode '$MODE' (status|ini|test|persist|revert)" >&2; exit 2 ;;
esac
HU="$KIT/mods/carplay-fullscreen/hu_${MODE}.sh"
[ -f "$HU" ] || { echo "missing HU script: $HU" >&2; exit 2; }

# constants header: Pi-side config.sh values -> HU-side shell vars the hu_*.sh use
HDR="RUI='$RUI'; RUI_MD5_STOCK='$RUI_MD5_STOCK'; RUI_MD5_PATCHED='$RUI_MD5_PATCHED'
FS_OFF1='$FS_OFF1'; FS_OFF2='$FS_OFF2'
FS_OFF1_ORIG='$FS_OFF1_ORIG'; FS_OFF1_NEW='$FS_OFF1_NEW'; FS_OFF1_B64='$FS_OFF1_B64'
FS_OFF2_ORIG='$FS_OFF2_ORIG'; FS_OFF2_NEW='$FS_OFF2_NEW'; FS_OFF2_B64='$FS_OFF2_B64'
CP_INI='$CP_INI'; CP_PHYSW_STOCK='$CP_PHYSW_STOCK'; CP_PHYSW_FULL='$CP_PHYSW_FULL'; CP_PHYSH_STOCK='$CP_PHYSH_STOCK'
FS_BK_DIR='$FS_BK_DIR'; RUI_ORIG='$RUI_ORIG'; RUI_ORIG_CAPS='$RUI_ORIG_CAPS'; RUI_ORIG_SMACK='$RUI_ORIG_SMACK'; CP_INI_BAK='$CP_INI_BAK'"

case "$MODE" in
  persist|revert) HU_TIMEOUT="${TIMEOUT:-120}" ;;
  *)              HU_TIMEOUT="${TIMEOUT:-45}" ;;
esac

echo "=== fullscreen.sh mode=$MODE (target $RUI, BuildID ${RUI_BUILDID:0:8}…) ==="
OUT=$( { cat "$KIT/utils/hu-lib.sh"; printf '%s\n' "$HDR"; cat "$HU"; } | TIMEOUT="$HU_TIMEOUT" TAG="fs_$MODE" bash "$KIT/utils/hu-run.sh" ); rc=$?
[ -n "$OUT" ] && printf '%s\n' "$OUT"
if [ "$rc" -ne 0 ]; then
  if [ -z "$OUT" ]; then
    echo "fullscreen.sh: HU run FAILED (rc=$rc) — is the channel up (setup.sh READY)? Nothing changed." >&2
  else
    echo "fullscreen.sh: mode=$MODE FAILED (rc=$rc)" >&2
  fi
  exit "$rc"
fi

has_marker() {
  printf '%s\n' "$OUT" | grep -Eq "(^|[^A-Za-z0-9_])($1)([^A-Za-z0-9_]|$)"
}

# verify explicit HU-side success/failure markers (merge-order independent with utils/hu-run.sh)
case "$MODE" in
  ini)
    if has_marker "INI_FAIL|ABORT" || ! has_marker "INI_OK|INI_ALREADY_${CP_PHYSW_FULL}"; then
      echo "fullscreen.sh: ini FAILED or aborted on HU — not recording change." >&2
      exit 1
    fi
    if has_marker "INI_OK"; then
      "$KIT/utils/record.sh" PATCH "fullscreen.sh $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true
    fi
    ;;
  test)
    if has_marker "ABORT|ALREADY_BOUND|PATCH_FAIL|BIND_FAIL|COPY_FAIL|CAP_FAIL|TEST_FAIL" \
       || ! has_marker "BIND_OK" || ! has_marker "TEST_OK"; then
      echo "fullscreen.sh: test FAILED or aborted on HU — not recording change." >&2
      exit 1
    fi
    "$KIT/utils/record.sh" PATCH "fullscreen.sh $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true
    ;;
  persist)
    if has_marker "ABORT|PATCH_FAIL|NOT_WRITABLE|COPY_FAIL|CAP_FAIL|SMACK_FAIL|SWAP_FAIL|UMOUNT_FAIL|BACKUP_FAIL|BACKUP_CORRUPT|RO_FAIL|ROLLBACK_START|ROLLBACK_FAIL|PERSIST_FAIL" \
       || ! has_marker "PERSIST_OK"; then
      echo "fullscreen.sh: persist FAILED or rolled back on HU — not recording change." >&2
      exit 1
    fi
    "$KIT/utils/record.sh" PATCH "fullscreen.sh $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true
    ;;
  revert)
    if has_marker "ABORT|REVERT_FAIL|NOT_WRITABLE|UMOUNT_FAIL|COPY_FAIL|CAP_FAIL|SMACK_FAIL|SWAP_FAIL|RO_FAIL|INI_RESTORE_FAIL" \
       || ! has_marker "REVERT_OK"; then
      echo "fullscreen.sh: revert FAILED on HU — not recording change." >&2
      exit 1
    fi
    "$KIT/utils/record.sh" REVERT "fullscreen.sh $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true
    ;;
esac
