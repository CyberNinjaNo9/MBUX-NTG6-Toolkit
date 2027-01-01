#!/bin/sh
# hu_test.sh — lever B via BIND-MOUNT overlay (non-persistent test). On-disk /opt stays untouched;
# reverts on umount/reboot. Accepts stock OR CarPlay-fullscreen-patched RemoteUI as the backing file.
TGT="$RUI"; CP=/tmp/RemoteUI.aa_patched
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then
  echo "already bind-mounted — run status/revert first; ABORT"; exit 0
fi
_m=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1)
if [ "$_m" != "$RUI_MD5_STOCK" ] && [ "$_m" != "$RUI_MD5_CARPLAY" ]; then
  echo "BUILD/STATE MISMATCH md5=$_m (want stock=$RUI_MD5_STOCK or carplay=$RUI_MD5_CARPLAY) — ABORT"; exit 0
fi
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; orig="${rest%%:*}"
  cur=$(hu_rb "$TGT" "$off")
  if [ "$cur" != "$orig" ]; then
    echo "PRE-PATCH BYTE MISMATCH @$off got=$cur want=$orig — already patched? ABORT"; exit 0
  fi
done

rm -f "$CP"
cp -p "$TGT" "$CP" || { echo "COPY_FAIL; ABORT"; exit 0; }
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; rest="${rest#*:}"; b64="$rest"
  hu_patch4 "$CP" "$off" "$b64"
done
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; new="${rest%%:*}"
  cur=$(hu_rb "$CP" "$off")
  if [ "$cur" != "$new" ]; then
    echo "PATCH_FAIL @$off got=$cur want=$new — ABORT"; rm -f "$CP"; exit 0
  fi
done
_pm=$(md5sum "$CP" | cut -d' ' -f1)
if [ "$_m" = "$RUI_MD5_CARPLAY" ] && [ -n "$RUI_MD5_COMBINED" ] && [ "$_pm" != "$RUI_MD5_COMBINED" ]; then
  echo "MD5_MISMATCH on staged copy ($_pm != $RUI_MD5_COMBINED) — ABORT"; rm -f "$CP"; exit 0
fi

# Replicate caps/SMACK AFTER dd writes so Linux cap_inode_killpriv() does not strip them
hu_replicate_caps "$TGT" "$CP"; hu_replicate_smack "$TGT" "$CP"
echo "staged /tmp copy OK md5=$_pm (on-disk $TGT untouched md5=$_m)"
if mount --bind "$CP" "$TGT" 2>&1; then echo BIND_OK; else echo "BIND_FAIL — ABORT"; rm -f "$CP"; exit 0; fi
hu_svc_restart remoteui.service
echo "exe=$(readlink /proc/$(pidof RemoteUI 2>/dev/null)/exe 2>/dev/null) is-active=$(systemctl is-active remoteui.service 2>&1)"
echo ">>> UNPLUG the Pi, connect your Android phone, and verify native 1920x720 video + right-1/3 touch."
