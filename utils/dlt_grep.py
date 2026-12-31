import socket, os, time
# dlt_grep.py — CAPABLE half of the SysAct live state via DLT, over the root-channel (root shell) (NO :2021).
# Ghidra: app-CPU runs `dlt-daemon -c /run/variant/etc/dlt.conf`. So we read dlt.conf FIRST to learn
# whether OFFLINE trace storage is enabled + its path, then grep SysAct's boot TOS-merge log lines:
#   "Error ... not all subsystems were found in TOS"   (whole-apply abort)
#   "Subsystem not present in stored list. Ignoring. Name=<name>"   (offending subsystem, NAMED)
#   "Capable changed, setting to :<bool>" / "Activation date changed to:"   (per-subsystem live capable)
# ASCII payloads survive grep -a inside binary .dlt files. If offline storage is OFF, the ring is
# volatile and the boot lines are gone -> fall back to a live dlt-receive capture across a re-merge.
PORT = int(os.environ.get("PORT", "4004"))
WAIT = int(os.environ.get("WAIT", "90"))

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

def run(c, cmd, tag, dl=60):
    S, E = "RS_" + tag, "RE_" + tag
    c.sendall(f"echo {S}; {cmd}; echo {E}\n".encode())
    b = recvu(c, E, dl); i = b.rfind(S); j = b.find(E, i + len(S)) if i >= 0 else -1
    return b[i + len(S):j] if (i >= 0 and j >= 0) else f"(markers missing: {b[-200:]})"

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind(("0.0.0.0", PORT))
except Exception as e: print(f"[dlt] bind :{PORT} failed: {e}"); raise SystemExit(4)
s.listen(1); s.settimeout(WAIT)
print(f"[dlt] waiting {WAIT}s for root-channel on :{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout: print("[dlt] NO root-channel connect — is setup.sh READY?"); raise SystemExit(1)
print(f"[dlt] root-channel {a}; id:{run(c,'id','id').strip()[-40:]}", flush=True)

# 1. read dlt.conf (authoritative: offline storage on/off + path) + the trace mount
print("\n[dlt] === dlt.conf (offline storage config) + /mnt/trace ===", flush=True)
print(run(c,
    "CONF=/run/variant/etc/dlt.conf; echo \"conf=$CONF\"; "
    "grep -iE 'offline|storage|trace|directory|path' $CONF 2>/dev/null; "
    "echo '-- /mnt/trace --'; ls -la /mnt/trace/ 2>/dev/null | head -20; "
    "ls -la /mnt/trace/telelog 2>/dev/null | head",
    "conf", 50).strip(), flush=True)

# 2. grep the merge lines across: dlt.conf offline dir(s) + /mnt/trace + common dlt dirs + any *.dlt
MERGE = r'not present in stored list|not all subsystems were found in TOS|Capable changed|Activation date changed|found in TOS'
print("\n[dlt] === SysAct TOS-merge lines (grep -a) ===", flush=True)
print(run(c,
    "CONF=/run/variant/etc/dlt.conf; "
    "DIRS=$(grep -iE 'OfflineTraceDirectory|OfflineLogfileStoragePath|Directory|Path' $CONF 2>/dev/null | sed 's/.*=//' | tr -d ' '); "
    "FILES=$(for d in $DIRS /mnt/trace /mnt/trace/telelog /var/dlt /var/log/dlt /var/opt/*/dlt*; do "
    "  [ -e \"$d\" ] && find \"$d\" -maxdepth 4 \\( -iname '*.dlt' -o -iname 'dlt*.log' \\) 2>/dev/null; done | sort -u); "
    "echo \"candidate files:\"; echo \"$FILES\" | head -30; echo '----'; "
    f"for f in $FILES; do m=$(grep -aiE '{MERGE}' \"$f\" 2>/dev/null); [ -n \"$m\" ] && {{ echo \"### $f\"; echo \"$m\" | tail -40; }}; done; "
    "echo '-- end (empty => offline storage off / volatile ring => need live dlt-receive across a re-merge) --'",
    "grep", 120).strip(), flush=True)

print("\n[dlt] done. 'Subsystem not present...Name=X' => X missing from TOS (check DASHCAM/CARPLY_WF).", flush=True)
print("[dlt] 'Capable changed, setting to :<bool>' => that subsystem's live capable. If nothing found, see the conf", flush=True)
print("[dlt] output above: offline storage is likely OFF -> capture live with dlt-receive across a reboot/SysAct restart.", flush=True)
c.close(); s.close()
