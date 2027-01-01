#!/bin/sh
# hu_revert.sh — undo Android Auto fullscreen: drop bind overlay, restore pre-AA RemoteUI (preserving
# CarPlay fullscreen if RemoteUI.pre_aa exists, otherwise restoring stock RemoteUI.orig), restore ini backups.
TGT="$RUI"; NEW="$RUI.restore"
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' /proc/mounts 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"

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
  if [ -f "$RUI_PRE_AA" ] && [ ! -L "$RUI_PRE_AA" ]; then SRC="$RUI_PRE_AA"
  elif [ -f "$RUI_ORIG" ] && [ ! -L "$RUI_ORIG" ]; then SRC="$RUI_ORIG"
  fi
  if [ -n "$SRC" ]; then
    SRC_MD5=$(md5sum "$SRC" | cut -d' ' -f1)
    CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')
    if [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
      if cp -p "$SRC" "$NEW" && [ "$(md5sum "$NEW" | cut -d' ' -f1)" = "$SRC_MD5" ]; then
        [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
        hu_replicate_smack "$TGT" "$NEW" >/dev/null
        mv -f "$NEW" "$TGT"
        echo "restored $SRC (md5=$SRC_MD5)"
      else
        echo "RESTORE_FAIL — keeping existing $TGT"; rm -f "$NEW"
      fi
      sync; hu_remount_ro
    else
      echo "NOT_WRITABLE ($ROOT_DEV) — cannot restore on-disk"; hu_remount_ro
    fi
  else
    echo "patched but NO $RUI_PRE_AA or $RUI_ORIG backup found!"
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
