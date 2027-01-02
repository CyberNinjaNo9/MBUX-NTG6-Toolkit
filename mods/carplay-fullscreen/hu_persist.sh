#!/bin/sh
# hu_persist.sh — lever B ON-DISK (PERMANENT). umount bind -> detect active ext4 root slot (p1/p2) ->
# remount-rw + GATE -> cp+patch+verify+caps RemoteUI.new -> atomic mv -> remount ro -> restart.
# Auto-rollback if RemoteUI won't start.
TGT="$RUI"; NEW="$RUI.new"; ORIG="$RUI_ORIG"
# Detect actual ext4 root device (handles both A/B slots: /dev/mmcblk0p1 on GLC, /dev/mmcblk0p2 on GLE)
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' /proc/mounts 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"
# 1. drop any bind overlay so the real on-disk backing file is exposed/replaceable
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; fi
sleep 1
# 2. check the backing file BEFORE saving it as the stock backup
awk -v tgt="$TGT" '$2=="/" {root=1} $2==tgt {bound=1} END {exit (!root || bound)}' /proc/mounts || { echo "cannot confirm bind is gone — ABORT"; exit 0; }
file_md5(){
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1") || return 1
  echo "${_sum%% *}"
}
_m=$(file_md5 "$TGT") || { echo "cannot verify $TGT — ABORT (nothing written)"; exit 0; }
[ -n "$RUI_MD5_STOCK" ] && [ "$_m" = "$RUI_MD5_STOCK" ] || { echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong build or already-modified; ABORT (nothing written)"; exit 0; }
if [ "$(hu_rb "$TGT" "$FS_OFF1")" != "$FS_OFF1_ORIG" ] || [ "$(hu_rb "$TGT" "$FS_OFF2")" != "$FS_OFF2_ORIG" ]; then echo "BACKING_NOT_STOCK (@off1=$(hu_rb "$TGT" "$FS_OFF1") @off2=$(hu_rb "$TGT" "$FS_OFF2")) — ABORT (nothing written)"; exit 0; fi
if [ -e "$ORIG" ] || [ -L "$ORIG" ]; then
  [ "$(file_md5 "$ORIG")" = "$_m" ] || { echo "invalid stock backup: $ORIG — ABORT"; exit 0; }
else
  _bak="$ORIG.tmp.$$"
  if ! mkdir -p "$FS_BK_DIR" || ! rm -f "$_bak" || ! cp -p "$TGT" "$_bak" ||
     [ "$(file_md5 "$_bak")" != "$_m" ] || ! mv -f "$_bak" "$ORIG"; then
    rm -f "$_bak" 2>/dev/null; echo "BACKUP_FAIL $ORIG — ABORT"; exit 0
  fi
fi
CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')   # file-caps, for .new + rollback
# 3. remount rw (device-explicit) + mandatory verify-writable gate
if [ "$(hu_remount_rw)" != "WRITABLE_OK" ]; then echo "NOT_WRITABLE despite remount ($ROOT_DEV) — ABORT (fallback: boot-rebind)"; hu_remount_ro; exit 0; fi
echo "root writable; $(grep -E ' / ext4' /proc/mounts)"
# 4. copy -> patch -> verify full md5 -> replicate caps/SMACK AFTER writes
if ! cp -p "$TGT" "$NEW"; then echo "COPY_FAIL on .new — ABORT"; rm -f "$NEW"; hu_remount_ro; exit 0; fi
hu_patch4 "$NEW" "$FS_OFF1" "$FS_OFF1_B64"
[ "$FS_OFF2_NEW" != "$FS_OFF2_ORIG" ] && hu_patch4 "$NEW" "$FS_OFF2" "$FS_OFF2_B64"
if [ "$(hu_rb "$NEW" "$FS_OFF1")" != "$FS_OFF1_NEW" ] || [ "$(hu_rb "$NEW" "$FS_OFF2")" != "$FS_OFF2_NEW" ] || [ "$(file_md5 "$NEW")" != "$RUI_MD5_PATCHED" ]; then
  echo "PATCH_FAIL on .new — ABORT"; rm -f "$NEW"; hu_remount_ro; exit 0
fi
[ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
hu_replicate_smack "$TGT" "$NEW" >/dev/null
# 5. atomic swap + remount ro IMMEDIATELY (minimal rw window; crash-safe via rename + journaling)
mv -f "$NEW" "$TGT"; sync; hu_remount_ro
echo "on-disk md5=$(md5sum "$TGT"|cut -d' ' -f1) (want $RUI_MD5_PATCHED) bytes @off1=$(hu_rb "$TGT" "$FS_OFF1") @off2=$(hu_rb "$TGT" "$FS_OFF2")"
# 6. restart + verify; auto-rollback to stock (cap-preserved) if it won't come up
hu_svc_restart remoteui.service
# poll is-active (slow-starting RemoteUI can still be "activating" at a fixed check -> spurious rollback)
_act=""; i=0; while [ "$i" -lt 30 ]; do _act=$(systemctl is-active remoteui.service 2>&1); [ "$_act" = active ] && break; sleep 2; i=$((i+1)); done
if [ "$_act" != active ]; then
  echo "!! RemoteUI NOT ACTIVE after patch -> AUTO-ROLLBACK to stock"
  [ "$(file_md5 "$ORIG")" = "$RUI_MD5_STOCK" ] || { echo "ROLLBACK_FAIL: invalid stock backup $ORIG"; exit 0; }
  hu_remount_rw >/dev/null
  if cp -p "$ORIG" "$NEW" && [ "$(file_md5 "$NEW")" = "$RUI_MD5_STOCK" ]; then
    [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
    hu_replicate_smack "$TGT" "$NEW" >/dev/null
    mv -f "$NEW" "$TGT"
  fi
  sync; hu_remount_ro
  hu_svc_restart remoteui.service; echo "post-rollback md5=$(md5sum "$TGT"|cut -d' ' -f1)"
else echo "PERSIST_OK — power-cycle + reconnect CarPlay to confirm it survives the reboot."; fi
