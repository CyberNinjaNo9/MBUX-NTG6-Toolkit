#!/bin/sh
# hu_test.sh — lever B via BIND-MOUNT overlay (non-persistent test). On-disk /opt stays pristine;
# reverts on umount/reboot. Patches a /tmp copy (exec-capable tmpfs), replicates file-caps, binds it.
TGT="$RUI"
CP="${TMP_PATCHED:-/tmp/RemoteUI.patched}"
PROC_MOUNTS="${PROC_MOUNTS:-/proc/mounts}"

if grep -q 'remoteui/bin/RemoteUI' "$PROC_MOUNTS" 2>/dev/null; then
  echo "ALREADY_BOUND ($TGT already mounted in $PROC_MOUNTS) — run revert first; ABORT"
  exit 1
fi

_m=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1)
if [ "$_m" != "$RUI_MD5_STOCK" ]; then
  echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong RemoteUI build or already-modified; NOT patching blind; ABORT"
  exit 1
fi

# guard: on-disk must be stock at both offsets (don't double-patch)
_b1=$(hu_rb "$TGT" "$FS_OFF1")
_b2=$(hu_rb "$TGT" "$FS_OFF2")
if [ "$_b1" != "$FS_OFF1_ORIG" ] || [ "$_b2" != "$FS_OFF2_ORIG" ]; then
  echo "on-disk NOT stock (@off1=$_b1 want $FS_OFF1_ORIG, @off2=$_b2 want $FS_OFF2_ORIG) — already patched/bound? run status/revert first; ABORT"
  exit 1
fi

rm -f "$CP"
if ! cp -p "$TGT" "$CP"; then
  echo "COPY_FAIL cp -p $TGT $CP — ABORT"
  rm -f "$CP"
  exit 1
fi
hu_patch4 "$CP" "$FS_OFF1" "$FS_OFF1_B64"
hu_patch4 "$CP" "$FS_OFF2" "$FS_OFF2_B64"
_pb1=$(hu_rb "$CP" "$FS_OFF1")
_pb2=$(hu_rb "$CP" "$FS_OFF2")
_pm=$(md5sum "$CP" 2>/dev/null | cut -d' ' -f1)
if [ "$_pb1" != "$FS_OFF1_NEW" ] || [ "$_pb2" != "$FS_OFF2_NEW" ] || [ "$_pm" != "$RUI_MD5_PATCHED" ]; then
  echo "PATCH_FAIL on copy (@off1=$_pb1 @off2=$_pb2 md5=$_pm want=$RUI_MD5_PATCHED) — ABORT"
  rm -f "$CP"
  exit 1
fi
# apply caps + SMACK AFTER all writes so Linux cap_inode_killpriv does not strip security.capability
if ! hu_replicate_caps "$TGT" "$CP"; then
  echo "CAP_FAIL replicating caps onto $CP — ABORT"
  rm -f "$CP"
  exit 1
fi
hu_replicate_smack "$TGT" "$CP"
echo "patched /tmp copy OK (md5=$_pm; on-disk $TGT untouched md5=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1))"

if mount --bind "$CP" "$TGT" 2>&1; then
  echo "BIND_OK"
else
  echo "BIND_FAIL (SMACK mount policy?) — ABORT"
  rm -f "$CP"
  exit 1
fi

hu_svc_restart remoteui.service
_pid=$(pidof RemoteUI 2>/dev/null | awk 'NF{print $1; exit}')
_exe=""
[ -n "$_pid" ] && _exe=$(readlink "/proc/$_pid/exe" 2>/dev/null)
echo "exe=$_exe pid=${_pid:-none} via-bind-bytes=$(hu_rb "$TGT" "$FS_OFF1") (want $FS_OFF1_NEW)"
echo ">>> now UNPLUG the Pi, connect the phone/CarLinkit, and check CarPlay fills the screen."
echo "TEST_OK"
exit 0
