import socket, os, sys, time, datetime
# baseline.py — capture the HU's PRE-CHANGE state at READY (read-only, over root-channel) into the Pi audit log,
# so every later change is diffable/auditable. Run ONCE right after setup.sh READY, before any
# state-changing payload. Makes NO HU changes. Driven by baseline.sh.
BIND_HOST = os.environ.get("BIND_HOST", "0.0.0.0")
PORT = int(os.environ.get("PORT", "4004")); WAIT = int(os.environ.get("WAIT", "90"))
LOGDIR = os.path.expanduser(os.environ.get("MBTK_CHANGELOG", "~/mbtk_changelog")); os.makedirs(LOGDIR, exist_ok=True)
TS = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
OUT = os.path.join(LOGDIR, f"baseline_{TS}.txt")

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

def run(c, cmd, tag, dl=40):
    S, E = f"@@RS_{tag}@@", f"@@RE_{tag}@@"
    try:
        c.settimeout(min(15.0, float(dl)))
        c.sendall(f"_MA=@@; _MB=@@; echo ${{_MA}}RS_{tag}${{_MB}}; {cmd}; echo ${{_MA}}RE_{tag}${{_MB}}\n".encode())
    except OSError as e:
        return False, f"(send failed: {e})"
    b = recvu(c, E, dl); i = b.rfind(S); j = b.find(E, i + len(S)) if i >= 0 else -1
    if i >= 0 and j >= 0:
        return True, b[i + len(S):j]
    return False, f"(markers missing: {b[-160:]})"

# read-only snapshot commands (NOTHING here changes HU state)
SNAP = [
 ("id",                "id"),
 ("uname",             "uname -a"),
 ("RemoteUI md5+size", "md5sum /opt/remoteui/bin/RemoteUI 2>/dev/null; wc -c /opt/remoteui/bin/RemoteUI 2>/dev/null"),
 ("carplay25.ini",     "grep -nE '^Width=|^Height=|^PhysicalWidth=|^PhysicalHeight=|VideoURL' /var/opt/remoteui/configuration/CarPlay/carplay25.ini 2>/dev/null"),
 ("root .ssh (pre-existing keys)", "ls -la /root/.ssh 2>/dev/null; echo '--- authorized_keys ---'; cat /root/.ssh/authorized_keys 2>/dev/null"),
 ("firewall (pre-existing)", "iptables-save 2>/dev/null | head -60; nft list ruleset 2>/dev/null | head -60"),
 ("swmp scratch dirs", "ls -la /var/opt/swmp 2>/dev/null; ls -la /var/opt/swmp/mbtk/fc /var/opt/swmp/mbtk_log 2>/dev/null"),
 ("units (transient)", "systemctl list-units --no-pager 2>/dev/null | grep -iE 'root-channel|mbtk_collect|mbtk_scp' || echo none"),
 ("procs", "ps -ef 2>/dev/null || ps aux 2>/dev/null"),
]

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind((BIND_HOST, PORT))
except Exception as e: print(f"[baseline] bind {BIND_HOST}:{PORT} failed: {e}"); sys.exit(4)
s.listen(1); s.settimeout(WAIT)
print(f"[baseline] waiting {WAIT}s for root-channel on {BIND_HOST}:{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout: print("[baseline] NO root-channel connect — setup.sh READY?"); s.close(); sys.exit(1)
try:
    ok_count = 0
    with open(OUT, "w") as f:
        f.write(f"=== HU PRE-CHANGE BASELINE {TS} (read-only snapshot over root-channel) ===\n")
        for idx, (label, cmd) in enumerate(SNAP):
            ok, out = run(c, cmd, f"b{idx}_{os.getpid()}")
            f.write(f"\n## {label}\n{out.strip()}\n")
            if ok:
                ok_count += 1
                print(f"[baseline] {label}: captured", flush=True)
            else:
                print(f"[baseline] {label}: FAILED", flush=True)
                if out.startswith("(send failed:"):
                    break
    if ok_count < len(SNAP):
        print(f"[baseline] FAIL: only {ok_count}/{len(SNAP)} snapshots captured (not recording BASELINE)", flush=True)
        sys.exit(1)
    # append a CHANGES.log marker
    now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z")
    with open(os.path.join(LOGDIR, "CHANGES.log"), "a") as cl:
        cl.write(f"{now_iso} | BASELINE | pre-change HU snapshot -> {OUT}\n")
    print(f"[baseline] written {OUT} + CHANGES.log marker. This is the 'before' state for audit.", flush=True)
finally:
    try: c.close()
    except OSError: pass
    try: s.close()
    except OSError: pass
