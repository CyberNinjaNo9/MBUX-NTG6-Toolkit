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
_PORT_OVERRIDE="${PORT:-}"
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
[ -n "$_PORT_OVERRIDE" ] && PORT="$_PORT_OVERRIDE"
BIND_HOST="${BIND_HOST:-0.0.0.0}"
UTILS="$KIT/utils"
TIMEOUT="${TIMEOUT:-45}"; RETRIES="${RETRIES:-3}"; TAG="${TAG:-hu-run}"
mkdir -p "$ARTIFACTS"

# read the script: from a file arg, else stdin
SRC="$(mktemp)"; trap 'rm -f "$SRC"' EXIT
if [ "$#" -ge 1 ]; then
  if [ ! -f "$1" ]; then
    echo "hu-run: no such script file: $1" >&2
    exit 2
  fi
  cat "$1" > "$SRC"
else
  cat > "$SRC"
fi
[ -s "$SRC" ] || { echo "hu-run: empty script (give a file arg or pipe via stdin)" >&2; exit 2; }

SAFE_TAG="$(printf '%s' "$TAG" | tr -cd 'A-Za-z0-9_-' | cut -c1-48)"
[ -n "$SAFE_TAG" ] || SAFE_TAG="hu-run"
RS="/tmp/${SAFE_TAG}_$$.sh"; RO="/tmp/${SAFE_TAG}_$$.out"

ok=0
HU_RC=1
for t in $(seq 1 "$RETRIES"); do
  NONCE="${SAFE_TAG}_$$_${t}"
  if sudo -n fuser -k "${PORT}/tcp" >/dev/null 2>&1 || fuser -k "${PORT}/tcp" >/dev/null 2>&1; then sleep 1; fi
  RES="$(python3 -I - "$BIND_HOST" "$PORT" "$TIMEOUT" "$NONCE" "$RS" "$RO" "$SRC" <<'PY'
import base64, os, re, select, socket, sys, time

bind_host, port_s, timeout_s, nonce, rs, ro, src_path = sys.argv[1:8]
port = int(port_s)
timeout = max(1.0, float(timeout_s))

with open(src_path, "rb") as fh:
    b64 = base64.b64encode(fh.read()).decode("ascii")

# hu-run carries SCRIPTS (the HU lib + one hu_*.sh: a few KB, a handful of chunks). The
# single-threaded busybox-nc channel wedges on large payloads sent as hundreds of chunks, so
# refuse file-sized input up front instead of silently hanging mid-transfer. For real file
# transfer use pull.sh (to fetch) or an out-of-band lane (SSH / paced push) to send.
MAX_B64 = 32768
if len(b64) > MAX_B64:
    print(
        f"hu-run: refusing oversized payload ({len(b64)} b64 > {MAX_B64}); the script channel is "
        f"not a bulk-transfer path. Use pull.sh, or an SSH/paced-push lane, for files.",
        file=sys.stderr,
    )
    sys.exit(5)

def drain(c, wait_s):
    while True:
        r, _, _ = select.select([c], [], [], wait_s)
        if not r:
            return True
        try:
            d = c.recv(65536)
        except OSError:
            return False
        if not d:
            return False
        wait_s = 0.0

s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try:
    s.bind((bind_host, port))
except OSError as e:
    print(f"hu-run: bind {bind_host}:{port} failed: {e}", file=sys.stderr)
    sys.exit(4)

s.listen(1)
deadline = time.monotonic() + timeout
s.settimeout(max(0.1, deadline - time.monotonic()))
c = None
try:
    c, _ = s.accept()
except socket.timeout:
    s.close()
    sys.exit(1)

pat = re.compile(r"@@HURUN_" + re.escape(nonce) + r"_RC=(\d+)_SZ=(\d+)@@")

def send_bounded(sock, data):
    rem = deadline - time.monotonic()
    if rem <= 0:
        sys.exit(1)
    sock.settimeout(max(0.1, min(5.0, rem)))
    sock.sendall(data)

try:
    if len(b64) <= 3000:
        runline = (
            f"_MA=@@; _MB=@@; "
            f"if printf '%s' '{b64}' | base64 -d > {rs} 2>{ro}; then "
            f"sh {rs} > {ro} 2>&1; _rc=$?; "
            f"else _rc=$?; echo \"hu-run: base64 decode failed (rc=$_rc)\" >> {ro}; fi; "
            f"rm -f {rs}; "
            f"_sz=$(wc -c <{ro} 2>/dev/null | tr -d ' \\t\\r\\n'); [ -n \"$_sz\" ] || _sz=0; "
            f"echo \"${{_MA}}HURUN_{nonce}_RC=${{_rc}}_SZ=${{_sz}}${{_MB}}\"\n"
        )
        send_bounded(c, runline.encode("ascii"))
    else:
        rs_b64 = rs + ".b64"
        send_bounded(c, f": > {rs_b64}\n".encode("ascii"))
        ch = 3000
        for idx, i in enumerate(range(0, len(b64), ch), 1):
            chunk = b64[i:i + ch]
            send_bounded(c, f"printf '%s' '{chunk}' >> {rs_b64}\n".encode("ascii"))
            if not drain(c, 0.05 if idx % 20 == 0 else 0.0):
                sys.exit(1)
        runline = (
            f"_MA=@@; _MB=@@; "
            f"if base64 -d {rs_b64} > {rs} 2>{ro}; then "
            f"sh {rs} > {ro} 2>&1; _rc=$?; "
            f"else _rc=$?; echo \"hu-run: base64 decode failed (rc=$_rc)\" >> {ro}; fi; "
            f"rm -f {rs} {rs_b64}; "
            f"_sz=$(wc -c <{ro} 2>/dev/null | tr -d ' \\t\\r\\n'); [ -n \"$_sz\" ] || _sz=0; "
            f"echo \"${{_MA}}HURUN_{nonce}_RC=${{_rc}}_SZ=${{_sz}}${{_MB}}\"\n"
        )
        send_bounded(c, runline.encode("ascii"))

    buf = b""
    matched_rc = None
    while True:
        rem = deadline - time.monotonic()
        if rem <= 0:
            break
        c.settimeout(min(5.0, rem))
        try:
            d = c.recv(262144)
        except socket.timeout:
            continue
        except OSError:
            break
        if not d:
            break
        buf += d
        text = buf.replace(b"\x00", b"").decode("utf-8", "replace")
        m = pat.search(text)
        if m:
            matched_rc = int(m.group(1))
            break
    if matched_rc is None:
        sys.exit(1)
    print(f"HURUN_RC={matched_rc}")
except (socket.timeout, OSError):
    sys.exit(1)
finally:
    if c is not None:
        try:
            c.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        try:
            c.close()
        except OSError:
            pass
    try:
        s.close()
    except OSError:
        pass
PY
)"
  py_rc=$?
  if [ "$py_rc" -eq 4 ]; then
    echo "hu-run: bind ${BIND_HOST}:${PORT} failed — aborting without retry" >&2
    exit 4
  fi
  if [ "$py_rc" -eq 5 ]; then
    exit 5   # payload over the size rail — permanent; python already explained on stderr
  fi
  if [ "$py_rc" -eq 0 ] && [[ "$RES" =~ HURUN_RC=([0-9]+) ]]; then
    HU_RC="${BASH_REMATCH[1]}"
    ok=1
    break
  fi
  echo "hu-run: attempt $t did not complete (redial race) — retrying" >&2
done
[ "$ok" = 1 ] || { echo "hu-run: FAILED after $RETRIES attempts (channel up? setup READY?)" >&2; exit 1; }

# pull the clean output file (md5-verified), delete remote $RO after verified pull, print it, then exit $HU_RC
LOCAL_OUT="$ARTIFACTS/$(basename "$RO")"
rm -f "$LOCAL_OUT"
OUT="$ARTIFACTS" PORT="$PORT" BIND_HOST="$BIND_HOST" DELETE_AFTER_PULL=1 bash "$UTILS/pull.sh" "$RO" >/dev/null 2>&1
PULL_RC=$?
if [ "$PULL_RC" -eq 0 ] && [ -f "$LOCAL_OUT" ]; then
  cat "$LOCAL_OUT"
  exit "$HU_RC"
else
  echo "hu-run: ran on HU (rc=$HU_RC) but could not pull $RO — pull it manually: bash utils/pull.sh $RO" >&2
  exit 3
fi
