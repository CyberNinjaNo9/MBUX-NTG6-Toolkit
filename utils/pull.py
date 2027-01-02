import socket, os, sys, time, hashlib, base64, re, shlex
# pull.py — STABLE HU->Pi file pull over the live root-channel full-caps channel. NO :2021.
# Hardened against the two failure modes seen on-car:
#  * CORRUPTION/timeout: per-file md5 verify (HU vs decoded) + auto-retry; markers are built from
#    shell VARS (A=@@;B=@@) so the literal sentinel appears ONLY in real output, never in the
#    interactive shell's echoed command line (the bug that gave 75B stubs); rfind() takes the last
#    marker; read timeout scales with file size. This is the technique that pulled 8/8 md5-verified.
#  * HANG: bounded accept (WAIT) — if no root-channel dials in, it exits with a clear message, never blocks.
# Rides the channel setup.sh already stood up; leaves root-channel running.
BIND_HOST         = os.environ.get("BIND_HOST", "0.0.0.0")
PORT              = int(os.environ.get("PORT", "4004"))
OUT               = os.path.expanduser(os.environ.get("OUT", "~/mbtk_artifacts"))
WAIT              = int(os.environ.get("WAIT", "90"))
RETRIES           = int(os.environ.get("RETRIES", "3"))
DELETE_AFTER_PULL = os.environ.get("DELETE_AFTER_PULL", "0") == "1"
os.makedirs(OUT, exist_ok=True)
files = [a for a in sys.argv[1:] if a]
if not files:
    print("usage: pull.py <hu_path> [hu_path...]   (env: OUT WAIT RETRIES PORT BIND_HOST DELETE_AFTER_PULL)"); sys.exit(2)

_tag_seq = 0
def next_tag(prefix):
    global _tag_seq
    _tag_seq += 1
    return f"{prefix}_{os.getpid()}_{_tag_seq}"

def recvuntil(c, em, dl):
    buf = b""; t = time.time() + dl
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
            if em in buf:
                break
        except socket.timeout:
            continue
        except OSError:
            break
    return buf

def run_framed(c, cmd, prefix, dl=20):
    tag = next_tag(prefix)
    sl = f"@@S_{tag}@@".encode()
    el = f"@@E_{tag}@@".encode()
    line = f"_MA=@@; _MB=@@; echo ${{_MA}}S_{tag}${{_MB}}; {cmd}; echo ${{_MA}}E_{tag}${{_MB}}\n"
    try:
        c.sendall(line.encode())
    except OSError:
        return ""
    blob = recvuntil(c, el, dl)
    i = blob.rfind(sl)
    j = blob.find(el, i + len(sl)) if i >= 0 else -1
    if i < 0 or j < 0:
        return ""
    return blob[i + len(sl):j].decode("utf-8", "replace")

def hu_md5(c, p):
    qp = shlex.quote(p)
    out = run_framed(c, f"(md5sum < {qp}) 2>/dev/null | cut -d' ' -f1", "md5", dl=20)
    m = re.search(r'(?:^|\s)([0-9a-fA-F]{32})(?:\s|$)', out)
    return m.group(1).lower() if m else None

def hu_size(c, p):
    qp = shlex.quote(p)
    out = run_framed(c, f"echo SZ=$( (wc -c < {qp}) 2>/dev/null | tr -d ' \\t\\r\\n' )", "sz", dl=20)
    m = re.search(r'SZ=(\d+)', out)
    return int(m.group(1)) if m else 0

def pull_one(c, path):
    base = os.path.basename(path) or re.sub(r'\W', '_', path)
    qp = shlex.quote(path)
    want = hu_md5(c, path)
    if not want:
        print(f"[pull] {path}: MISSING on HU", flush=True); return False
    size = hu_size(c, path); dl = max(60, int(size / 15000) + 40)
    safe_base = re.sub(r'\W', '_', base)
    print(f"[pull] {base}: {size}B md5={want} (timeout {dl}s)", flush=True)
    for att in range(1, RETRIES + 1):
        tag = next_tag(safe_base)
        Sl = ("@@S_" + tag + "@@").encode(); El = ("@@E_" + tag + "@@").encode()
        # markers from shell vars -> literal sentinel only in OUTPUT, not the echoed command
        cmd = f"_MA=@@; _MB=@@; echo ${{_MA}}S_{tag}${{_MB}}; (base64 < {qp}) 2>/dev/null; echo ${{_MA}}E_{tag}${{_MB}}\n"
        try:
            c.sendall(cmd.encode())
        except OSError as e:
            print(f"[pull] {base}: attempt {att}/{RETRIES} send failed ({e})", flush=True)
            return False
        blob = recvuntil(c, El, dl)
        i = blob.rfind(Sl); j = blob.find(El, i + len(Sl)) if i >= 0 else -1
        if i < 0 or j < 0:
            print(f"[pull] {base}: attempt {att}/{RETRIES} markers missing ({len(blob)}B)", flush=True)
            if not blob:
                return False
            continue
        body = blob[i + len(Sl):j].lstrip(b"\r\n").rstrip(b"\r\n")
        try: raw = base64.b64decode(b"".join(body.split()))
        except Exception as e:
            print(f"[pull] {base}: attempt {att} decode fail {e}", flush=True); continue
        got = hashlib.md5(raw).hexdigest()
        if got == want:
            out_path = os.path.join(OUT, base)
            with open(out_path, "wb") as fh:
                fh.write(raw)
            print(f"[pull] {base}: OK {len(raw)}B md5={got} -> {out_path}", flush=True)
            if DELETE_AFTER_PULL:
                run_framed(c, f"rm -f -- {qp} 2>/dev/null", "rm", dl=15)
            return True
        print(f"[pull] {base}: attempt {att} MD5 MISMATCH got={got} ({len(raw)}B) -> retry", flush=True)
    print(f"[pull] {base}: FAILED after {RETRIES} attempts", flush=True); return False

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind((BIND_HOST, PORT))
except Exception as e: print(f"[pull] bind {BIND_HOST}:{PORT} failed: {e} (another listener up?)"); sys.exit(3)
s.listen(1); s.settimeout(WAIT)
print(f"[pull] waiting {WAIT}s for root-channel on {BIND_HOST}:{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout:
    print(f"[pull] NO root-channel connect in {WAIT}s — is the channel up (setup.sh READY)?"); s.close(); sys.exit(1)
try:
    print(f"[pull] root-channel {a}; id: {run_framed(c, 'id', 'id', dl=15).strip()[-50:]}", flush=True)
    ok = 0
    for f in files:
        if pull_one(c, f): ok += 1
    print(f"[pull] DONE {ok}/{len(files)} -> {OUT} (root-channel left running)", flush=True)
finally:
    try: c.close()
    except OSError: pass
    try: s.close()
    except OSError: pass
sys.exit(0 if ok == len(files) else 4)
