import socket, os, time, shlex
# dlt_grep.py — CAPABLE half of the SysAct live state via DLT, over the root-channel (root shell) (NO :2021).
# Ghidra: app-CPU runs `dlt-daemon -c /run/variant/etc/dlt.conf`. So we read dlt.conf FIRST to learn
# whether OFFLINE trace storage is enabled + its path, then grep SysAct's boot TOS-merge log lines:
#   "Error ... not all subsystems were found in TOS"   (whole-apply abort)
#   "Subsystem not present in stored list. Ignoring. Name=<name>"   (offending subsystem, NAMED)
#   "Capable changed, setting to :<bool>" / "Activation date changed to:"   (per-subsystem live capable)
# ASCII payloads survive grep -a inside binary .dlt files. If offline storage is OFF, the ring is
# volatile and the boot lines are gone -> fall back to a live dlt-receive capture across a re-merge.
BIND_HOST = os.environ.get("BIND_HOST", "0.0.0.0")
PORT = int(os.environ.get("PORT", "4004"))
WAIT = int(os.environ.get("WAIT", "90"))
DLT_CONF = os.environ.get("DLT_CONF", "/run/variant/etc/dlt.conf")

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

def run(c, cmd, tag, dl=60):
    S, E = f"@@RS_{tag}@@", f"@@RE_{tag}@@"
    try:
        c.sendall(f"_MA=@@; _MB=@@; echo ${{_MA}}RS_{tag}${{_MB}}; {cmd}; echo ${{_MA}}RE_{tag}${{_MB}}\n".encode())
    except OSError as e:
        return f"(send failed: {e})"
    b = recvu(c, E, dl); i = b.rfind(S); j = b.find(E, i + len(S)) if i >= 0 else -1
    return b[i + len(S):j] if (i >= 0 and j >= 0) else f"(markers missing: {b[-200:]})"

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try: s.bind((BIND_HOST, PORT))
except Exception as e: print(f"[dlt] bind {BIND_HOST}:{PORT} failed: {e}"); raise SystemExit(4)
s.listen(1); s.settimeout(WAIT)
print(f"[dlt] waiting {WAIT}s for root-channel on {BIND_HOST}:{PORT} ...", flush=True)
try: c, a = s.accept()
except socket.timeout: print("[dlt] NO root-channel connect — is setup.sh READY?"); s.close(); raise SystemExit(1)
try:
    qconf = shlex.quote(DLT_CONF)
    print(f"[dlt] root-channel {a}; id:{run(c,'id',f'id_{os.getpid()}').strip()[-40:]}", flush=True)

    # 1. read dlt.conf (authoritative: offline storage on/off + path) + the trace mount
    print("\n[dlt] === dlt.conf (offline storage config) + /mnt/trace ===", flush=True)
    print(run(c,
        f"CONF={qconf}; echo \"conf=$CONF\"; "
        "grep -iE 'offline|storage|trace|directory|path' \"$CONF\" 2>/dev/null; "
        "echo '-- /mnt/trace --'; ls -la /mnt/trace/ 2>/dev/null | head -n 20; "
        "ls -la /mnt/trace/telelog 2>/dev/null | head",
        f"conf_{os.getpid()}", 50).strip(), flush=True)

    # 2. grep the merge lines across: dlt.conf offline dir(s) + /mnt/trace + common dlt dirs + any *.dlt
    MERGE = r'not present in stored list|not all subsystems were found in TOS|Capable changed|Activation date changed|found in TOS'
    print("\n[dlt] === SysAct TOS-merge lines (grep -a) ===", flush=True)
    print(run(c,
        f"CONF={qconf}; "
        "_FLIST=\"/tmp/.dlt_files_$$\"; "
        "{ (tr -d '\\r' < \"$CONF\") 2>/dev/null "
        "  | sed 's/#.*//' "
        "  | grep -iE '^[[:space:]]*[^=]*(OfflineTraceDirectory|OfflineLogfileStoragePath|Directory|Path)[^=]*=' "
        "  | sed 's/^[^=]*=//; s/^[[:space:]]*//; s/[[:space:]]*$//'; "
        "  printf '%s\\n' /mnt/trace /mnt/trace/telelog /var/dlt /var/log/dlt; "
        "  for _vd in /var/opt/*/dlt*; do [ -e \"$_vd\" ] && printf '%s\\n' \"$_vd\"; done; "
        "} | while IFS= read -r d; do "
        "  [ -n \"$d\" ] && [ -e \"$d\" ] && find \"$d\" -maxdepth 4 \\( -iname '*.dlt' -o -iname 'dlt*.log' \\) 2>/dev/null; "
        "done | sort -u > \"$_FLIST\"; "
        "echo \"candidate files:\"; head -n 30 \"$_FLIST\"; echo '----'; "
        f"while IFS= read -r f; do [ -n \"$f\" ] || continue; m=$(grep -aiE '{MERGE}' -- \"$f\" 2>/dev/null); [ -n \"$m\" ] && {{ printf '### %s\\n' \"$f\"; printf '%s\\n' \"$m\" | tail -n 40; }}; done < \"$_FLIST\"; "
        "rm -f \"$_FLIST\"; "
        "echo '-- end (empty => offline storage off / volatile ring => need live dlt-receive across a re-merge) --'",
        f"grep_{os.getpid()}", 120).strip(), flush=True)

    print("\n[dlt] done. 'Subsystem not present...Name=X' => X missing from TOS (check DASHCAM/CARPLY_WF).", flush=True)
    print("[dlt] 'Capable changed, setting to :<bool>' => that subsystem's live capable. If nothing found, see the conf", flush=True)
    print("[dlt] output above: offline storage is likely OFF -> capture live with dlt-receive across a reboot/SysAct restart.", flush=True)
finally:
    try: c.close()
    except OSError: pass
    try: s.close()
    except OSError: pass
