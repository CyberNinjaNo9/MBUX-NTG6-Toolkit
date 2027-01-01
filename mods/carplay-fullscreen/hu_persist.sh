#!/bin/sh
# hu_persist.sh — lever B ON-DISK (PERMANENT). umount bind -> device-explicit remount-rw + GATE ->
# cp+patch+cap RemoteUI.new -> atomic mv -> remount ro -> restart. Auto-rollback if RemoteUI won't start.
TGT="$RUI"
NEW="$RUI.new"
STAGE="$TGT.restore"
ORIG="$RUI_ORIG"
ORIG_CAPS="${RUI_ORIG_CAPS:-$ORIG.caps}"
ORIG_SMACK="${RUI_ORIG_SMACK:-$ORIG.smack}"
PROC_MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
POLL_SLEEP="${POLL_SLEEP:-2}"
POLL_MAX="${POLL_MAX:-30}"

file_md5() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1" 2>/dev/null) || return 1
  echo "${_sum%% *}"
}

_is_root_ro() {
  awk -v dev="${ROOT_DEV:-/dev/mmcblk0p2}" '
    $2 == "/" && ($1 == dev || $3 != "rootfs") {
      found = 1
      n = split($4, o, ",")
      is_ro = 0
      for (i = 1; i <= n; i++) {
        if (o[i] == "ro") { is_ro = 1; break }
      }
      if (!is_ro) bad = 1
    }
    END { exit (found && !bad ? 0 : 1) }
  ' "$PROC_MOUNTS" 2>/dev/null
}

_restore_smack_file() {
  _dst="$1"
  _rc=0
  _applied=0
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line=$(printf '%s' "$_line" | tr -d ' \t\r')
    case "$_line" in
      security.SMACK64=*|security.SMACK64EXEC=*|security.SMACK64MMAP=*)
        _attr=${_line%%=*}
        _val=${_line#*=}
        if [ -n "$_val" ]; then
          if setfattr -n "$_attr" -v "$_val" "$_dst" 2>/dev/null; then
            _applied=1
          else
            _rc=1
          fi
        fi
        ;;
    esac
  done < "$ORIG_SMACK"
  if [ "$_rc" -ne 0 ]; then
    return 1
  fi
  if [ "$_applied" -eq 0 ]; then
    return 2
  fi
  return 0
}

# 1. drop any bind overlay so the real on-disk backing file is exposed/replaceable
if grep -q 'remoteui/bin/RemoteUI' "$PROC_MOUNTS" 2>/dev/null; then
  umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null
  sleep 1
fi
# 2. check the backing file BEFORE saving it as the stock backup
awk -v tgt="$TGT" '$2=="/" {root=1} $2==tgt {bound=1} END {exit (!root || bound)}' "$PROC_MOUNTS" 2>/dev/null \
  || { echo "UMOUNT_FAIL: cannot confirm bind is gone in $PROC_MOUNTS — ABORT (nothing written)"; exit 1; }
_m=$(file_md5 "$TGT") || { echo "BUILD/STATE MISMATCH cannot verify $TGT — ABORT (nothing written)"; exit 1; }
[ -n "$RUI_MD5_STOCK" ] && [ "$_m" = "$RUI_MD5_STOCK" ] \
  || { echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong build or already-modified; ABORT (nothing written)"; exit 1; }
_b1=$(hu_rb "$TGT" "$FS_OFF1")
_b2=$(hu_rb "$TGT" "$FS_OFF2")
if [ "$_b1" != "$FS_OFF1_ORIG" ] || [ "$_b2" != "$FS_OFF2_ORIG" ]; then
  echo "BACKING_NOT_STOCK (@off1=$_b1 want $FS_OFF1_ORIG, @off2=$_b2 want $FS_OFF2_ORIG) — ABORT (nothing written)"
  exit 1
fi

# 3. capture/verify stock backup + file-caps + SMACK labels (idempotent; atomic)
if [ -e "$ORIG" ] || [ -L "$ORIG" ]; then
  _om=$(file_md5 "$ORIG") || _om=""
  [ "$_om" = "$_m" ] || { echo "BACKUP_CORRUPT: invalid stock backup $ORIG (md5=$_om want=$_m) — ABORT (nothing written)"; exit 1; }
  echo "keeping verified stock backup -> $ORIG (md5=$_om)"
else
  _bak="$ORIG.tmp.$$"
  if ! mkdir -p "$FS_BK_DIR" || ! rm -f "$_bak" || ! cp -p "$TGT" "$_bak" ||
     [ "$(file_md5 "$_bak")" != "$_m" ] || ! mv -f "$_bak" "$ORIG"; then
    rm -f "$_bak" 2>/dev/null
    echo "BACKUP_FAIL $ORIG — ABORT"
    exit 1
  fi
  echo "captured stock backup -> $ORIG (md5=$_m)"
fi

CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p' | tr -d ' \t\r\n')
if [ ! -s "$ORIG_CAPS" ] && [ -n "$CAPV" ]; then
  _ctmp="$ORIG_CAPS.tmp.$$"
  if mkdir -p "$FS_BK_DIR" && rm -f "$_ctmp" && printf '%s\n' "$CAPV" > "$_ctmp" && mv -f "$_ctmp" "$ORIG_CAPS"; then
    echo "captured stock caps -> $ORIG_CAPS"
  else
    rm -f "$_ctmp" 2>/dev/null
    echo "BACKUP_FAIL writing $ORIG_CAPS — ABORT"
    exit 1
  fi
fi

if [ ! -s "$ORIG_SMACK" ]; then
  _stmp="$ORIG_SMACK.tmp.$$"
  mkdir -p "$FS_BK_DIR" || { echo "BACKUP_FAIL cannot create $FS_BK_DIR — ABORT"; exit 1; }
  rm -f "$_stmp"
  _sm_err=0
  for _a in security.SMACK64 security.SMACK64EXEC security.SMACK64MMAP; do
    _v=$(getfattr -n "$_a" "$TGT" 2>/dev/null | sed -n "s/^$_a=//p" | tr -d '"')
    if [ -n "$_v" ]; then
      printf '%s=%s\n' "$_a" "$_v" >> "$_stmp" || _sm_err=1
    fi
  done
  if [ "$_sm_err" -ne 0 ]; then
    rm -f "$_stmp" 2>/dev/null
    echo "BACKUP_FAIL writing $ORIG_SMACK — ABORT"
    exit 1
  fi
  if [ -s "$_stmp" ]; then
    if mv -f "$_stmp" "$ORIG_SMACK"; then
      echo "captured stock smack -> $ORIG_SMACK"
    else
      rm -f "$_stmp" 2>/dev/null
      echo "BACKUP_FAIL mv -f $_stmp $ORIG_SMACK — ABORT"
      exit 1
    fi
  else
    rm -f "$_stmp" 2>/dev/null
  fi
fi

# 4. remount rw (device-explicit) + mandatory verify-writable gate
if [ "$(hu_remount_rw)" != "WRITABLE_OK" ]; then
  echo "NOT_WRITABLE despite remount — ABORT (fallback: boot-rebind)"
  hu_remount_ro
  _is_root_ro || echo "RO_FAIL: / still not ro after NOT_WRITABLE"
  exit 1
fi
echo "root writable; $(grep -E ' / ext4' "$PROC_MOUNTS" 2>/dev/null)"

# 5. copy -> patch -> verify BOTH offsets and full patched MD5 -> apply caps + SMACK
# (xattrs MUST be applied AFTER all writes: Linux cap_inode_killpriv strips security.capability on write(2))
rm -f "$NEW"
if ! cp -p "$TGT" "$NEW"; then
  rm -f "$NEW"
  hu_remount_ro
  _is_root_ro || echo "RO_FAIL: / still not ro after COPY_FAIL"
  echo "COPY_FAIL cp -p $TGT $NEW — ABORT"
  exit 1
fi
hu_patch4 "$NEW" "$FS_OFF1" "$FS_OFF1_B64"
hu_patch4 "$NEW" "$FS_OFF2" "$FS_OFF2_B64"
_nb1=$(hu_rb "$NEW" "$FS_OFF1")
_nb2=$(hu_rb "$NEW" "$FS_OFF2")
_nm=$(file_md5 "$NEW") || _nm=""
if [ "$_nb1" != "$FS_OFF1_NEW" ] || [ "$_nb2" != "$FS_OFF2_NEW" ] || [ "$_nm" != "$RUI_MD5_PATCHED" ]; then
  rm -f "$NEW"
  hu_remount_ro
  _is_root_ro || echo "RO_FAIL: / still not ro after PATCH_FAIL"
  echo "PATCH_FAIL on .new (@off1=$_nb1 @off2=$_nb2 md5=$_nm want=$RUI_MD5_PATCHED) — ABORT"
  exit 1
fi
_fcap=""
if [ -s "$ORIG_CAPS" ]; then
  _fcap=$(head -n 1 "$ORIG_CAPS" 2>/dev/null | tr -d ' \t\r\n')
  _fcap=${_fcap#security.capability=}
fi
[ -z "$_fcap" ] && _fcap="$CAPV"
if [ -n "$_fcap" ]; then
  if ! setfattr -n security.capability -v "$_fcap" "$NEW" 2>/dev/null; then
    rm -f "$NEW"
    hu_remount_ro
    _is_root_ro || echo "RO_FAIL: / still not ro after CAP_FAIL"
    echo "CAP_FAIL setfattr security.capability on $NEW — ABORT"
    exit 1
  fi
fi
_smack_rc=2
if [ -s "$ORIG_SMACK" ]; then
  _smack_rc=0
  _restore_smack_file "$NEW" || _smack_rc=$?
fi
if [ "$_smack_rc" -eq 2 ]; then
  hu_replicate_smack "$TGT" "$NEW" >/dev/null
elif [ "$_smack_rc" -ne 0 ]; then
  rm -f "$NEW"
  hu_remount_ro
  _is_root_ro || echo "RO_FAIL: / still not ro after SMACK_FAIL"
  echo "SMACK_FAIL applying $ORIG_SMACK to $NEW — ABORT"
  exit 1
fi

# 6. atomic swap + immediate remount ro attempt + restart + post-restart ro retry + poll
if ! mv -f "$NEW" "$TGT"; then
  rm -f "$NEW"
  hu_remount_ro
  _is_root_ro || echo "RO_FAIL: / still not ro after SWAP_FAIL"
  echo "SWAP_FAIL mv -f $NEW $TGT — ABORT"
  exit 1
fi
sync
hu_remount_ro
ro_ok=0
if _is_root_ro; then
  ro_ok=1
else
  echo "note: / not yet ro before service restart (old RemoteUI may hold unlinked inode); will retry after restart"
fi
echo "on-disk md5=$(file_md5 "$TGT") (want $RUI_MD5_PATCHED) bytes @off1=$(hu_rb "$TGT" "$FS_OFF1") @off2=$(hu_rb "$TGT" "$FS_OFF2")"

hu_svc_restart remoteui.service
if [ "$ro_ok" -eq 0 ]; then
  hu_remount_ro
  _is_root_ro && ro_ok=1
fi

# poll is-active (slow-starting RemoteUI can still be "activating" at a fixed check -> spurious rollback)
_act=""
i=0
while [ "$i" -lt "$POLL_MAX" ]; do
  _act=$(systemctl is-active remoteui.service 2>&1)
  [ "$_act" = "active" ] && break
  sleep "$POLL_SLEEP"
  i=$((i + 1))
done

# 7. auto-rollback to stock (atomic staged swap + caps + SMACK + ro verify) if not active
if [ "$_act" != "active" ]; then
  echo "ROLLBACK_START: RemoteUI NOT ACTIVE (state=$_act) -> AUTO-ROLLBACK to stock"
  _om=$(file_md5 "$ORIG") || _om=""
  if [ "$_om" != "$RUI_MD5_STOCK" ]; then
    echo "ROLLBACK_FAIL: invalid stock backup $ORIG (md5=$_om want=$RUI_MD5_STOCK)"
    [ "$ro_ok" -eq 1 ] || { hu_remount_ro; _is_root_ro || echo "RO_FAIL: / still not ro"; }
    echo "PERSIST_FAIL (rollback failed)"
    exit 1
  fi
  if [ "$(hu_remount_rw)" != "WRITABLE_OK" ]; then
    echo "ROLLBACK_FAIL: NOT_WRITABLE"
    hu_remount_ro
    _is_root_ro || echo "RO_FAIL: / still not ro after rollback NOT_WRITABLE"
    echo "PERSIST_FAIL (rollback failed)"
    exit 1
  fi
  rm -f "$STAGE"
  if ! cp -p "$ORIG" "$STAGE"; then
    rm -f "$STAGE"
    hu_remount_ro
    _is_root_ro || echo "RO_FAIL: / still not ro"
    echo "ROLLBACK_FAIL: cp -p $ORIG $STAGE failed"
    echo "PERSIST_FAIL (rollback failed)"
    exit 1
  fi
  _sm=$(file_md5 "$STAGE") || _sm=""
  if [ "$_sm" != "$RUI_MD5_STOCK" ]; then
    rm -f "$STAGE"
    hu_remount_ro
    _is_root_ro || echo "RO_FAIL: / still not ro"
    echo "ROLLBACK_FAIL: staged $STAGE md5=$_sm != stock=$RUI_MD5_STOCK"
    echo "PERSIST_FAIL (rollback failed)"
    exit 1
  fi
  _rcap=""
  if [ -s "$ORIG_CAPS" ]; then
    _rcap=$(head -n 1 "$ORIG_CAPS" 2>/dev/null | tr -d ' \t\r\n')
    _rcap=${_rcap#security.capability=}
  fi
  [ -z "$_rcap" ] && _rcap="$CAPV"
  if [ -n "$_rcap" ]; then
    if ! setfattr -n security.capability -v "$_rcap" "$STAGE" 2>/dev/null; then
      rm -f "$STAGE"
      hu_remount_ro
      _is_root_ro || echo "RO_FAIL: / still not ro"
      echo "ROLLBACK_FAIL: CAP_FAIL setfattr security.capability on $STAGE"
      echo "PERSIST_FAIL (rollback failed)"
      exit 1
    fi
  fi
  _smack_rc=2
  if [ -s "$ORIG_SMACK" ]; then
    _smack_rc=0
    _restore_smack_file "$STAGE" || _smack_rc=$?
  fi
  if [ "$_smack_rc" -eq 2 ]; then
    if [ -f "$TGT" ]; then
      hu_replicate_smack "$TGT" "$STAGE" >/dev/null
    else
      hu_replicate_smack "$ORIG" "$STAGE" >/dev/null
    fi
  elif [ "$_smack_rc" -ne 0 ]; then
    rm -f "$STAGE"
    hu_remount_ro
    _is_root_ro || echo "RO_FAIL: / still not ro"
    echo "ROLLBACK_FAIL: SMACK_FAIL applying $ORIG_SMACK to $STAGE"
    echo "PERSIST_FAIL (rollback failed)"
    exit 1
  fi
  if ! mv -f "$STAGE" "$TGT"; then
    rm -f "$STAGE"
    hu_remount_ro
    _is_root_ro || echo "RO_FAIL: / still not ro"
    echo "ROLLBACK_FAIL: SWAP_FAIL mv -f $STAGE $TGT"
    echo "PERSIST_FAIL (rollback failed)"
    exit 1
  fi
  sync
  hu_remount_ro
  rb_ro=0
  _is_root_ro && rb_ro=1
  hu_svc_restart remoteui.service
  if [ "$rb_ro" -eq 0 ]; then
    hu_remount_ro
    _is_root_ro && rb_ro=1
  fi
  [ "$rb_ro" -eq 1 ] || echo "RO_FAIL: / still not ro after rollback!"
  _rb_md5=$(file_md5 "$TGT") || _rb_md5=""
  echo "post-rollback md5=$_rb_md5"
  if [ "$_rb_md5" != "$RUI_MD5_STOCK" ]; then
    echo "ROLLBACK_FAIL: post-rollback md5=$_rb_md5 != stock=$RUI_MD5_STOCK"
    echo "PERSIST_FAIL (rollback failed)"
  else
    echo "PERSIST_FAIL (rolled back to stock)"
  fi
  exit 1
else
  if [ "$ro_ok" -ne 1 ]; then
    hu_remount_ro
    _is_root_ro && ro_ok=1
  fi
  if [ "$ro_ok" -ne 1 ]; then
    echo "RO_FAIL: / did NOT return to ro after persist — check mounts"
    exit 1
  fi
  echo "PERSIST_OK — power-cycle + reconnect CarPlay to confirm it survives the reboot."
  exit 0
fi
