#!/bin/sh
# hu_revert.sh — undo fullscreen: drop bind overlay, restore on-disk RemoteUI.orig (if patched), restore ini.
TGT="$RUI"
STAGE="$TGT.restore"
ORIG_CAPS="${RUI_ORIG_CAPS:-$RUI_ORIG.caps}"
ORIG_SMACK="${RUI_ORIG_SMACK:-$RUI_ORIG.smack}"
TMP_PATCHED="${TMP_PATCHED:-/tmp/RemoteUI.patched}"
TMP_INI_REV="${TMP_INI_REV:-/tmp/cp9_rev.$$.tmp}"
CP_PHYSH_STOCK="${CP_PHYSH_STOCK:-108}"
PROC_MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
fail=0
need_ro_check=0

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

echo "-- bind overlay --"
bind_stuck=0
if grep -q 'remoteui/bin/RemoteUI' "$PROC_MOUNTS" 2>/dev/null; then
  umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null
  sleep 1
  if grep -q 'remoteui/bin/RemoteUI' "$PROC_MOUNTS" 2>/dev/null; then
    echo "UMOUNT_FAIL: bind overlay still mounted in $PROC_MOUNTS"
    fail=1
    bind_stuck=1
  else
    echo "umounted bind"
  fi
else
  echo "no bind"
fi
if [ "$bind_stuck" -eq 0 ]; then
  rm -f "$TMP_PATCHED"
fi

echo "-- on-disk RemoteUI --"
if [ "$bind_stuck" -eq 1 ]; then
  echo "REVERT_FAIL: skipping on-disk restore because bind overlay is still mounted"
else
  _m=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1)
  if [ -n "$RUI_MD5_STOCK" ] && [ "$_m" = "$RUI_MD5_STOCK" ]; then
    echo "already stock (md5=$_m)"
  elif [ -f "$RUI_ORIG" ] && [ ! -L "$RUI_ORIG" ]; then
    _om=$(md5sum "$RUI_ORIG" 2>/dev/null | cut -d' ' -f1)
    if [ "$_om" != "$RUI_MD5_STOCK" ]; then
      echo "REVERT_FAIL: $RUI_ORIG md5=$_om != stock=$RUI_MD5_STOCK"
      fail=1
    else
      CAPV=""
      if [ -s "$ORIG_CAPS" ]; then
        CAPV=$(head -n 1 "$ORIG_CAPS" 2>/dev/null | tr -d ' \t\r\n')
        CAPV=${CAPV#security.capability=}
      fi
      [ -z "$CAPV" ] && CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p' | tr -d ' \t\r\n')
      if [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
        need_ro_check=1
        step_ok=1
        rm -f "$STAGE"
        if ! cp -p "$RUI_ORIG" "$STAGE"; then
          echo "COPY_FAIL cp -p $RUI_ORIG $STAGE"
          step_ok=0
        fi
        if [ "$step_ok" -eq 1 ]; then
          _sm=$(md5sum "$STAGE" 2>/dev/null | cut -d' ' -f1)
          if [ "$_sm" != "$RUI_MD5_STOCK" ]; then
            echo "COPY_FAIL staged $STAGE md5=$_sm != stock=$RUI_MD5_STOCK"
            step_ok=0
          fi
        fi
        if [ "$step_ok" -eq 1 ] && [ -n "$CAPV" ]; then
          if ! setfattr -n security.capability -v "$CAPV" "$STAGE" 2>/dev/null; then
            echo "CAP_FAIL setfattr security.capability on $STAGE"
            step_ok=0
          fi
        fi
        if [ "$step_ok" -eq 1 ]; then
          _smack_rc=2
          if [ -s "$ORIG_SMACK" ]; then
            _smack_rc=0
            _restore_smack_file "$STAGE" || _smack_rc=$?
          fi
          if [ "$_smack_rc" -eq 2 ]; then
            hu_replicate_smack "$TGT" "$STAGE" >/dev/null
          elif [ "$_smack_rc" -ne 0 ]; then
            echo "SMACK_FAIL applying $ORIG_SMACK to $STAGE"
            step_ok=0
          fi
        fi
        if [ "$step_ok" -eq 1 ]; then
          if ! mv -f "$STAGE" "$TGT"; then
            echo "SWAP_FAIL mv -f $STAGE $TGT"
            step_ok=0
          fi
        fi
        if [ "$step_ok" -ne 1 ]; then
          rm -f "$STAGE"
          fail=1
        fi
        sync
        hu_remount_ro
        if _is_root_ro; then
          need_ro_check=0
        fi
        if [ "$step_ok" -eq 1 ]; then
          _fm=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1)
          if [ "$_fm" = "$RUI_MD5_STOCK" ]; then
            echo "restored RemoteUI.orig (md5=$_fm)"
          else
            echo "REVERT_FAIL: post-restore md5=$_fm != stock=$RUI_MD5_STOCK"
            fail=1
          fi
        fi
      else
        echo "NOT_WRITABLE — cannot restore on-disk"
        hu_remount_ro
        _is_root_ro || echo "RO_FAIL: / still not ro"
        fail=1
      fi
    fi
  else
    echo "REVERT_FAIL: patched (md5=$_m) but NO $RUI_ORIG backup — cannot restore on-disk!"
    fail=1
  fi
fi

echo "-- ini --"
if [ -e "$CP_INI_BAK" ] || [ -L "$CP_INI_BAK" ]; then
  if [ -L "$CP_INI_BAK" ] || [ ! -f "$CP_INI_BAK" ] || [ ! -s "$CP_INI_BAK" ]; then
    echo "INI_RESTORE_FAIL: invalid backup $CP_INI_BAK (expected non-empty regular file)"
    fail=1
  elif [ "$(grep '^PhysicalWidth=' "$CP_INI_BAK" 2>/dev/null)" != "PhysicalWidth=$CP_PHYSW_STOCK" ] ||
       [ "$(grep '^PhysicalHeight=' "$CP_INI_BAK" 2>/dev/null)" != "PhysicalHeight=$CP_PHYSH_STOCK" ]; then
    echo "INI_RESTORE_FAIL: $CP_INI_BAK does not contain stock PhysicalWidth=$CP_PHYSW_STOCK and PhysicalHeight=$CP_PHYSH_STOCK"
    fail=1
  else
    _bak_md5=$(md5sum "$CP_INI_BAK" 2>/dev/null | cut -d' ' -f1)
    rm -f "$TMP_INI_REV"
    if [ -n "$_bak_md5" ] && cp "$CP_INI_BAK" "$TMP_INI_REV" &&
       [ "$(md5sum "$TMP_INI_REV" 2>/dev/null | cut -d' ' -f1)" = "$_bak_md5" ] &&
       cat "$TMP_INI_REV" > "$CP_INI" &&
       [ "$(md5sum "$CP_INI" 2>/dev/null | cut -d' ' -f1)" = "$_bak_md5" ] &&
       [ "$(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null)" = "PhysicalWidth=$CP_PHYSW_STOCK" ] &&
       [ "$(grep '^PhysicalHeight=' "$CP_INI" 2>/dev/null)" = "PhysicalHeight=$CP_PHYSH_STOCK" ]; then
      echo "restored ini (PhysicalWidth now $(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null))"
    else
      echo "INI_RESTORE_FAIL writing/verifying $CP_INI from $CP_INI_BAK"
      fail=1
    fi
    rm -f "$TMP_INI_REV"
  fi
elif grep -Fqx "PhysicalWidth=$CP_PHYSW_FULL" "$CP_INI" 2>/dev/null; then
  echo "REVERT_FAIL: ini still PhysicalWidth=$CP_PHYSW_FULL but no $CP_INI_BAK backup"
  fail=1
else
  echo "no ini backup (ini not modified)"
fi

hu_svc_restart remoteui.service
if [ "$need_ro_check" -eq 1 ]; then
  hu_remount_ro
  if _is_root_ro; then
    need_ro_check=0
  else
    echo "RO_FAIL: / did NOT return to ro after revert!"
    fail=1
  fi
fi

echo "final: md5=$(md5sum "$TGT" 2>/dev/null | cut -d' ' -f1) ini=$(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null)"
if [ "$fail" -eq 0 ]; then
  echo "REVERT_OK"
  exit 0
else
  echo "REVERT_FAIL"
  exit 1
fi
