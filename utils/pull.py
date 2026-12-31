import socket, os, sys, time, hashlib, base64, re
# pull.py — STABLE HU->Pi file pull over the live root-channel full-caps channel. NO :2021.
# Hardened against the two failure modes seen on-car:
#  * CORRUPTION/timeout: per-file md5 verify (HU vs decoded) + auto-retry; markers are built from
#    shell VARS (A=@@;B=@@) so the literal sentinel appears ONLY in real output, never in the
#    interactive shell's echoed command line (the bug that gave 75B stubs); rfind() takes the last
#    marker; read timeout scales with file size. This is the technique that pulled 8/8 md5-verified.
#  * HANG: bounded accept (WAIT) — if no root-channel dials in, it exits with a clear message, never blocks.
# Rides the channel setup.sh already stood up; leaves root-channel running.
PORT    = int(os.environ.get("PORT", "4004"))
OUT     = os.path.expanduser(os.environ.get("OUT", "~/mbtk_artifacts"))
WAIT    = int(os.environ.get("WAIT", "90"))
RETRIES = int(os.environ.get("RETRIES", "3"))
os.makedirs(OUT, exist_ok=True)
files = [a for a in sys.argv[1:] if a]
if not files:
    print("usage: pull.py <hu_path> [hu_path...]   (env: OUT WAIT RETRIES PORT)"); sys.exit(2)

def recvuntil(c, em, dl):
    c.settimeout(5); buf = b""; t = time.time() + dl
    while time.time() < t:
        try:
            d = c.recv(262144)
            if d:
                buf += d
                if em in buf: break
            else: time.sleep(0.1)
        except socket.timeout: continue
        except Exception: time.sleep(0.1)
    return buf

def ask(c, cmd, dl=20):
    c.sendall((cmd + "\n").encode()); time.sleep(1.2); c.settimeout(4); out = b""; t = time.time() + dl
    while time.time() < t:
        try:
            d = c.recv(65536)
            if not d: break
            out += d
        except Exception: break
    return out.decode("utf-8", "replace")

def hu_md5(c, p):
    m = re.search(r'\b([0-9a-f]{32})\b', ask(c, f"md5sum '{p}' 2>/dev/null")); return m.group(1) if m else None
def hu_size(c, p):
    m = re.search(r'SZ=(\d+)', ask(c, f"echo SZ=$(wc -c < '{p}' 2>/dev/null)")); return int(m.group(1)) if m else 0

def pull_one(c, path):
    base = os.path.basename(path) or re.sub(r'\W', '_', path)
    want = hu_md5(c, path)
    if not want:
        print(f"[pull] {path}: MISSING on HU", flush=True); return False
    size = hu_size(c, path); dl = max(60, int(size / 15000) + 40)
    tag = re.sub(r'\W', '_', base); Sl = ("@@S_"+tag+"@@").encode(); El = ("@@E_"+tag+"@@").encode()
    print(f"[pull] {base}: {size}B md5={want} (timeout {dl}s)", flush=True)
    for att in range(1, RETRIES + 1):
        # markers from shell vars -> literal sentinel only in OUTPUT, not the echoed command
        cmd = ("A=@""@; B=@""@; echo ${A}S_"+tag+"${B}; base64 '"+path+"' 2>/dev/null; echo ${A}E_"+tag+"${B}\n")
        c.sendall(cmd.encode())
        blob = recvuntil(c, El, dl)
        i = blob.rfind(Sl); j = blob.find(El, i + len(Sl)) if i >= 0 else -1
        if i < 0 or j < 0:
            print(f"[pull] {base}: attempt {att}/{RETRIES} markers missing ({len(blob)}B)", flush=True); continue
        body = blob[i + len(Sl):j].lstrip(b"\r\n").rstrip(b"\r\n")
        try: raw = base64.b64decode(b"".join(body.split()))
        except Exception as e:
            print(f"[pull] {base}: attempt {att} decode fail {e}", flush=True); continue
        got = hashlib.md5(raw).hexdigest()
        if got == want:
            open(os.path.join(OUT, base), "wb").write(raw)
            print(f"[pull] {base}: OK {len(raw)}B md5={got} -> {OUT}/{base}", flush=True); return True
        print(f"[pull] {base}: attempt {att} MD5 MISMATCH got={got} ({len(raw)}B) -> retry", flush=True)
    print(f"[pull] {base}: FAILED after {RETRIES} attempts", flush=True); return False

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind(("0.0.0.0", PORT))
except Exception as e: print(f"[pull] bind :{PORT} failed: {e} (another listener up?)"); sys.exit(3)
s.listen(1); s.settimeout(WAIT)
print(f"[pull] waiting {WAIT}s for root-channel on :{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout:
    print(f"[pull] NO root-channel connect in {WAIT}s — is the channel up (setup.sh READY)?"); sys.exit(1)
print(f"[pull] root-channel {a}; id: {ask(c,'id').strip()[-50:]}", flush=True)
ok = 0
for f in files:
    if pull_one(c, f): ok += 1
print(f"[pull] DONE {ok}/{len(files)} -> {OUT} (root-channel left running)", flush=True)
c.close(); s.close()
sys.exit(0 if ok == len(files) else 4)
