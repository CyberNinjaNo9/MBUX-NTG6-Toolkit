#!/bin/sh
# hu_ini.sh — lever A: carplay25.ini PhysicalWidth 195->288 (keep PhysicalHeight=108). Inode-safe, backup first.
CP_PHYSH_STOCK="${CP_PHYSH_STOCK:-108}"
TMP_INI="${TMP_INI:-/tmp/cp9.$$.new}"

stock_backup() {
  [ -f "$CP_INI_BAK" ] && [ ! -L "$CP_INI_BAK" ] &&
    [ "$(grep '^PhysicalWidth=' "$CP_INI_BAK" 2>/dev/null)" = "PhysicalWidth=$CP_PHYSW_STOCK" ] &&
    [ "$(grep '^PhysicalHeight=' "$CP_INI_BAK" 2>/dev/null)" = "PhysicalHeight=$CP_PHYSH_STOCK" ]
}
backup_ini() {
  if [ -e "$CP_INI_BAK" ] || [ -L "$CP_INI_BAK" ]; then
    stock_backup || { echo "invalid backup $CP_INI_BAK (expected regular file with PhysicalWidth=$CP_PHYSW_STOCK and PhysicalHeight=$CP_PHYSH_STOCK) — refusing to overwrite"; return 1; }
    echo "keeping existing ini backup -> $CP_INI_BAK (md5 $(md5sum "$CP_INI_BAK" | cut -d' ' -f1))"; return 0
  fi
  mkdir -p "$FS_BK_DIR" || return 1
  tmp_bak="$CP_INI_BAK.tmp.$$"; rm -f "$tmp_bak" || return 1
  src_md5=$(md5sum "$CP_INI" | cut -d' ' -f1)
  if [ -n "$src_md5" ] && cp -p "$CP_INI" "$tmp_bak" &&
     [ "$(md5sum "$tmp_bak" | cut -d' ' -f1)" = "$src_md5" ] &&
     mv -f "$tmp_bak" "$CP_INI_BAK"; then
    echo "backed up ini -> $CP_INI_BAK (md5 $src_md5)"; return 0
  fi
  rm -f "$tmp_bak"; return 1
}

if [ ! -f "$CP_INI" ]; then
  echo "INI_FAIL (missing $CP_INI) — ABORT"
  exit 1
fi

cur=$(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null)
cur_h=$(grep '^PhysicalHeight=' "$CP_INI" 2>/dev/null)
echo "current: $cur $cur_h"

if [ "$cur_h" != "PhysicalHeight=$CP_PHYSH_STOCK" ]; then
  echo "INI_FAIL (PhysicalHeight mismatch: got '$cur_h', want 'PhysicalHeight=$CP_PHYSH_STOCK') — ABORT (nothing written)"
  exit 1
fi

changed=0
fail=0
if [ "$cur" = "PhysicalWidth=$CP_PHYSW_FULL" ]; then
  echo "INI_ALREADY_$CP_PHYSW_FULL"
  stock_backup || echo "WARN: $CP_INI_BAK missing or invalid (expected PhysicalWidth=$CP_PHYSW_STOCK, PhysicalHeight=$CP_PHYSH_STOCK)"
elif [ "$cur" != "PhysicalWidth=$CP_PHYSW_STOCK" ]; then
  echo "INI_FAIL (unexpected PhysicalWidth: got '$cur', want 'PhysicalWidth=$CP_PHYSW_STOCK') — not written; ABORT"
  fail=1
elif ! backup_ini; then
  echo "INI_FAIL (backup) — not written; ABORT"
  fail=1
else
  rm -f "$TMP_INI"
  if awk -v old="PhysicalWidth=$CP_PHYSW_STOCK" -v new="PhysicalWidth=$CP_PHYSW_FULL" '$0 == old {print new; next} {print}' "$CP_INI" > "$TMP_INI" &&
     grep -Fqx "PhysicalWidth=$CP_PHYSW_FULL" "$TMP_INI" &&
     grep -Fqx "PhysicalHeight=$CP_PHYSH_STOCK" "$TMP_INI" &&
     [ "$(wc -l < "$CP_INI" | tr -d ' \t')" = "$(wc -l < "$TMP_INI" | tr -d ' \t')" ]; then
    if cat "$TMP_INI" > "$CP_INI"; then
      echo "INI_OK (inode-safe write, kept owner/mode)"
      changed=1
    else
      echo "INI_FAIL (write) — check $CP_INI (backup at $CP_INI_BAK); ABORT"
      fail=1
    fi
  else
    echo "INI_FAIL (sanity) — not written; ABORT"
    fail=1
  fi
  rm -f "$TMP_INI"
fi

# only bounce the service if something actually changed
if [ "$changed" = 1 ]; then hu_svc_restart remoteui.service; else echo "skipped remoteui restart"; fi
echo "now: $(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null) $(grep '^PhysicalHeight=' "$CP_INI" 2>/dev/null)  ($(grep -E '^Width=|^Height=' "$CP_INI" 2>/dev/null | tr '\n' ' '))"
exit "$fail"
