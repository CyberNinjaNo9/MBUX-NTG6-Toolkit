#!/bin/sh
# hu_status.sh — READ-ONLY Android Auto fullscreen state.
echo "profile           : $PROFILE"
echo "on-disk RemoteUI  : md5=$(md5sum "$RUI" 2>/dev/null | cut -d' ' -f1)  (stock=$RUI_MD5_STOCK carplay=$RUI_MD5_CARPLAY combined=${RUI_MD5_COMBINED:-n/a})"
printf "AA patch sites    :"
for spec in $AA_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"
  orig="${rest%%:*}"; rest="${rest#*:}"
  new="${rest%%:*}"
  cur=$(hu_rb "$RUI" "$off")
  st="OTHER"
  [ "$cur" = "$orig" ] && st="stock"
  [ "$cur" = "$new" ] && st="patched"
  printf " @%s=%s(%s)" "$off" "$cur" "$st"
done
echo ""
echo "bind overlay      : $(grep -i 'remoteui/bin/RemoteUI' /proc/mounts 2>/dev/null || echo none)"
echo "RemoteUI service  : is-active=$(systemctl is-active remoteui.service 2>&1) exe=$(readlink /proc/$(pidof RemoteUI 2>/dev/null)/exe 2>/dev/null)"
echo "root mount        : $(grep -E ' / ext4' /proc/mounts)"
for name in $AA_INI_FILES; do
  f="$AA_INI_DIR/$name"
  if [ -f "$f" ]; then
    has1080=$(grep -q '^\[ScreenInfo1080\]' "$f" && echo yes || echo no)
    vals=$(grep -E '^(tsWidth|tsHeight|displayWidth|displayHeight)=' "$f" | tr '\n' ' ')
    echo "ini $name     : ScreenInfo1080=$has1080  $vals"
  else
    echo "ini $name     : missing"
  fi
done
echo "backups           : $(ls -la "$RUI_ORIG" "$RUI_PRE_AA" "$FS_BK_DIR"/aap*.ini.bak 2>&1 | tr '\n' ';')"
