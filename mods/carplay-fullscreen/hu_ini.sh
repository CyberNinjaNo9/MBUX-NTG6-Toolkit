#!/bin/sh
# hu_ini.sh — lever A: carplay25.ini PhysicalWidth 195->288 (keep PhysicalHeight=108). Inode-safe, backup first.
mkdir -p "$FS_BK_DIR"
cp -p "$CP_INI" "$CP_INI_BAK" && echo "backed up ini -> $CP_INI_BAK (md5 $(md5sum "$CP_INI_BAK"|cut -d' ' -f1))"
cur=$(grep '^PhysicalWidth=' "$CP_INI")
echo "current: $cur"
fail=0
if [ "$cur" = "PhysicalWidth=$CP_PHYSW_FULL" ]; then echo "INI_ALREADY_$CP_PHYSW_FULL"; else
  awk -v s="^PhysicalWidth=$CP_PHYSW_STOCK\$" -v n="PhysicalWidth=$CP_PHYSW_FULL" '$0 ~ s {print n; next} {print}' "$CP_INI" > /tmp/cp9.new
  if grep -q "^PhysicalWidth=$CP_PHYSW_FULL\$" /tmp/cp9.new && [ "$(wc -l <"$CP_INI")" = "$(wc -l < /tmp/cp9.new)" ]; then
    cat /tmp/cp9.new > "$CP_INI"; echo "INI_OK (inode-safe write, kept owner/mode)"
  else echo "INI_FAIL (sanity) — not written"; fail=1; fi
  rm -f /tmp/cp9.new
fi
# only bounce the service if something actually changed
if [ "$fail" = 0 ]; then hu_svc_restart remoteui.service; else echo "INI_FAIL — skipped remoteui restart (nothing changed)"; fi
echo "now: $(grep '^PhysicalWidth=' "$CP_INI")  ($(grep -E '^Width=|^Height=' "$CP_INI"|tr '\n' ' '))"
