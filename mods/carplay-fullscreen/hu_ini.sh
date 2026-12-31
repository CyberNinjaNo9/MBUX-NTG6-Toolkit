#!/bin/sh
# hu_ini.sh — lever A: carplay25.ini PhysicalWidth 195->288 (keep PhysicalHeight=108). Inode-safe, backup first.
stock_backup() {
  [ -f "$CP_INI_BAK" ] && [ ! -L "$CP_INI_BAK" ] &&
    [ "$(grep '^PhysicalWidth=' "$CP_INI_BAK")" = "PhysicalWidth=$CP_PHYSW_STOCK" ]
}
backup_ini() {
  if [ -e "$CP_INI_BAK" ] || [ -L "$CP_INI_BAK" ]; then
    stock_backup || { echo "invalid backup $CP_INI_BAK (expected regular file with PhysicalWidth=$CP_PHYSW_STOCK) — refusing to overwrite"; return 1; }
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
cur=$(grep '^PhysicalWidth=' "$CP_INI")
echo "current: $cur"
changed=0
if [ "$cur" = "PhysicalWidth=$CP_PHYSW_FULL" ]; then
  echo "INI_ALREADY_$CP_PHYSW_FULL"
  stock_backup || echo "WARN: $CP_INI_BAK missing or invalid (expected PhysicalWidth=$CP_PHYSW_STOCK)"
elif [ "$cur" != "PhysicalWidth=$CP_PHYSW_STOCK" ]; then echo "INI_FAIL (unexpected PhysicalWidth) — not written"
elif ! backup_ini; then echo "INI_FAIL (backup) — not written"
else
  if awk -v s="^PhysicalWidth=$CP_PHYSW_STOCK\$" -v n="PhysicalWidth=$CP_PHYSW_FULL" '$0 ~ s {print n; next} {print}' "$CP_INI" > /tmp/cp9.new &&
     grep -q "^PhysicalWidth=$CP_PHYSW_FULL\$" /tmp/cp9.new && [ "$(wc -l <"$CP_INI")" = "$(wc -l < /tmp/cp9.new)" ]; then
    if cat /tmp/cp9.new > "$CP_INI"; then echo "INI_OK (inode-safe write, kept owner/mode)"; changed=1
    else echo "INI_FAIL (write) — check $CP_INI (backup at $CP_INI_BAK)"; fi
  else echo "INI_FAIL (sanity) — not written"; fi
  rm -f /tmp/cp9.new
fi
# only bounce the service if something actually changed
if [ "$changed" = 1 ]; then hu_svc_restart remoteui.service; else echo "skipped remoteui restart"; fi
echo "now: $(grep '^PhysicalWidth=' "$CP_INI")  ($(grep -E '^Width=|^Height=' "$CP_INI"|tr '\n' ' '))"
