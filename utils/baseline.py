import socket, os, sys, time, datetime
# baseline.py — capture the HU's PRE-CHANGE state at READY (read-only, over root-channel) into the Pi audit log,
# so every later change is diffable/auditable. Run ONCE right after setup.sh READY, before any
# state-changing payload. Makes NO HU changes. Driven by baseline.sh.
PORT = int(os.environ.get("PORT", "4004")); WAIT = int(os.environ.get("WAIT", "90"))
LOGDIR = os.path.expanduser(os.environ.get("MBTK_CHANGELOG", "~/mbtk_changelog")); os.makedirs(LOGDIR, exist_ok=True)
TS = datetime.datetime.utcnow().strftime("%Y%m%dT%H%M%SZ")
OUT = os.path.join(LOGDIR, f"baseline_{TS}.txt")

def recvu(c, em, dl):
    c.settimeout(5); buf=b""; emb=em.encode(); t=time.time()+dl
    while time.time()<t:
        try:
            d=c.recv(262144)
            if d:
                buf+=d
                if emb in buf: break
            else: time.sleep(0.1)
        except socket.timeout: continue
        except Exception: time.sleep(0.1)
    return buf.decode("utf-8","replace")
def run(c, cmd, tag, dl=40):
    S,E="RS_"+tag,"RE_"+tag; c.sendall(f"echo {S}; {cmd}; echo {E}\n".encode())
    b=recvu(c,E,dl); i=b.rfind(S); j=b.find(E,i+len(S)) if i>=0 else -1
    return b[i+len(S):j] if (i>=0 and j>=0) else f"(markers missing: {b[-160:]})"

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

s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
try: s.bind(("0.0.0.0",PORT))
except Exception as e: print(f"[baseline] bind :{PORT} failed: {e}"); sys.exit(4)
s.listen(1); s.settimeout(WAIT)
print(f"[baseline] waiting {WAIT}s for root-channel on :{PORT} ...", flush=True)
try: c,a=s.accept()
except socket.timeout: print("[baseline] NO root-channel connect — setup.sh READY?"); sys.exit(1)
with open(OUT,"w") as f:
    f.write(f"=== HU PRE-CHANGE BASELINE {TS} (read-only snapshot over root-channel) ===\n")
    for label, cmd in SNAP:
        out = run(c, cmd, "b")
        f.write(f"\n## {label}\n{out.strip()}\n")
        print(f"[baseline] {label}: captured", flush=True)
# append a CHANGES.log marker
with open(os.path.join(LOGDIR,"CHANGES.log"),"a") as cl:
    cl.write(f"{datetime.datetime.utcnow().isoformat()}Z | BASELINE | pre-change HU snapshot -> {OUT}\n")
print(f"[baseline] written {OUT} + CHANGES.log marker. This is the 'before' state for audit.", flush=True)
c.close(); s.close()
