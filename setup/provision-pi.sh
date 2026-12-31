#!/bin/bash
# provision-pi.sh — ONE-TIME prep of a fresh Raspberry Pi to run this toolkit. Run ON THE PI.
# Idempotent: safe to re-run. Does NOT touch the car — only prepares the Pi + verifies artifacts.
#   bash setup/provision-pi.sh
set -u
SETUP="$(cd "$(dirname "$0")" && pwd)"; TKIT="$(cd "$SETUP/.." && pwd)"
echo "=== Toolkit — Pi provisioning ==="
echo "toolkit at: $TKIT"

echo "-- 1. dependencies --"
need="python3 nc base64 ip md5sum sudo getfattr setfattr"
miss=""
for t in $need; do command -v "$t" >/dev/null 2>&1 || miss="$miss $t"; done
if [ -n "$miss" ]; then
  echo "  missing:$miss"
  echo "  installing (apt)…"; sudo apt-get update -y >/dev/null 2>&1
  sudo apt-get install -y python3 netcat-openbsd coreutils iproute2 attr >/dev/null 2>&1 || echo "  (apt failed — install$miss manually)"
else echo "  all present"; fi
# passwordless sudo (needed for fuser -k / ip neigh / gadget)
sudo -n true 2>/dev/null && echo "  passwordless sudo OK" || echo "  WARN: passwordless sudo not set (visudo: '$USER ALL=(ALL) NOPASSWD:ALL')"

echo "-- 2. USB gadget (dwc2) --"
CFG=/boot/firmware/config.txt; [ -f "$CFG" ] || CFG=/boot/config.txt
if grep -q '^dtoverlay=dwc2' "$CFG" 2>/dev/null; then echo "  dwc2 overlay present in $CFG"
else echo "  ADD 'dtoverlay=dwc2' to $CFG then REBOOT:  echo dtoverlay=dwc2 | sudo tee -a $CFG"; fi
lsmod 2>/dev/null | grep -q dwc2 && echo "  dwc2 module loaded" || echo "  (dwc2 not loaded yet — reboot after adding the overlay)"
grep -q 'libcomposite' /etc/modules 2>/dev/null && echo "  libcomposite in /etc/modules" || echo "  (libcomposite loads on demand via gadget-up.sh)"

echo "-- 3. toolkit placement --"
echo "  recommended: this tree lives under /home/$USER/ and is reachable as \$TKIT ($TKIT)"
chmod +x "$SETUP"/*.sh "$SETUP"/ncm/*.sh "$SETUP"/gcf/*.sh "$SETUP"/pwnkit/*.sh "$SETUP"/pwnkit/src/*.sh "$TKIT"/utils/*.sh "$TKIT"/mods/*/*.sh 2>/dev/null
# config.sh files are sourced, not executed — keep them non-exec so provisioning leaves no git mode diff
chmod a-x "$SETUP"/config.sh "$TKIT"/mods/*/config.sh 2>/dev/null
echo "  marked scripts executable"

echo "-- 4. exploit-artifact + preflight check (no car needed for this part) --"
bash "$SETUP/ncm/preflight.sh" 2>&1 | grep -E 'present|MISSING|aarch64|thrift|VERDICT|FAIL' || true

echo
echo "=== NEXT ==="
echo "  at the car (Pi plugged into the HU USB):  DETACH=1 bash $SETUP/setup.sh   # -> STATE=READY (full-caps root on :4004)"
echo "  then:  bash $TKIT/utils/pull.sh <hu_path...>   |   bash $TKIT/mods/carplay-fullscreen/fullscreen.sh status"
