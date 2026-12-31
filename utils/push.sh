#!/bin/bash
# push.sh — push a SMALL local file TO the HU over the root-channel, md5-verified.
# For config files / scripts (NOT big binaries — a large echo-push hangs the channel; on-car
# proved the 607KB/1.17MB pushes killed the shell — there's no large-binary transfer path yet, so split them).
#   bash utils/push.sh <local_file> <hu_dest_path>
set -u
_PORT_OVERRIDE="${PORT:-}"
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
[ -n "$_PORT_OVERRIDE" ] && PORT="$_PORT_OVERRIDE"
BIND_HOST="${BIND_HOST:-0.0.0.0}"
WAIT="${WAIT:-90}"
LOCAL="${1:?usage: push.sh <local_file> <hu_dest>}"; DEST="${2:?usage: push.sh <local_file> <hu_dest>}"
[ -f "$LOCAL" ] || { echo "push: no such file $LOCAL" >&2; exit 2; }
SZ=$(wc -c <"$LOCAL" | tr -d ' \t\r\n'); LMD5=$(md5sum <"$LOCAL" | cut -d' ' -f1)
[ "$SZ" -gt 262144 ] && echo "push: WARN $SZ bytes is large for echo-push (hang risk) — split it or stage another way" >&2
echo "push: $LOCAL ($SZ B, md5 $LMD5) -> HU:$DEST"
if sudo -n fuser -k "${PORT}/tcp" >/dev/null 2>&1 || fuser -k "${PORT}/tcp" >/dev/null 2>&1; then sleep 1; fi

# Single-layer chunked base64 transfer directly over root-channel (no double-base64 bloat),
# safely shell-quoting DEST, verifying staged decode + MD5 before writing DEST, and preserving
# target inode/owner/mode/SMACK via `cat tmp_dec > "$DEST"`.
python3 -I - "$BIND_HOST" "$PORT" "$WAIT" "$LOCAL" "$DEST" "$LMD5" "$$" <<'PY'
import base64, os, re, select, shlex, socket, sys, time

bind_host, port_s, wait_s, local_path, dest, lmd5, pid = sys.argv[1:8]
port = int(port_s)
wait = max(1.0, float(wait_s))

with open(local_path, "rb") as fh:
    b64 = base64.b64encode(fh.read()).decode("ascii")

tmp_b64 = f"/tmp/.mbtk_push_{pid}.b64"
tmp_dec = f"/tmp/.mbtk_push_{pid}.dec"
nonce = f"{pid}_{int(time.time())}"
qdest = shlex.quote(dest)
qlmd5 = shlex.quote(lmd5.lower())

def drain(c, wait_sec):
    while True:
        r, _, _ = select.select([c], [], [], wait_sec)
        if not r:
            return True
        try:
            d = c.recv(65536)
        except OSError:
            return False
        if not d:
            return False
        wait_sec = 0.0

s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try:
    s.bind((bind_host, port))
except OSError as e:
    print(f"push: bind {bind_host}:{port} failed: {e}", file=sys.stderr)
    sys.exit(3)

s.listen(1)
s.settimeout(wait)
c = None
try:
    c, _ = s.accept()
except socket.timeout:
    print(f"push: FAIL (NO root-channel connect in {int(wait)}s on {bind_host}:{port})", file=sys.stderr)
    s.close()
    sys.exit(1)

pat = re.compile(r"@@PUSHED_" + re.escape(nonce) + r"_RC=(\d+)_MD5=([0-9a-fA-F]*)@@")
total_dl = max(wait, len(b64) / 15000.0 + 30.0)
deadline = time.monotonic() + total_dl
per_send = max(0.5, min(15.0, wait))

def send_bounded(sock, data):
    rem = deadline - time.monotonic()
    if rem <= 0:
        print("push: FAIL (send deadline exceeded)", file=sys.stderr)
        sys.exit(1)
    sock.settimeout(max(0.1, min(per_send, rem)))
    sock.sendall(data)

try:
    send_bounded(c, f": > {tmp_b64}\n".encode("ascii"))
    ch = 3000
    for idx, i in enumerate(range(0, len(b64), ch), 1):
        chunk = b64[i:i + ch]
        send_bounded(c, f"printf '%s' '{chunk}' >> {tmp_b64}\n".encode("ascii"))
        if not drain(c, 0.05 if idx % 20 == 0 else 0.0):
            print("push: FAIL (channel closed mid-transfer)", file=sys.stderr)
            sys.exit(1)

    if len(b64) == 0:
        stage_cmd = f"( : > {tmp_dec} ) 2>/dev/null"
    else:
        stage_cmd = f"( base64 -d {tmp_b64} > {tmp_dec} ) 2>/dev/null"

    final_cmd = (
        f"_MA=@@; _MB=@@; DEST={qdest}; _m=''; "
        f"{stage_cmd}; _drc=$?; "
        f"if [ \"$_drc\" -eq 0 ]; then "
        f"_smd5=$( (md5sum < {tmp_dec}) 2>/dev/null | cut -d' ' -f1 ); "
        f"if [ \"$_smd5\" = {qlmd5} ]; then "
        f"_dir=$(dirname -- \"$DEST\" 2>/dev/null || dirname \"$DEST\"); "
        f"if mkdir -p -- \"$_dir\" 2>/dev/null || mkdir -p \"$_dir\" 2>/dev/null; then "
        f"( cat {tmp_dec} > \"$DEST\" ) 2>/dev/null; _rc=$?; "
        f"else _rc=1; fi; "
        f"if [ \"$_rc\" -eq 0 ]; then _m=$( (md5sum < \"$DEST\") 2>/dev/null | cut -d' ' -f1 ); fi; "
        f"else _rc=2; _m=\"$_smd5\"; fi; "
        f"else _rc=\"$_drc\"; [ \"$_rc\" -ne 0 ] || _rc=1; fi; "
        f"rm -f {tmp_b64} {tmp_dec}; "
        f"echo \"${{_MA}}PUSHED_{nonce}_RC=${{_rc}}_MD5=${{_m}}${{_MB}}\"\n"
    )
    send_bounded(c, final_cmd.encode("utf-8"))

    buf = b""
    hu_rc = None
    hmd5 = ""
    while True:
        rem = deadline - time.monotonic()
        if rem <= 0:
            break
        c.settimeout(max(0.1, min(5.0, rem)))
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
            hu_rc = int(m.group(1))
            hmd5 = m.group(2).lower()
            break

    print(f"push: HU md5={hmd5}")
    if hu_rc == 0 and hmd5 == lmd5.lower():
        print("push: OK (md5 match)")
        sys.exit(0)
    print(f"push: FAIL (rc={hu_rc} local={lmd5} hu={hmd5})")
    sys.exit(1)
except socket.timeout:
    print(f"push: FAIL (send timed out after {per_send:.1f}s)", file=sys.stderr)
    sys.exit(1)
except OSError as e:
    print(f"push: FAIL (socket error: {e})", file=sys.stderr)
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

