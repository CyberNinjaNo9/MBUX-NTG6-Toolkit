#!/bin/bash
set -u
sudo ip neigh del 192.168.42.1 dev usb0 2>/dev/null
echo "dropped stale ARP; relearning new MAC + polling :2021 (up to ~8min)"
for i in $(seq 1 48); do
  MAC=$(ip neigh show 192.168.42.1 dev usb0 2>/dev/null | grep -oE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | head -1)
  if [ -n "$MAC" ]; then sudo ip neigh replace 192.168.42.1 lladdr "$MAC" dev usb0 2>/dev/null; fi
  if timeout 3 bash -c "echo > /dev/tcp/192.168.42.1/2021" 2>/dev/null; then echo "2021 OPEN at $((i*10))s MAC=$MAC"; exit 0; fi
  # nudge: send a packet to prompt HU ARP/traffic so neigh populates
  timeout 1 bash -c "echo > /dev/udp/192.168.42.1/67" 2>/dev/null
  [ $((i%6)) -eq 0 ] && echo "  $((i*10))s refused (MAC=${MAC:-none})"
  sleep 10
done
echo "NO_RECOVERY_8min MAC=$(ip neigh show 192.168.42.1 dev usb0 | grep -oE '([0-9a-f]{2}:){5}[0-9a-f]{2}')"
exit 1
