#!/bin/sh
# hu_persist.sh — lever B ON-DISK (PERMANENT). umount bind -> device-explicit remount-rw + GATE ->
# cp+cap+patch RemoteUI.new -> atomic mv -> remount ro -> restart. Auto-rollback if RemoteUI won't start.
TGT="$RUI"; NEW="$RUI.new"; ORIG="$RUI_ORIG"
# 1. drop any bind overlay so the real on-disk backing file is exposed/replaceable
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; fi
sleep 1
# 2. capture a STOCK backup (once) + sanity the backing file is really stock before we touch it
mkdir -p "$FS_BK_DIR"; [ -f "$ORIG" ] || cp -p "$TGT" "$ORIG"
_m=$(md5sum "$TGT" 2>/dev/null|cut -d' ' -f1); [ "$_m" = "$RUI_MD5_STOCK" ] || { echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong build or already-modified; ABORT (nothing written)"; exit 0; }
if [ "$(hu_rb "$TGT" "$FS_OFF1")" != "$FS_OFF1_ORIG" ]; then echo "BACKING_NOT_STOCK (@off1=$(hu_rb "$TGT" "$FS_OFF1")) — ABORT (nothing written)"; exit 0; fi
CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')   # file-caps, for .new + rollback
# 3. remount rw (device-explicit) + mandatory verify-writable gate
if [ "$(hu_remount_rw)" != "WRITABLE_OK" ]; then echo "NOT_WRITABLE despite remount — ABORT (fallback: boot-rebind)"; hu_remount_ro; exit 0; fi
echo "root writable; $(grep -E ' / ext4' /proc/mounts)"
# 4. copy -> replicate caps -> patch -> verify the .new
cp -p "$TGT" "$NEW"; [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null; hu_replicate_smack "$TGT" "$NEW" >/dev/null
hu_patch4 "$NEW" "$FS_OFF1" "$FS_OFF1_B64"; hu_patch4 "$NEW" "$FS_OFF2" "$FS_OFF2_B64"
if [ "$(hu_rb "$NEW" "$FS_OFF1")" != "$FS_OFF1_NEW" ] || [ "$(hu_rb "$NEW" "$FS_OFF2")" != "$FS_OFF2_NEW" ]; then echo "PATCH_FAIL on .new — ABORT"; rm -f "$NEW"; hu_remount_ro; exit 0; fi
# 5. atomic swap + remount ro IMMEDIATELY (minimal rw window; crash-safe via rename + journaling)
mv -f "$NEW" "$TGT"; sync; hu_remount_ro
echo "on-disk md5=$(md5sum "$TGT"|cut -d' ' -f1) (want $RUI_MD5_PATCHED) bytes @off1=$(hu_rb "$TGT" "$FS_OFF1") @off2=$(hu_rb "$TGT" "$FS_OFF2")"
# 6. restart + verify; auto-rollback to stock (cap-preserved) if it won't come up
hu_svc_restart remoteui.service
# poll is-active (slow-starting RemoteUI can still be "activating" at a fixed check -> spurious rollback)
_act=""; i=0; while [ "$i" -lt 30 ]; do _act=$(systemctl is-active remoteui.service 2>&1); [ "$_act" = active ] && break; sleep 2; i=$((i+1)); done
if [ "$_act" != active ]; then
  echo "!! RemoteUI NOT ACTIVE after patch -> AUTO-ROLLBACK to stock"
  hu_remount_rw >/dev/null; cp "$ORIG" "$TGT"; [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$TGT" 2>/dev/null; sync; hu_remount_ro
  hu_svc_restart remoteui.service; echo "post-rollback md5=$(md5sum "$TGT"|cut -d' ' -f1)"
else echo "PERSIST_OK — power-cycle + reconnect CarPlay to confirm it survives the reboot."; fi
