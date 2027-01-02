#!/bin/sh
# hu_revert.sh — undo Android Auto fullscreen: drop bind overlay, restore pre-AA RemoteUI (preserving
# CarPlay fullscreen if RemoteUI.pre_aa exists, otherwise restoring stock RemoteUI.orig), restore ini backups.
TGT="$RUI"; NEW="$RUI.restore"
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' /proc/mounts 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"

file_md5() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1") || return 1
  echo "${_sum%% *}"
}

restore_fail() {
  echo "RESTORE_FAIL ($1) — keeping existing $TGT"
  rm -f "$NEW"; sync; hu_remount_ro; exit 0
}

echo "-- bind overlay --"
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then
  { umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; } && echo "umounted bind"
  rm -f /tmp/RemoteUI.aa_patched
else
  echo "no bind"
fi

echo "-- on-disk RemoteUI --"
_cur_md5=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1)
if [ "$_cur_md5" = "$RUI_MD5_STOCK" ] || [ "$_cur_md5" = "$RUI_MD5_CARPLAY" ]; then
  echo "already pre-AA (md5=$_cur_md5)"
else
  SRC=""
  if [ -e "$RUI_PRE_AA" ] || [ -L "$RUI_PRE_AA" ]; then
    SRC="$RUI_PRE_AA"; SRC_MD5="$RUI_MD5_CARPLAY"
  elif [ -e "$RUI_ORIG" ] || [ -L "$RUI_ORIG" ]; then
    SRC="$RUI_ORIG"; SRC_MD5="$RUI_MD5_STOCK"
  fi
  if [ -n "$SRC" ]; then
    _got_md5=$(file_md5 "$SRC") || _got_md5="invalid"
    if [ -z "$SRC_MD5" ] || [ "$_got_md5" != "$SRC_MD5" ]; then
      echo "RESTORE_FAIL ($SRC: got=$_got_md5 want=${SRC_MD5:-unset} profile=$PROFILE) — ABORT"; exit 0
    fi
    CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')
    if [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
      rm -f "$NEW" || { echo "RESTORE_FAIL (remove $NEW) — ABORT"; hu_remount_ro; exit 0; }
      if cp -p "$SRC" "$NEW" && [ "$(file_md5 "$NEW")" = "$SRC_MD5" ]; then
        [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
        hu_replicate_smack "$TGT" "$NEW" >/dev/null
        mv -f "$NEW" "$TGT" || restore_fail "rename"
        echo "restored $SRC (md5=$SRC_MD5)"
      else
        restore_fail "copy or md5"
      fi
      sync; hu_remount_ro
    else
      echo "NOT_WRITABLE ($ROOT_DEV) — cannot restore on-disk"; hu_remount_ro; exit 0
    fi
  else
    echo "patched but NO $RUI_PRE_AA or $RUI_ORIG backup found!"; exit 0
  fi
fi

echo "-- ini --"
for name in $AA_INI_FILES; do
  f="$AA_INI_DIR/$name"; bak="$FS_BK_DIR/$name.bak"
  if [ -f "$bak" ] && [ ! -L "$bak" ] && [ -f "$f" ]; then
    cat "$bak" > "$f" && echo "restored $name from $bak"
  else
    echo "no backup for $name"
  fi
done

hu_svc_restart remoteui.service
echo "final: md5=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1)"
