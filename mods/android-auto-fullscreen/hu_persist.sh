#!/bin/sh
# hu_persist.sh — lever B ON-DISK (PERMANENT). umount bind -> detect active ext4 root slot (p1/p2) ->
# verify backing binary -> stage & verify in /tmp -> remount-rw + GATE -> atomic swap + post-write caps/SMACK ->
# remount-ro + verify -> restart with auto-rollback on failure.
TGT="$RUI"; WORK=/tmp/RemoteUI.aa_persist; NEW="$RUI.new"
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' /proc/mounts 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"

file_md5() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1") || return 1
  echo "${_sum%% *}"
}

# 1. Stop RemoteUI and drop any bind overlay so the real on-disk backing file is exposed
systemctl stop remoteui.service 2>/dev/null
sleep 2
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; fi
sleep 1
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then
  echo "cannot confirm bind is gone — ABORT"; systemctl start remoteui.service; exit 0
fi

# 2. Verify backing binary is either stock OR CarPlay-patched
_m=$(file_md5 "$TGT") || { echo "cannot verify $TGT — ABORT"; systemctl start remoteui.service; exit 0; }
if [ "$_m" != "$RUI_MD5_STOCK" ] && [ "$_m" != "$RUI_MD5_CARPLAY" ]; then
  echo "BUILD/STATE MISMATCH md5=$_m (want stock=$RUI_MD5_STOCK or carplay=$RUI_MD5_CARPLAY) — ABORT"
  systemctl start remoteui.service; exit 0
fi
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; orig="${rest%%:*}"
  cur=$(hu_rb "$TGT" "$off")
  if [ "$cur" != "$orig" ]; then
    echo "PRE-PATCH BYTE MISMATCH @$off got=$cur want=$orig — ABORT"
    systemctl start remoteui.service; exit 0
  fi
done

# 3. Backup before touching / (keep RemoteUI.orig strictly stock; save pre-AA copy if starting from CarPlay-patched)
mkdir -p "$FS_BK_DIR" || { echo "BACKUP_DIR_FAIL — ABORT"; systemctl start remoteui.service; exit 0; }
if [ "$_m" = "$RUI_MD5_STOCK" ]; then
  if [ -e "$RUI_ORIG" ] || [ -L "$RUI_ORIG" ]; then
    [ "$(file_md5 "$RUI_ORIG")" = "$RUI_MD5_STOCK" ] || { echo "invalid stock backup $RUI_ORIG — ABORT"; systemctl start remoteui.service; exit 0; }
  else
    _bak="$RUI_ORIG.tmp.$$"; rm -f "$_bak"
    if ! cp -p "$TGT" "$_bak" || [ "$(file_md5 "$_bak")" != "$RUI_MD5_STOCK" ] || ! mv -f "$_bak" "$RUI_ORIG"; then
      rm -f "$_bak" 2>/dev/null; echo "BACKUP_FAIL $RUI_ORIG — ABORT"; systemctl start remoteui.service; exit 0
    fi
  fi
  ROLLBACK_SRC="$RUI_ORIG"
else
  _bak="$RUI_PRE_AA.tmp.$$"; rm -f "$_bak"
  if ! cp -p "$TGT" "$_bak" || [ "$(file_md5 "$_bak")" != "$_m" ] || ! mv -f "$_bak" "$RUI_PRE_AA"; then
    rm -f "$_bak" 2>/dev/null; echo "BACKUP_FAIL $RUI_PRE_AA — ABORT"; systemctl start remoteui.service; exit 0
  fi
  ROLLBACK_SRC="$RUI_PRE_AA"
fi
ROLLBACK_MD5="$_m"
CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')

# 4. Stage & verify patched binary in /tmp BEFORE remounting / rw
rm -f "$WORK"
cp -p "$TGT" "$WORK" || { echo "STAGE_COPY_FAIL — ABORT"; systemctl start remoteui.service; exit 0; }
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; rest="${rest#*:}"; b64="$rest"
  hu_patch4 "$WORK" "$off" "$b64"
done
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; new="${rest%%:*}"
  cur=$(hu_rb "$WORK" "$off")
  if [ "$cur" != "$new" ]; then
    echo "PATCH_FAIL @$off got=$cur want=$new — ABORT"; rm -f "$WORK"; systemctl start remoteui.service; exit 0
  fi
done
WANT_MD5=$(file_md5 "$WORK")
if [ "$_m" = "$RUI_MD5_CARPLAY" ] && [ -n "$RUI_MD5_COMBINED" ] && [ "$WANT_MD5" != "$RUI_MD5_COMBINED" ]; then
  echo "COMBINED_MD5_MISMATCH ($WANT_MD5 != $RUI_MD5_COMBINED) — ABORT"
  rm -f "$WORK"; systemctl start remoteui.service; exit 0
fi
echo "staged md5=$WANT_MD5 (pre-patch md5=$_m)"

# 5. Remount / rw, copy to .new, verify full MD5, replicate caps/SMACK AFTER write, atomic mv, remount ro
if [ "$(hu_remount_rw)" != "WRITABLE_OK" ]; then
  echo "NOT_WRITABLE ($ROOT_DEV) — ABORT"; rm -f "$WORK"; hu_remount_ro; systemctl start remoteui.service; exit 0
fi
echo "root writable; $(grep -E ' / ext4' /proc/mounts)"
rm -f "$NEW"
if ! cp -p "$WORK" "$NEW" || [ "$(file_md5 "$NEW")" != "$WANT_MD5" ]; then
  echo "WRITE_OR_MD5_FAIL on $NEW — ABORT"; rm -f "$NEW" "$WORK"; hu_remount_ro; systemctl start remoteui.service; exit 0
fi
[ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
hu_replicate_smack "$TGT" "$NEW" >/dev/null
mv -f "$NEW" "$TGT"
sync
hu_remount_ro
rm -f "$WORK" /tmp/RemoteUI.aa_patched

DISK_MD5=$(file_md5 "$TGT")
echo "on-disk md5=$DISK_MD5 (want $WANT_MD5)"
grep -E ' / ext4' /proc/mounts

# 6. Restart & verify; atomic auto-rollback if RemoteUI fails to come up
hu_svc_restart remoteui.service
_act=""; i=0; while [ "$i" -lt 30 ]; do _act=$(systemctl is-active remoteui.service 2>&1); [ "$_act" = active ] && break; sleep 2; i=$((i+1)); done
if [ "$_act" != active ] || [ "$DISK_MD5" != "$WANT_MD5" ]; then
  echo "!! RemoteUI NOT ACTIVE or MD5 mismatch -> AUTO-ROLLBACK from $ROLLBACK_SRC"
  if [ "$(file_md5 "$ROLLBACK_SRC")" = "$ROLLBACK_MD5" ] && [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
    if cp -p "$ROLLBACK_SRC" "$NEW" && [ "$(file_md5 "$NEW")" = "$ROLLBACK_MD5" ]; then
      [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
      hu_replicate_smack "$TGT" "$NEW" >/dev/null
      mv -f "$NEW" "$TGT"
    fi
    sync; hu_remount_ro
    hu_svc_restart remoteui.service
    echo "post-rollback md5=$(file_md5 "$TGT")"
  else
    echo "ROLLBACK_FAIL — manual restore needed from $ROLLBACK_SRC"
  fi
else
  echo "AA_PERSIST_OK — power-cycle + reconnect Android Auto (and CarPlay if installed) to verify."
fi
