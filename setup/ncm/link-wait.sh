#!/bin/bash
# wait_hu_up.sh — PASSIVE post-ECUReset readiness gate (Pi-side). Run this RIGHT AFTER a
# reset INSTEAD of a UDC bounce. Bouncing a cold-booting HU is what wasted reset 1: the
# HU re-enumerates itself after a reset, and a bounce during that window kills the link.
# This waits for the HU to bring up its OWN network (DHCP lease / ARP neighbor populates),
# then tells you it's safe to pin + fire. ZERO :2021 traffic, ZERO bounce — only local
# neighbor-cache + dnsmasq-lease reads (no packets generated toward the HU).
HUIP=192.168.42.1; DEV=usb0; TIMEOUT=${1:-240}; i=0
echo "[wait_hu_up] post-reset gate: waiting for HU self-enumeration (NO bounce, NO :2021). timeout ${TIMEOUT}s"
while [ "$i" -lt "$TIMEOUT" ]; do
  # This HU is STATIC .1 and SILENT: no DHCP, no ICMP reply, no unsolicited traffic — so
  # pure passive neigh/lease detection MISSES it. Send one ARP-triggering ping (ICMP reply
  # is ignored/expected-to-fail; it's NOT a :2021 touch) so the HU answers at L2 and the
  # neighbor entry resolves to REACHABLE — that L2 answer is the real "HU up" signal.
  ping -c1 -W1 "$HUIP" >/dev/null 2>&1 || true
  N=$(ip neigh show "$HUIP" 2>/dev/null)
  L=$(grep -w "$HUIP" /var/lib/misc/dnsmasq.leases /var/lib/dnsmasq/dnsmasq.leases 2>/dev/null | tail -1)
  mac=$(printf '%s %s' "$N" "$L" | grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | head -1)
  # REACHABLE/STALE/DELAY + an lladdr = HU answered ARP = up (even if silent/static); or a DHCP lease.
  if [ -n "$L" ] || { [ -n "$mac" ] && printf '%s' "$N" | grep -qiE 'REACHABLE|STALE|DELAY|lladdr'; }; then
    echo "[wait_hu_up] HU_UP after ${i}s  mac=$mac"
    echo "  neigh=[$N]  lease=[$L]"
    echo "  -> SAFE TO PROCEED: pin it (ip neigh replace $HUIP lladdr $mac dev $DEV nud permanent) then FIRE PROMPTLY on the fresh link. DO NOT UDC-bounce."
    exit 0
  fi
  sleep 5; i=$((i+5))
  [ $((i%30)) -eq 0 ] && echo "  ${i}s: not up yet (neigh=[$N])"
done
echo "[wait_hu_up] TIMEOUT ${TIMEOUT}s — HU never brought up its net. neigh=[$(ip neigh show "$HUIP" 2>/dev/null)]"
echo "  -> HU host-side did not recover. Another reset is the lever (budget), NOT a bounce."
exit 1
