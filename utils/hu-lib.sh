#!/bin/sh
# hu-lib.sh — HU-SIDE shell helpers (POSIX /bin/sh). NOT run on the Pi directly.
# Mod scripts build a HU-side script by concatenating this lib + their own logic, then run the
# whole thing on the HU via utils/hu-run.sh. Captures the reusable techniques proven in testing.
#
#   # on the Pi:
#   cat utils/hu-lib.sh mods/foo/hu_do.sh | TAG=foo bash utils/hu-run.sh
#
ROOT_DEV=/dev/mmcblk0p2     # ext4 root (mounted RO by mount-option only; no block-WP, no dm-verity)

# hu_rb FILE OFFSET  -> 4 bytes at OFFSET as 8 hex chars (echo-immune byte read)
hu_rb(){ dd if="$1" bs=1 skip="$2" count=4 2>/dev/null | od -An -tx1 | tr -d ' \n'; }

# hu_remount_rw -> device-explicit remount rw + verify-writable GATE. Echoes WRITABLE_OK or WRITABLE_FAIL.
# (plain `mount -o remount,rw /` hits the initramfs rootfs overlay and silently stays ro — MUST be device-explicit)
hu_remount_rw(){
  mount -o remount,rw "$ROOT_DEV" / >/dev/null 2>&1
  if touch /.mbtk_wtest 2>/dev/null; then rm -f /.mbtk_wtest; echo WRITABLE_OK; else echo WRITABLE_FAIL; fi
}
# hu_remount_ro -> restore root to read-only (do this IMMEDIATELY after the write; keep the rw window minimal)
hu_remount_ro(){ sync; mount -o remount,ro "$ROOT_DEV" / >/dev/null 2>&1; echo "remount-ro rc=$?"; }

# hu_replicate_caps SRC DST -> copy the security.capability xattr (file capabilities) SRC->DST.
# MANDATORY when staging a copy of a cap-bearing system binary (e.g. RemoteUI runs as User=remoteui via
# file-caps): cp/cp -p DROPS xattrs, and without the cap the service is exec-denied / loses privilege.
hu_replicate_caps(){
  _l=$(getfattr -n security.capability -e base64 "$1" 2>/dev/null | grep '^security.capability='); _v=${_l#security.capability=}
  if [ -n "$_v" ]; then setfattr -n security.capability -v "$_v" "$2" 2>/dev/null && echo "cap-replicated"; else echo "no-cap-on-src"; fi
}

# hu_replicate_smack SRC DST -> copy SMACK label xattrs (security.SMACK64/EXEC/MMAP) present on SRC -> DST.
# Belt-and-braces beside hu_replicate_caps: the bind-mount test proved the exec label must match, and cp
# can drop security.* xattrs. Only copies labels that exist on SRC (silent no-op otherwise); safe.
hu_replicate_smack(){
  for _a in security.SMACK64 security.SMACK64EXEC security.SMACK64MMAP; do
    _l=$(getfattr -n "$_a" "$1" 2>/dev/null | sed -n "s/^$_a=//p" | tr -d '"')
    [ -n "$_l" ] && setfattr -n "$_a" -v "$_l" "$2" 2>/dev/null
  done; echo smack-checked
}

# hu_patch4 FILE OFFSET B64 -> write the 4 bytes (base64) at byte OFFSET, in place (conv=notrunc).
hu_patch4(){ printf %s "$3" | base64 -d | dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null; sync; }

# hu_svc_restart UNIT [sleep] -> restart a systemd unit and report is-active
hu_svc_restart(){ systemctl restart "$1" >/dev/null 2>&1; sleep "${2:-12}"; echo "$1 is-active=$(systemctl is-active "$1" 2>&1)"; }
