#!/bin/sh
# hu_test.sh — lever B via BIND-MOUNT overlay (non-persistent test). On-disk /opt stays pristine;
# reverts on umount/reboot. Patches a /tmp copy (exec-capable tmpfs), replicates file-caps AFTER dd, binds it.
TGT="$RUI"; CP=/tmp/RemoteUI.patched
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then echo "already bind-mounted — run status/revert first; ABORT"; exit 0; fi
_m=$(md5sum "$TGT" 2>/dev/null|cut -d' ' -f1); [ "$_m" = "$RUI_MD5_STOCK" ] || { echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong RemoteUI build or already-modified; NOT patching blind; ABORT"; exit 0; }
# guard: on-disk must be stock (don't double-patch)
if [ "$(hu_rb "$TGT" "$FS_OFF1")" != "$FS_OFF1_ORIG" ] || [ "$(hu_rb "$TGT" "$FS_OFF2")" != "$FS_OFF2_ORIG" ]; then echo "on-disk NOT stock (@off1=$(hu_rb "$TGT" "$FS_OFF1") @off2=$(hu_rb "$TGT" "$FS_OFF2")) — ABORT"; exit 0; fi
rm -f "$CP"
cp -p "$TGT" "$CP" || { echo "COPY_FAIL; ABORT"; exit 0; }
hu_patch4 "$CP" "$FS_OFF1" "$FS_OFF1_B64"
[ "$FS_OFF2_NEW" != "$FS_OFF2_ORIG" ] && hu_patch4 "$CP" "$FS_OFF2" "$FS_OFF2_B64"
if [ "$(hu_rb "$CP" "$FS_OFF1")" != "$FS_OFF1_NEW" ] || [ "$(hu_rb "$CP" "$FS_OFF2")" != "$FS_OFF2_NEW" ] || [ "$(md5sum "$CP" | cut -d' ' -f1)" != "$RUI_MD5_PATCHED" ]; then
  echo "PATCH_FAIL on copy; ABORT"; rm -f "$CP"; exit 0
fi
# replicate caps/SMACK AFTER dd writes so Linux cap_inode_killpriv() does not strip them
hu_replicate_caps "$TGT" "$CP"; hu_replicate_smack "$TGT" "$CP"
echo "patched /tmp copy OK md5=$RUI_MD5_PATCHED (on-disk $TGT untouched md5=$(md5sum "$TGT"|cut -d' ' -f1))"
if mount --bind "$CP" "$TGT" 2>&1; then echo BIND_OK; else echo "BIND_FAIL (SMACK mount policy?) — ABORT"; rm -f "$CP"; exit 0; fi
hu_svc_restart remoteui.service
echo "exe=$(readlink /proc/$(pidof RemoteUI 2>/dev/null)/exe 2>/dev/null) via-bind-bytes=$(hu_rb "$TGT" "$FS_OFF1") (want $FS_OFF1_NEW)"
echo ">>> now UNPLUG the Pi, connect the phone/CarLinkit, and check CarPlay fills the screen."
