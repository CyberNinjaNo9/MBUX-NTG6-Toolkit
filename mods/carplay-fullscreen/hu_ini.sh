#!/bin/sh
# hu_ini.sh — lever A: carplay25.ini PhysicalWidth (and Width=1920 when CP_WIDTH_FULL is set, e.g. GLC).
# Keeps PhysicalHeight unchanged (height-keyed regen sentinel). Inode-safe, backup first.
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

cur_pw=$(grep '^PhysicalWidth=' "$CP_INI")
cur_w=$(grep '^Width=' "$CP_INI")
echo "current: $cur_pw  $cur_w"
need_pw=0
need_w=0
if [ "$cur_pw" = "PhysicalWidth=$CP_PHYSW_STOCK" ]; then
  need_pw=1
elif [ "$cur_pw" != "PhysicalWidth=$CP_PHYSW_FULL" ]; then
  echo "INI_FAIL (unexpected PhysicalWidth: '$cur_pw', want '$CP_PHYSW_STOCK' or '$CP_PHYSW_FULL') — not written"
  exit 0
fi
if [ -n "$CP_WIDTH_FULL" ]; then
  if [ "$cur_w" = "Width=$CP_WIDTH_STOCK" ]; then
    need_w=1
  elif [ "$cur_w" != "Width=$CP_WIDTH_FULL" ]; then
    echo "INI_FAIL (unexpected Width: '$cur_w', want '$CP_WIDTH_STOCK' or '$CP_WIDTH_FULL') — not written"
    exit 0
  fi
fi

changed=0
if [ "$need_pw" = 0 ] && [ "$need_w" = 0 ]; then
  echo "INI_ALREADY_$CP_PHYSW_FULL"
  stock_backup || echo "WARN: $CP_INI_BAK missing or invalid (expected PhysicalWidth=$CP_PHYSW_STOCK)"
elif ! backup_ini; then
  echo "INI_FAIL (backup) — not written"
else
  tmp_new="/tmp/cp_ini.$$.new"
  rm -f "$tmp_new"
  awk \
    -v pw_old="PhysicalWidth=$CP_PHYSW_STOCK" \
    -v pw_new="PhysicalWidth=$CP_PHYSW_FULL" \
    -v w_old="Width=$CP_WIDTH_STOCK" \
    -v w_new="Width=$CP_WIDTH_FULL" \
    -v do_w="$need_w" \
    '
    $0 == pw_old { print pw_new; next }
    do_w == 1 && $0 == w_old { print w_new; next }
    { print }
    ' "$CP_INI" > "$tmp_new"
  ok=1
  grep -qxF "PhysicalWidth=$CP_PHYSW_FULL" "$tmp_new" || ok=0
  if [ -n "$CP_WIDTH_FULL" ]; then grep -qxF "Width=$CP_WIDTH_FULL" "$tmp_new" || ok=0; fi
  [ "$(wc -l <"$CP_INI")" = "$(wc -l <"$tmp_new")" ] || ok=0
  if [ "$ok" = 1 ]; then
    if cat "$tmp_new" > "$CP_INI"; then
      echo "INI_OK (inode-safe write, kept owner/mode)"; changed=1
    else
      echo "INI_FAIL (write) — check $CP_INI (backup at $CP_INI_BAK)"
    fi
  else
    echo "INI_FAIL (sanity) — not written"
  fi
  rm -f "$tmp_new"
fi
# only bounce the service if something actually changed
if [ "$changed" = 1 ]; then hu_svc_restart remoteui.service; else echo "skipped remoteui restart"; fi
echo "now: $(grep '^PhysicalWidth=' "$CP_INI")  ($(grep -E '^Width=|^Height=' "$CP_INI"|tr '\n' ' '))"
