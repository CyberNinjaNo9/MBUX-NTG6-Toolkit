import socket, os, sys, time, base64, hashlib, re, select, shlex
# query.py — live SysAct read over the root-channel (root shell) (NO :2021). Two routes (Ghidra ThriftStubPass):
#   ids  -> getSubsystemIdentifications thrift call = the LIVE ACTIVATED list (presence=activated).
#           (getSubsystem/getSubsystemActivationState are server-side OperationNotImplemented -> skip.)
#   raw  -> arbitrary method for experimentation (--method NAME [--arg-i32 N]).
# Service = platform.systemActivation.SystemActivationService on a /run/thriftme unix socket.
# Wire = Daimler thrift-LISA (envelope around TBinary; may be hash-prefixed) -> we try framed+buffered
# TBinary first and HEXDUMP the reply so a LISA-envelope NAK is visible and iterable at the car.
# For the CAPABLE half (TOS truth) use the DLT route instead: utils/query.sh dlt  (dlt_grep.py).
BIND_HOST = os.environ.get("BIND_HOST", "0.0.0.0")
PORT  = int(os.environ.get("PORT", "4004"))
PROBE = os.environ.get("PROBE", "")
WAIT  = int(os.environ.get("WAIT", "90"))
SOCKET_OVERRIDE = os.environ.get("SOCKET", "")

USAGE = "usage: query.py [ids | raw --method NAME [--arg-i32 N]]"
args = sys.argv[1:]
mode = args[0] if args else "ids"
if mode == "ids":
    if len(args) > 1:
        print(USAGE, file=sys.stderr); sys.exit(2)
    method, arg_i32 = "getSubsystemIdentifications", None
elif mode == "raw":
    method = None; arg_i32 = None
    idx = 1
    while idx < len(args):
        tok = args[idx]
        if tok == "--method":
            if idx + 1 >= len(args) or not args[idx + 1]:
                print("error: --method requires a value\n" + USAGE, file=sys.stderr); sys.exit(2)
            method = args[idx + 1]; idx += 2
        elif tok == "--arg-i32":
            if idx + 1 >= len(args):
                print("error: --arg-i32 requires an integer value\n" + USAGE, file=sys.stderr); sys.exit(2)
            raw_val = args[idx + 1]
            if not re.fullmatch(r"-?[0-9]+", raw_val):
                print(f"error: invalid --arg-i32 integer: {raw_val}\n" + USAGE, file=sys.stderr); sys.exit(2)
            val = int(raw_val, 10)
            if val < -2147483648 or val > 2147483647:
                print(f"error: --arg-i32 out of 32-bit signed range [-2147483648, 2147483647]: {val}\n" + USAGE, file=sys.stderr); sys.exit(2)
            arg_i32 = val; idx += 2
        else:
            print(f"error: unknown argument: {tok}\n" + USAGE, file=sys.stderr); sys.exit(2)
    if not method:
        print(USAGE, file=sys.stderr); sys.exit(2)
else:
    print(USAGE, file=sys.stderr); sys.exit(2)
if not PROBE or not os.path.isfile(PROBE):
    print(f"[query] PROBE not found ({PROBE}); run utils/build-probe.sh on the Pi"); sys.exit(3)

def build_call(method, arg_i32, framed):
    out  = (0x80010001).to_bytes(4, "big")                 # version1 | CALL
    mb = method.encode(); out += len(mb).to_bytes(4, "big") + mb
    out += (0).to_bytes(4, "big")                          # seqid
    if arg_i32 is not None:
        out += bytes([8]) + (1).to_bytes(2, "big") + arg_i32.to_bytes(4, "big", signed=True)
    out += bytes([0])                                      # field stop
    if framed: out = len(out).to_bytes(4, "big") + out
    return out

def recvu(c, em, dl):
    buf = b""; emb = em.encode(); t = time.time() + dl
    while time.time() < t:
        rem = t - time.time()
        if rem <= 0:
            break
        c.settimeout(min(5.0, rem))
        try:
            d = c.recv(262144)
            if not d:
                break
            buf += d
            if emb in buf:
                break
        except socket.timeout:
            continue
        except OSError:
            break
    return buf.decode("utf-8", "replace")

def run(c, cmd, tag, dl=30):
    S, E = f"@@RS_{tag}@@", f"@@RE_{tag}@@"
    try:
        c.sendall(f"_MA=@@; _MB=@@; echo ${{_MA}}RS_{tag}${{_MB}}; {cmd}; echo ${{_MA}}RE_{tag}${{_MB}}\n".encode())
    except OSError as e:
        return f"(send failed: {e})"
    b = recvu(c, E, dl); i = b.rfind(S); j = b.find(E, i + len(S)) if i >= 0 else -1
    return b[i + len(S):j] if (i >= 0 and j >= 0) else f"(markers missing: {b[-200:]})"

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

def push(c, local, hu):
    with open(local, "rb") as fh:
        raw = fh.read()
    local_md5 = hashlib.md5(raw).hexdigest()
    data = base64.b64encode(raw).decode("ascii")
    qhu = shlex.quote(hu)
    qhub64 = shlex.quote(hu + ".b64")
    try:
        c.sendall(f"rm -f {qhub64} {qhu}; : > {qhub64}\n".encode())
    except OSError as e:
        return False, f"send failed ({e})"
    old = c.gettimeout(); c.settimeout(180); CH = 3000; n = 0
    try:
        for i in range(0, len(data), CH):
            c.sendall(f"printf '%s' '{data[i:i+CH]}' >> {qhub64}\n".encode())
            n += 1
            if not drain(c, 0.05 if n % 40 == 0 else 0.0):
                return False, "channel closed mid-push"
    except OSError as e:
        return False, f"send failed ({e})"
    finally:
        c.settimeout(old or 5)
    out = run(
        c,
        f"base64 -d {qhub64} > {qhu} 2>/dev/null; _drc=$?; _m=$( (md5sum < {qhu}) 2>/dev/null | cut -d' ' -f1 ); echo DRC=$_drc MD5=$_m",
        f"push_{os.getpid()}",
        dl=60,
    )
    m_rc = re.search(r'DRC=(\d+)', out)
    m_md5 = re.search(r'MD5=([0-9a-fA-F]{32})', out)
    hu_rc = int(m_rc.group(1)) if m_rc else -1
    hu_md5 = m_md5.group(1).lower() if m_md5 else ""
    if hu_rc != 0 or hu_md5 != local_md5:
        run(c, f"rm -f {qhu} {qhub64}", f"push_fail_rm_{os.getpid()}", dl=15)
        return False, f"MD5 mismatch or decode failure (rc={hu_rc} local={local_md5} hu={hu_md5 or 'none'})"
    cm_out = run(
        c,
        f"chmod +x {qhu} >/dev/null 2>&1; _crc=$?; _sz=$( (wc -c < {qhu}) 2>/dev/null | tr -d ' \\t\\r\\n' ); echo CHMOD_RC=$_crc SZ=$_sz",
        f"chmod_{os.getpid()}",
        dl=15,
    )
    m_crc = re.search(r'CHMOD_RC=(\d+)', cm_out)
    m_sz = re.search(r'SZ=(\d+)', cm_out)
    cm_rc = int(m_crc.group(1)) if m_crc else -1
    sz = m_sz.group(1) if m_sz else "?"
    if cm_rc != 0:
        run(c, f"rm -f {qhu} {qhub64}", f"chmod_fail_rm_{os.getpid()}", dl=15)
        return False, f"chmod +x failed (rc={cm_rc})"
    return True, f"OK md5={hu_md5} size={sz}"

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind((BIND_HOST, PORT))
except Exception as e: print(f"[query] bind {BIND_HOST}:{PORT} failed: {e}"); sys.exit(4)
s.listen(1); s.settimeout(WAIT)
print(f"[query] waiting {WAIT}s for root-channel on {BIND_HOST}:{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout: print("[query] NO root-channel connect — is setup.sh READY?"); s.close(); sys.exit(1)
try:
    print(f"[query] root-channel {a}; id:{run(c,'id',f'id_{os.getpid()}').strip()[-40:]}", flush=True)

    socks = run(c, "ls -1 /run/thriftme/ 2>/dev/null", f"ls_{os.getpid()}")
    print("[query] /run/thriftme:\n" + socks, flush=True)
    sock = SOCKET_OVERRIDE
    if not sock:
        for line in socks.splitlines():
            if re.search(r'SystemActivation', line.strip(), re.I): sock = "/run/thriftme/" + line.strip(); break
        if not sock:
            for line in socks.splitlines():
                if "Broker" in line: sock = "/run/thriftme/" + line.strip(); break
    if not sock:
        print("[query] no SystemActivation socket auto-found — set SOCKET=/run/thriftme/<name>; look for platform.systemActivation.SystemActivationService")
        sys.exit(5)
    print(f"[query] socket: {sock}", flush=True)
    ok_push, push_msg = push(c, PROBE, "/tmp/tprobe")
    print(f"[query] push probe: {push_msg}", flush=True)
    if not ok_push:
        print(f"[query] ABORT: refusing to execute unverified /tmp/tprobe ({push_msg})", file=sys.stderr)
        sys.exit(6)

    qsock = shlex.quote(sock)
    for framed in (True, False):
        req = build_call(method, arg_i32, framed)
        tag = "framed" if framed else "buffered"
        run(c, f"printf '%s' '{base64.b64encode(req).decode()}' | base64 -d > /tmp/gcf_req.bin", f"req_{tag}_{os.getpid()}")
        print(f"\n[query] === {method}() [{tag}] ===", flush=True)
        print(run(c, f"/tmp/tprobe {qsock} /tmp/gcf_req.bin 5", f"probe_{tag}_{os.getpid()}", 20).strip(), flush=True)

    run(c, "rm -f /tmp/tprobe /tmp/tprobe.b64 /tmp/gcf_req.bin", f"cleanup_{os.getpid()}")
    print("\n[query] done. A list<string> in ASCII = the live ACTIVATED subsystems (DASHCAM present? CARPLY_WF absent?).", flush=True)
    print("[query] A short OperationNotImplemented/NAK = wrong method or LISA envelope needed (see HEX). CAPABLE half -> utils/query.sh dlt", flush=True)
finally:
    try: c.close()
    except OSError: pass
    try: s.close()
    except OSError: pass
