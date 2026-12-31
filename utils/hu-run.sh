#!/bin/bash
# hu-run.sh — run a shell script ON THE HU over the live root-channel, return CLEAN output.
#
# WHY: the root-channel shell is an interactive /bin/sh over a raw socket — it echoes commands and (on some
# paths) mangles marker-delimited reads. Field testing proved the reliable pattern: base64-push the
# script to the HU, run it redirecting ALL output to a /tmp file, then PULL that file with the
# md5-verified puller. Immune to echo/pty contamination. This is the workhorse for "run X on the HU".
#
# USAGE (needs setup READY = root-channel live on :PORT):
#   echo 'id; uname -a; md5sum /opt/remoteui/bin/RemoteUI' | bash utils/hu-run.sh
#   bash utils/hu-run.sh path/to/hu_script.sh
#   TIMEOUT=70 bash utils/hu-run.sh big_script.sh      # raise if the HU-side work is slow (restarts/sleep)
#
# Output: the HU-side stdout+stderr, printed here and saved to $ARTIFACTS/<tag>.out.
# NEVER pushes a large binary this way (that hangs the channel — use utils/push.sh for files/binaries).
set -u
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
UTILS="$KIT/utils"
TIMEOUT="${TIMEOUT:-45}"; RETRIES="${RETRIES:-3}"; TAG="${TAG:-hu-run}"
mkdir -p "$ARTIFACTS"

# read the script: from a file arg, else stdin
SRC="$(mktemp)"; trap 'rm -f "$SRC"' EXIT
if [ "${1:-}" ] && [ -f "$1" ]; then cat "$1" > "$SRC"; else cat > "$SRC"; fi
[ -s "$SRC" ] || { echo "hu-run: empty script (give a file arg or pipe via stdin)"; exit 2; }

B64="$(base64 -w0 "$SRC")"
RS="/tmp/${TAG}_$$.sh"; RO="/tmp/${TAG}_$$.out"
RUNLINE="echo '$B64' | base64 -d > $RS && sh $RS > $RO 2>&1; echo WROTE_\$(wc -c <$RO)"

ok=0
for t in $(seq 1 "$RETRIES"); do
  sudo fuser -k "${PORT}/tcp" >/dev/null 2>&1; sleep 2
  OUT="$(printf '%s\n' "$RUNLINE" | timeout "$TIMEOUT" nc -l -p "$PORT" 2>&1 | tr -d '\000')"
  if printf '%s' "$OUT" | grep -qa 'WROTE_'; then ok=1; break; fi
  echo "hu-run: attempt $t did not complete (redial race) — retrying" >&2
done
[ "$ok" = 1 ] || { echo "hu-run: FAILED after $RETRIES attempts (channel up? setup READY?)" >&2; exit 1; }

# pull the clean output file (md5-verified) and print it
OUT="$ARTIFACTS" bash "$UTILS/pull.sh" "$RO" >/dev/null 2>&1
if [ -f "$ARTIFACTS/$(basename "$RO")" ]; then
  cat "$ARTIFACTS/$(basename "$RO")"
else
  echo "hu-run: ran on HU but could not pull $RO — pull it manually: bash utils/pull.sh $RO" >&2; exit 3
fi
