#!/bin/bash
# preflight.sh — Readiness check. Gadget/usb0, toolchain, exploit artifacts, toolkit files,
# and ARP-pin the HU. Auto-fixes dnsmasq + ARP. SAFE: ARP ping only, NEVER touches :2021.
# Prints a single READY / NOT-READY verdict.
set -u
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/config.sh"   # KIT = setup/
TK="$(cd "$KIT/.." && pwd)"                                   # TK  = toolkit root (utils/ mods/)
FAIL=0; WARN=0
ok(){ echo "  [OK]   $*"; }; bad(){ echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }; warn(){ echo "  [WARN] $*"; WARN=$((WARN+1)); }

echo "=== preflight $(date) (uptime $(cut -d. -f1 /proc/uptime 2>/dev/null)s) ==="

echo "-- gadget / usb0 --"
[ -n "$(cat /sys/kernel/config/usb_gadget/g1/UDC 2>/dev/null)" ] && ok "gadget g1 bound" || bad "gadget not bound -> ncm/gadget-up.sh"
ip -br addr show "$DEV" 2>/dev/null | grep -q "$PI" && ok "usb0 up ($PI)" || bad "usb0 missing $PI -> ncm/gadget-up.sh"

echo "-- toolchain --"
for t in nc python3 base64 ip sudo ping md5sum; do command -v "$t" >/dev/null 2>&1 && ok "$t" || bad "$t MISSING"; done

echo "-- exploit artifacts (presence only; not md5-gated) --"
for f in "$BIN/pwnkit-launcher" "$BIN/pwnkit-gconv.so"; do
  [ -s "$f" ] && ok "$(basename "$f") present" || bad "$(basename "$f") MISSING -> build it: bash setup/pwnkit/src/build_pwnkit.sh"
done
[ -s "$PWN/payload-fullcaps.sh" ] && ok "payload-fullcaps.sh present" || bad "payload-fullcaps.sh MISSING"

echo "-- toolkit files --"
for f in "$NCM/gadget-up.sh" "$NCM/arp-recover.sh" "$NCM/link-wait.sh" "$GCF/open-dialback.sh" \
         "$PAYLOADS/reverse-shell.nonl" "$PAYLOADS/whitelist-dialback.nonl" "$PAYLOADS/whitelist-inbound.nonl" \
         "$PWN/escalate-driver.py" "$PWN/pivot-fullcaps.sh" "$PWN/pivot-channel.sh" \
         "$PWN/channel-catch.py" "$PWN/run-fullcaps.sh" "$PWN/run-channel.sh" \
         "$TK/utils/pull.sh" "$TK/utils/pull.py" "$TK/utils/hu-run.sh" "$TK/utils/push.sh" \
         "$TK/utils/hu-lib.sh" "$TK/utils/record.sh" \
         "$TK/utils/plant.sh" "$TK/utils/plant.py" "$TK/utils/collect.sh" "$TK/utils/baseline.sh" \
         "$TK/utils/query.sh" "$TK/utils/query.py" "$TK/utils/dlt_grep.py" "$TK/utils/build-probe.sh" \
         "$TK/mods/carplay-fullscreen/fullscreen.sh"; do
  [ -f "$f" ] && ok "$(basename "$f")" || bad "MISSING $f"
done
# thrift_probe is a built artifact (utils/build-probe.sh on the Pi) — warn, don't block
if [ -x "$TK/utils/thrift_probe" ]; then
  case "$(file -b "$TK/utils/thrift_probe" 2>/dev/null)" in *aarch64*) ok "thrift_probe (aarch64)";; *) warn "thrift_probe present but NOT aarch64 -> rebuild (utils/build-probe.sh)";; esac
else warn "thrift_probe not built -> run utils/build-probe.sh (only needed for utils/query.sh)"; fi

echo "-- dnsmasq (optional; HU is static .1) --"
if pgrep -x dnsmasq >/dev/null 2>&1; then ok "dnsmasq running"; else warn "dnsmasq not running (HU static -> non-fatal)"; fi

echo "-- HU link (ARP-triggering ping; NEVER :2021) --"
ping -c2 -W2 "$HU" >/dev/null 2>&1 || true   # HU ignores ICMP but answers ARP
N=$(ip neigh show "$HU" 2>/dev/null)
mac=$(printf '%s' "$N" | grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | head -1)
if [ -n "$mac" ] && printf '%s' "$N" | grep -qiE 'REACHABLE|STALE|DELAY|lladdr'; then
  ok "HU reachable at L2 mac=$mac"
  sudo ip neigh replace "$HU" lladdr "$mac" dev "$DEV" nud permanent && ok "ARP pinned PERMANENT" || warn "pin failed"
else
  bad "HU NOT reachable at L2 (neigh=[$N]) -> booting/down; run ncm/link-wait.sh, do NOT bounce"
fi

echo "=== VERDICT ==="
if [ "$FAIL" -eq 0 ]; then echo "READY ($WARN warn). Fire: STANDBY=1 bash $KIT/setup.sh"; exit 0
else echo "NOT READY: $FAIL blocking, $WARN warn. Fix the [FAIL] lines."; exit 1; fi
