#!/bin/bash
# pull.sh — STABLE file pull from the HU over the live root-channel.
# NO :2021, md5-verified per file, auto-retry, bounded (never hangs). Requires setup.sh == READY.
#   bash pull.sh /opt/sys/bin/SysAct /opt/remoteui/lib/libconn_carplay_video_cinemo_EGL.so
#   OUT=~/mbtk_artifacts WAIT=90 RETRIES=3 bash pull.sh <hu_paths...>
# Tip: for a whole dir, first list it in the root-channel shell (find DIR -type f) and pass the paths.
set -u
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
[ "$#" -ge 1 ] || { echo "usage: pull.sh <hu_path> [hu_path...]   (env: OUT WAIT RETRIES)"; exit 2; }
OUT="${OUT:-${ARTIFACTS:-$HOME/mbtk_artifacts}}"; mkdir -p "$OUT"
# free :4004 so our listener binds; the root-channel loop redials into us within ~5s
sudo fuser -k "${PORT}/tcp" >/dev/null 2>&1; sleep 1
echo "pulling $# file(s) over root-channel :$PORT -> $OUT (md5-verified, ${RETRIES:-3} retries each)"
OUT="$OUT" PORT="$PORT" WAIT="${WAIT:-90}" RETRIES="${RETRIES:-3}" python3 -I "$KIT/utils/pull.py" "$@"
rc=$?
"$KIT/utils/record.sh" PULL "base64 pull.sh rc=$rc: [$*] -> $OUT" >/dev/null 2>&1 || true
echo "pull.sh rc=$rc  (artifacts: $OUT ;  root-channel still up — reconnect: nc -l -p $PORT)"
exit "$rc"
