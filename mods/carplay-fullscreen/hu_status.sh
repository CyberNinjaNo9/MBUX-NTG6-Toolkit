#!/bin/sh
# hu_status.sh — READ-ONLY fullscreen state. (prepended with hu-lib.sh + constants header)
PROC_MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
ORIG_CAPS="${RUI_ORIG_CAPS:-$RUI_ORIG.caps}"
ORIG_SMACK="${RUI_ORIG_SMACK:-$RUI_ORIG.smack}"
_pid=$(pidof RemoteUI 2>/dev/null | awk 'NF{print $1; exit}')
_exe=""
[ -n "$_pid" ] && _exe=$(readlink "/proc/$_pid/exe" 2>/dev/null)
echo "ini PhysicalWidth : $(grep '^PhysicalWidth=' "$CP_INI" 2>/dev/null)   (stock=$CP_PHYSW_STOCK full=$CP_PHYSW_FULL)"
echo "ini PhysicalHeight: $(grep '^PhysicalHeight=' "$CP_INI" 2>/dev/null)   (stock=${CP_PHYSH_STOCK:-108})"
echo "ini Width/Height  : $(grep -E '^Width=|^Height=' "$CP_INI" 2>/dev/null | tr '\n' ' ')"
echo "on-disk RemoteUI  : md5=$(md5sum "$RUI" 2>/dev/null | cut -d' ' -f1)  (stock=$RUI_MD5_STOCK patched=$RUI_MD5_PATCHED)"
echo "selector bytes    : @off1=$(hu_rb "$RUI" "$FS_OFF1") @off2=$(hu_rb "$RUI" "$FS_OFF2")  (stock $FS_OFF1_ORIG/$FS_OFF2_ORIG  patched $FS_OFF1_NEW/$FS_OFF2_NEW)"
echo "bind overlay      : $(grep -i 'remoteui/bin/RemoteUI' "$PROC_MOUNTS" 2>/dev/null || echo none)"
echo "RemoteUI service  : is-active=$(systemctl is-active remoteui.service 2>&1) pid=${_pid:-none} exe=$_exe"
echo "root mount        : $(grep -E ' / ext4' "$PROC_MOUNTS" 2>/dev/null)"
echo "backups           : $(ls -la "$RUI_ORIG" "$ORIG_CAPS" "$ORIG_SMACK" "$CP_INI_BAK" 2>&1 | tr '\n' ';')"
