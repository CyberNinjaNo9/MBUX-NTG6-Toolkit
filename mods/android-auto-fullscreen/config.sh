#!/bin/bash
# config.sh — constants for the Android Auto fullscreen mod. Sourced by aa-fullscreen.sh.
#
# Native 1920x720 square-pixel fullscreen via libconn_aap.so's built-in [ScreenInfo1080]
# (1920x1080 cropped vertically by verticalMargin=360 -> 1920x720 Cinemo EGLStream surface)
# paired with RemoteUI stream-config, CVideoResolutionManager, and CConfigModifier patches.
#
# Select panel profile via PROFILE env var (default: glc):
#   PROFILE=glc  (or enum1) — 10.25" DisplayType enum 1, 2020 GLC X253 (FIELD-VERIFIED & cold-boot tested)
#   PROFILE=gle  (or enum2) — 12.3"  DisplayType enum 2, GLE (disassembly-verified; test via bind-mount first)
MODDIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"            # mods/android-auto-fullscreen/
TKIT="${TKIT:-$(cd "$MODDIR/../.." && pwd)}"                          # toolkit root
. "$TKIT/setup/config.sh"

RUI=/opt/remoteui/bin/RemoteUI                                   # ELF on RO /opt
RUI_BUILDID=54eb50bdcd49c540acad2bd6c82ed3408bfbd548             # offsets valid ONLY for this build
RUI_MD5_STOCK=efd5f66e5bafeb7ea4584ec49bf74769                  # stock on-disk md5

# Android Auto ini files on writable /var
AA_INI_DIR=/var/opt/remoteui/configuration/AndroidAuto
AA_INI_FILES="aap39.ini aap36.ini"
AA_DENSITY="${AA_DENSITY:-240}"
AA_ACTUAL_DENSITY="${AA_ACTUAL_DENSITY:-200}"

# Backups on HU /var (survive reboot)
FS_BK_DIR=/var/opt/swmp/mbtk/fs
RUI_ORIG=$FS_BK_DIR/RemoteUI.orig
RUI_PRE_AA=$FS_BK_DIR/RemoteUI.pre_aa

PROFILE="${PROFILE:-glc}"
case "$PROFILE" in
  glc|enum1)
    PROFILE=glc
    # Allowed pre-patch backing binary: stock OR CarPlay enum-1 patched
    RUI_MD5_CARPLAY=95ef4a4d58ec520259fc29b82fc08f46
    RUI_MD5_COMBINED=ab494ae7439dd601b4bccc04bc29bb89            # verified CarPlay(enum1) + AA(enum1) md5
    # Tuple format: decimal_offset:orig_hex:new_hex:new_base64
    #   4694952 (0x47a3a8): VideoResolution720P::generateStreamConfigurationImpl enum-1 width 1280->1920 (w3)
    #   4546168 (0x455e78): CVideoResolutionManager (0x455e40) map 1920x1080 enum 2 -> 720p enum 1 (w0)
    #   4670744 (0x474518): CConfigModifier::setDisplayConfiguration enum-1 DisplayInfo.displayWidth 1280->1920 (w1)
    #   4670760 (0x474528): CConfigModifier::setDisplayConfiguration enum-1 TouchScreenInfo.tsWidth 1280->1920 (w1)
    AA_PATCHES="4694952:03a08052:03f08052:A/CAUg== 4546168:40008052:20008052:IACAUg== 4670744:01a08052:01f08052:AfCAUg== 4670760:01a08052:01f08052:AfCAUg=="
    ;;
  gle|enum2)
    PROFILE=gle
    # Allowed pre-patch backing binary: stock OR CarPlay enum-2 patched
    RUI_MD5_CARPLAY=534dee2294d59de5904203cda9c323cd
    RUI_MD5_COMBINED=""                                          # untested on GLE; verified by byte + staged md5 checks
    # Tuple format: decimal_offset:orig_hex:new_hex:new_base64
    #   4695008 (0x47a3e0): VideoResolution720P::generateStreamConfigurationImpl enum-2 width 1280->1920 (w2)
    #   4695012 (0x47a3e4): VideoResolution720P::generateStreamConfigurationImpl enum-2 height 704->720 (w1)
    #   4546168 (0x455e78): CVideoResolutionManager (0x455e40) map 1920x1080 enum 2 -> 720p enum 1 (w0)
    #   4670864 (0x474590): CConfigModifier::setDisplayConfiguration enum-2 DisplayInfo.displayHeight 704->720 (w2)
    #   4670868 (0x474594): CConfigModifier::setDisplayConfiguration enum-2 DisplayInfo.displayWidth 1280->1920 (w1)
    #   4670880 (0x4745a0): CConfigModifier::setDisplayConfiguration enum-2 TouchScreenInfo.tsHeight 704->720 (w2)
    #   4670884 (0x4745a4): CConfigModifier::setDisplayConfiguration enum-2 TouchScreenInfo.tsWidth 1280->1920 (w1)
    AA_PATCHES="4695008:02a08052:02f08052:AvCAUg== 4695012:01588052:015a8052:AVqAUg== 4546168:40008052:20008052:IACAUg== 4670864:02588052:025a8052:AlqAUg== 4670868:01a08052:01f08052:AfCAUg== 4670880:02588052:025a8052:AlqAUg== 4670884:01a08052:01f08052:AfCAUg=="
    ;;
  *)
    echo "config.sh: unknown PROFILE='$PROFILE' (expected glc|enum1 or gle|enum2)" >&2
    return 2 2>/dev/null || exit 2
    ;;
esac
