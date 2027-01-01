#!/bin/sh
# hu_ini.sh — lever A: update aap39.ini / aap36.ini on writable /var with tsWidth=1920, tsHeight=720,
# displayWidth=1920, displayHeight=720, and [ScreenInfo1080] (1920x1080 cropped via verticalMargin=360,
# pixelAspectRatio=1.0). Inode-safe writes (preserves remoteui:ui owner/mode/SMACK); backs up first.
backup_aa_ini() {
  src="$1"; bak="$2"
  if [ -e "$bak" ] || [ -L "$bak" ]; then
    [ -f "$bak" ] && [ ! -L "$bak" ] || { echo "invalid backup $bak — refusing"; return 1; }
    echo "keeping existing backup -> $bak (md5 $(md5sum "$bak" | cut -d' ' -f1))"
    return 0
  fi
  mkdir -p "$FS_BK_DIR" || return 1
  tmp_bak="$bak.tmp.$$"; rm -f "$tmp_bak" || return 1
  src_md5=$(md5sum "$src" | cut -d' ' -f1)
  if [ -n "$src_md5" ] && cp -p "$src" "$tmp_bak" &&
     [ "$(md5sum "$tmp_bak" | cut -d' ' -f1)" = "$src_md5" ] &&
     mv -f "$tmp_bak" "$bak"; then
    echo "backed up $src -> $bak (md5 $src_md5)"; return 0
  fi
  rm -f "$tmp_bak"; return 1
}

changed=0
found=0
for name in $AA_INI_FILES; do
  f="$AA_INI_DIR/$name"
  [ -f "$f" ] || continue
  found=1
  bak="$FS_BK_DIR/$name.bak"
  if ! backup_aa_ini "$f" "$bak"; then
    echo "INI_FAIL (backup $f) — aborting"; exit 0
  fi

  tmp="/tmp/aa_ini_${name}.$$.new"
  rm -f "$tmp"
  awk '
    /^\[/ { sec = $0 }
    sec == "[TouchScreenInfo]" && /^tsWidth=/       { print "tsWidth=1920"; next }
    sec == "[TouchScreenInfo]" && /^tsHeight=/      { print "tsHeight=720"; next }
    sec == "[DisplayInfo]"     && /^displayWidth=/  { print "displayWidth=1920"; next }
    sec == "[DisplayInfo]"     && /^displayHeight=/ { print "displayHeight=720"; next }
    { print }
  ' "$f" > "$tmp" || { echo "INI_FAIL (awk $f)"; rm -f "$tmp"; exit 0; }

  if ! grep -q '^\[ScreenInfo1080\]' "$tmp"; then
    cat >> "$tmp" <<EOF

[ScreenInfo1080]
screenWidth=1920
screenHeight=720
stopClipping=false
fpsMax=60
density=$AA_DENSITY
actualDensity=$AA_ACTUAL_DENSITY
decoderAdditionalDepth=0
pixelAspectRatio=1.0
horizontalMargin=0
verticalMargin=360
EOF
  fi

  if ! grep -q '^\[ScreenInfo1080\]' "$tmp" ||
     ! grep -qxF 'tsWidth=1920' "$tmp" ||
     ! grep -qxF 'displayWidth=1920' "$tmp"; then
    echo "INI_FAIL (sanity check $f)"; rm -f "$tmp"; exit 0
  fi

  old_md5=$(md5sum "$f" | cut -d' ' -f1)
  new_md5=$(md5sum "$tmp" | cut -d' ' -f1)
  if [ "$old_md5" = "$new_md5" ]; then
    echo "$name: INI_ALREADY_OK"
  else
    if cat "$tmp" > "$f"; then
      echo "$name: INI_OK (inode-safe write, kept owner/mode)"
      changed=1
    else
      echo "INI_FAIL (write $f) — restore from $bak"; rm -f "$tmp"; exit 0
    fi
  fi
  rm -f "$tmp"
done

if [ "$found" = 0 ]; then
  echo "INI_FAIL (no $AA_INI_FILES found in $AA_INI_DIR)"; exit 0
fi
if [ "$changed" = 1 ]; then
  hu_svc_restart remoteui.service
else
  echo "skipped remoteui restart"
fi
