#!/bin/sh
# hu_revert.sh — undo fullscreen: drop bind overlay, restore on-disk RemoteUI.orig (if patched), restore ini.
TGT="$RUI"
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' /proc/mounts 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"
echo "-- bind overlay --"
if grep -q 'remoteui/bin/RemoteUI' /proc/mounts; then { umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; } && echo "umounted bind"; else echo "no bind"; fi
echo "-- on-disk RemoteUI --"
if [ "$(hu_rb "$TGT" "$FS_OFF1")" = "$FS_OFF1_ORIG" ]; then echo "already stock (@off1=$FS_OFF1_ORIG)"
elif [ -f "$RUI_ORIG" ]; then
  CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')
  if [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
    cp "$RUI_ORIG" "$TGT"; [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$TGT" 2>/dev/null; sync; hu_remount_ro
    echo "restored RemoteUI.orig (md5=$(md5sum "$TGT"|cut -d' ' -f1))"
  else echo "NOT_WRITABLE — cannot restore on-disk"; hu_remount_ro; fi
else echo "patched but NO RemoteUI.orig backup — cannot restore on-disk!"; fi
echo "-- ini --"
if [ -f "$CP_INI_BAK" ]; then cat "$CP_INI_BAK" > "$CP_INI" && echo "restored ini ($(grep -E '^PhysicalWidth=|^Width=' "$CP_INI" | tr '\n' ' '))"; else echo "no ini backup"; fi
hu_svc_restart remoteui.service
echo "final: md5=$(md5sum "$TGT"|cut -d' ' -f1) ini=$(grep '^PhysicalWidth=' "$CP_INI")"
