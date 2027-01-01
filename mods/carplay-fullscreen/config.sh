#!/bin/bash
# config.sh — constants for the CarPlay-fullscreen mod ONLY. Sourced by fullscreen.sh.
# Pulls in the shared toolkit config (network + artifact dir) from setup/config.sh, then adds the
# fullscreen-specific offsets/bytes/md5s/paths that are meaningful only to this mod.
#
# Select panel profile via PROFILE env var (default: gle):
#   PROFILE=gle  (or enum2) — 12.3" DisplayType enum 2 (1280x708 -> 1920x720, PhysicalWidth 195->288)
#   PROFILE=glc  (or enum1) — 10.25" DisplayType enum 1, e.g. 2020 GLC X253 (1280x720 -> 1920x720,
#                             PhysicalWidth 162.53->243.73, Width 1280->1920 for full-width touch)
MODDIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"            # mods/carplay-fullscreen/
TKIT="${TKIT:-$(cd "$MODDIR/../.." && pwd)}"                          # toolkit root
. "$TKIT/setup/config.sh"

# ====================== CarPlay FULLSCREEN (field-proven) ======================
# Two independent levers, BOTH required (window + stream aspect must match = 2.667):
RUI=/opt/remoteui/bin/RemoteUI                                   # the window-selector ELF (on RO /opt)
RUI_BUILDID=54eb50bdcd49c540acad2bd6c82ed3408bfbd548             # offsets valid ONLY for this build
RUI_MD5_STOCK=efd5f66e5bafeb7ea4584ec49bf74769                  # stock on-disk md5
# the ini (stream aspect + touch width) lever, on writable /var:
CP_INI=/var/opt/remoteui/configuration/CarPlay/carplay25.ini
# backups (on HU /var, survive reboot) — revert sources:
FS_BK_DIR=/var/opt/swmp/mbtk/fs
RUI_ORIG=$FS_BK_DIR/RemoteUI.orig
CP_INI_BAK=$FS_BK_DIR/carplay25.ini.bak

PROFILE="${PROFILE:-gle}"
case "$PROFILE" in
  gle|enum2)
    PROFILE=gle
    RUI_MD5_PATCHED=534dee2294d59de5904203cda9c323cd             # md5 after the 2-literal window patch
    # selector literals (FILE offsets; MOVZ W1 immediates):
    FS_OFF1=4594612          # 0x461bb4  width  : 01a08052 (1280) -> 01f08052 (1920)   b64 new: AfCAUg==
    FS_OFF2=4594620          # 0x461bbc  height : 81588052 (708)  -> 015a8052 (720)    b64 new: AVqAUg==
    FS_OFF1_ORIG=01a08052; FS_OFF1_NEW=01f08052; FS_OFF1_B64=AfCAUg==
    FS_OFF2_ORIG=81588052; FS_OFF2_NEW=015a8052; FS_OFF2_B64=AVqAUg==
    CP_PHYSW_STOCK=195; CP_PHYSW_FULL=288   # PhysicalWidth 195->288 (KEEP PhysicalHeight=108 = regen sentinel)
    CP_WIDTH_STOCK=1280; CP_WIDTH_FULL=""   # unchanged on GLE
    ;;
  glc|enum1)
    PROFILE=glc
    RUI_MD5_PATCHED=95ef4a4d58ec520259fc29b82fc08f46             # md5 after enum-1 width patch
    # selector literals (FILE offsets; MOVZ W1 immediates):
    FS_OFF1=4594580          # 0x461b94  width  : 01a08052 (1280) -> 01f08052 (1920)   b64 new: AfCAUg==
    FS_OFF2=4594588          # 0x461b9c  height : 015a8052 (720)  -> 015a8052 (720, unchanged)
    FS_OFF1_ORIG=01a08052; FS_OFF1_NEW=01f08052; FS_OFF1_B64=AfCAUg==
    FS_OFF2_ORIG=015a8052; FS_OFF2_NEW=015a8052; FS_OFF2_B64=AVqAUg==
    CP_PHYSW_STOCK=162.53; CP_PHYSW_FULL=243.73  # PhysicalWidth 162.53->243.73 (KEEP PhysicalHeight=91.4)
    CP_WIDTH_STOCK=1280; CP_WIDTH_FULL=1920      # Width 1280->1920 fixes full-width touch on GLC
    ;;
  *)
    echo "config.sh: unknown PROFILE='$PROFILE' (expected gle|enum2 or glc|enum1)" >&2
    return 2 2>/dev/null || exit 2
    ;;
esac
