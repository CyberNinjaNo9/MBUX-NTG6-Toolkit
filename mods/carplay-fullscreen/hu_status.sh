#!/bin/sh
# hu_status.sh — READ-ONLY fullscreen state. (prepended with hu-lib.sh + constants header)
echo "profile           : $PROFILE"
echo "ini PhysicalWidth : $(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null)   (stock=$CP_PHYSW_STOCK full=$CP_PHYSW_FULL)"
echo "ini Width/Height  : $(grep -E '^Width=|^Height=' "$CP_INI" 2>/dev/null | tr '\n' ' ')  (full_width=${CP_WIDTH_FULL:-unchanged})"
echo "on-disk RemoteUI  : md5=$(md5sum "$RUI" 2>/dev/null | cut -d' ' -f1)  (stock=$RUI_MD5_STOCK patched=$RUI_MD5_PATCHED)"
echo "selector bytes    : @off1=$(hu_rb "$RUI" "$FS_OFF1") @off2=$(hu_rb "$RUI" "$FS_OFF2")  (stock $FS_OFF1_ORIG/$FS_OFF2_ORIG  patched $FS_OFF1_NEW/$FS_OFF2_NEW)"
echo "bind overlay      : $(grep -i 'remoteui/bin/RemoteUI' /proc/mounts 2>/dev/null || echo none)"
echo "RemoteUI service  : is-active=$(systemctl is-active remoteui.service 2>&1) exe=$(readlink /proc/$(pidof RemoteUI 2>/dev/null)/exe 2>/dev/null)"
echo "root mount        : $(grep -E ' / ext4' /proc/mounts)"
echo "backups           : $(ls -la "$RUI_ORIG" "$CP_INI_BAK" 2>&1 | tr '\n' ';')"
