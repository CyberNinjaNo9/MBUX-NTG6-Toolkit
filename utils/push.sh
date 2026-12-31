#!/bin/bash
# push.sh — push a SMALL local file TO the HU over the root-channel, md5-verified.
# For config files / scripts (NOT big binaries — a large echo-push hangs the channel; on-car
# proved the 607KB/1.17MB pushes killed the shell — there's no large-binary transfer path yet, so split them).
#   bash utils/push.sh <local_file> <hu_dest_path>
set -u
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
LOCAL="${1:?usage: push.sh <local_file> <hu_dest>}"; DEST="${2:?usage: push.sh <local_file> <hu_dest>}"
[ -f "$LOCAL" ] || { echo "push: no such file $LOCAL"; exit 2; }
SZ=$(wc -c <"$LOCAL"); LMD5=$(md5sum "$LOCAL" | cut -d' ' -f1)
[ "$SZ" -gt 262144 ] && echo "push: WARN $SZ bytes is large for echo-push (hang risk) — split it or stage another way" >&2
B64="$(base64 -w0 "$LOCAL")"
echo "push: $LOCAL ($SZ B, md5 $LMD5) -> HU:$DEST"
# HU-side: make the dest dir, decode, report md5. (hu-run re-encodes this whole script — fine for small files.)
HMD5=$(printf '%s\n' \
  "mkdir -p \"\$(dirname \"$DEST\")\" 2>/dev/null" \
  "printf %s '$B64' | base64 -d > \"$DEST\"" \
  "echo PUSHED_md5=\$(md5sum \"$DEST\" 2>/dev/null | cut -d' ' -f1)" \
  | TAG=push bash "$KIT/utils/hu-run.sh" | grep -a 'PUSHED_md5=' | sed 's/.*PUSHED_md5=//' | tr -d ' \r')
echo "push: HU md5=$HMD5"
if [ "$HMD5" = "$LMD5" ]; then echo "push: OK (md5 match)"; exit 0
else echo "push: FAIL (md5 mismatch local=$LMD5 hu=$HMD5)"; exit 1; fi
