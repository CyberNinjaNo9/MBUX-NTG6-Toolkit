import socket, os, sys, time, base64
# query.py — live SysAct read over the root-channel (root shell) (NO :2021). Two routes (Ghidra ThriftStubPass):
#   ids  -> getSubsystemIdentifications thrift call = the LIVE ACTIVATED list (presence=activated).
#           (getSubsystem/getSubsystemActivationState are server-side OperationNotImplemented -> skip.)
#   raw  -> arbitrary method for experimentation (--method NAME [--arg-i32 N]).
# Service = platform.systemActivation.SystemActivationService on a /run/thriftme unix socket.
# Wire = Daimler thrift-LISA (envelope around TBinary; may be hash-prefixed) -> we try framed+buffered
# TBinary first and HEXDUMP the reply so a LISA-envelope NAK is visible and iterable at the car.
# For the CAPABLE half (TOS truth) use the DLT route instead: utils/query.sh dlt  (dlt_grep.py).
PORT  = int(os.environ.get("PORT", "4004"))
PROBE = os.environ.get("PROBE", "")
WAIT  = int(os.environ.get("WAIT", "90"))
SOCKET_OVERRIDE = os.environ.get("SOCKET", "")

args = sys.argv[1:]
mode = args[0] if args else "ids"
if mode == "ids":
    method, arg_i32 = "getSubsystemIdentifications", None
elif mode == "raw":
    method = None; arg_i32 = None
    if "--method" in args: method = args[args.index("--method")+1]
    if "--arg-i32" in args: arg_i32 = int(args[args.index("--arg-i32")+1])
    if not method: print("usage: query.py raw --method NAME [--arg-i32 N]"); sys.exit(2)
else:
    print("usage: query.py [ids | raw --method NAME [--arg-i32 N]]"); sys.exit(2)
if not PROBE or not os.path.exists(PROBE):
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
    c.settimeout(5); buf = b""; emb = em.encode(); t = time.time() + dl
    while time.time() < t:
        try:
            d = c.recv(262144)
            if d:
                buf += d
                if emb in buf: break
            else: time.sleep(0.1)
        except socket.timeout: continue
        except Exception: time.sleep(0.1)
    return buf.decode("utf-8", "replace")

def run(c, cmd, tag, dl=30):
    S, E = "RS_" + tag, "RE_" + tag
    c.sendall(f"echo {S}; {cmd}; echo {E}\n".encode())
    b = recvu(c, E, dl); i = b.rfind(S); j = b.find(E, i + len(S)) if i >= 0 else -1
    return b[i + len(S):j] if (i >= 0 and j >= 0) else f"(markers missing: {b[-200:]})"

def push(c, local, hu):
    data = base64.b64encode(open(local, "rb").read()).decode()
    c.sendall(f"rm -f {hu}.b64\n".encode()); time.sleep(0.3)
    old = c.gettimeout(); c.settimeout(180); CH = 4000; n = 0
    for i in range(0, len(data), CH):
        c.sendall((f"echo -n '{data[i:i+CH]}' >> {hu}.b64\n").encode()); time.sleep(0.04); n += 1
        if n % 40 == 0:  # drain the shell's echoed acks so a big push (607KB probe) can't fill the buffer
            c.settimeout(0.3)
            try:
                while c.recv(65536): pass
            except Exception: pass
            c.settimeout(180)
    c.settimeout(old or 5)
    return run(c, f"base64 -d {hu}.b64 > {hu}; chmod +x {hu}; wc -c {hu}", "push")

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind(("0.0.0.0", PORT))
except Exception as e: print(f"[query] bind :{PORT} failed: {e}"); sys.exit(4)
s.listen(1); s.settimeout(WAIT)
print(f"[query] waiting {WAIT}s for root-channel on :{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout: print("[query] NO root-channel connect — is setup.sh READY?"); sys.exit(1)
print(f"[query] root-channel {a}; id:{run(c,'id','id').strip()[-40:]}", flush=True)

socks = run(c, "ls -1 /run/thriftme/ 2>/dev/null", "ls")
print("[query] /run/thriftme:\n" + socks, flush=True)
sock = SOCKET_OVERRIDE
if not sock:
    import re
    for line in socks.splitlines():
        if re.search(r'SystemActivation', line.strip(), re.I): sock = "/run/thriftme/" + line.strip(); break
    if not sock:
        for line in socks.splitlines():
            if "Broker" in line: sock = "/run/thriftme/" + line.strip(); break
if not sock:
    print("[query] no SystemActivation socket auto-found — set SOCKET=/run/thriftme/<name>; look for platform.systemActivation.SystemActivationService"); c.close(); sys.exit(5)
print(f"[query] socket: {sock}", flush=True)
print("[query] push probe:", push(c, PROBE, "/tmp/tprobe").strip()[-40:], flush=True)

for framed in (True, False):
    req = build_call(method, arg_i32, framed)
    run(c, f"printf %s '{base64.b64encode(req).decode()}' | base64 -d > /tmp/gcf_req.bin", "req")
    tag = "framed" if framed else "buffered"
    print(f"\n[query] === {method}() [{tag}] ===", flush=True)
    print(run(c, f"/tmp/tprobe '{sock}' /tmp/gcf_req.bin 5", "probe_" + tag, 20).strip(), flush=True)

run(c, "rm -f /tmp/tprobe /tmp/tprobe.b64 /tmp/gcf_req.bin", "cleanup")
print("\n[query] done. A list<string> in ASCII = the live ACTIVATED subsystems (DASHCAM present? CARPLY_WF absent?).", flush=True)
print("[query] A short OperationNotImplemented/NAK = wrong method or LISA envelope needed (see HEX). CAPABLE half -> utils/query.sh dlt", flush=True)
c.close(); s.close()
