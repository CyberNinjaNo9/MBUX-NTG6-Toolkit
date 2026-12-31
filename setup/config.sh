#!/bin/bash
# config.sh — SINGLE SOURCE OF TRUTH for the whole toolkit (network + machinery paths + Pi dirs).
# Sourced by setup/ scripts, by utils/ scripts, and by the mod configs — so HU/PI/PORT and friends
# are defined exactly ONCE here. Mod-specific constants live with the mod (e.g.
# mods/carplay-fullscreen/config.sh, which sources this file first).
#   from a subdir:  KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/.../setup/config.sh"
#   setup.sh (root):  . "$(dirname "$0")/config.sh"
SETUP="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"   # the dir holding THIS file (= setup/)
KIT="${KIT:-$SETUP}"   # back-compat: setup scripts use $KIT as the setup/ dir

# --- network ---
HU=192.168.42.1          # head unit (static, silent, answers ARP only)
PI=192.168.42.50         # this Pi USB gadget
DEV=usb0
PORT=4004                # HU->Pi dial-back port (whitelisted via gcf/payloads)
GCF_PORT=2021            # HU GCF command-injection port (single slot — fire once, never poll)

# --- where artifacts land on the Pi (audit log uses $MBTK_CHANGELOG, default ~/mbtk_changelog) ---
ARTIFACTS="${ARTIFACTS:-$HOME/mbtk_artifacts}"

# --- functional-area dirs (anchored to setup/, not the caller's $KIT) ---
NCM="$SETUP/ncm"
GCF="$SETUP/gcf"
PAYLOADS="$GCF/payloads"
PWN="$SETUP/pwnkit"
BIN="$PWN/bin"   # pwnkit binaries, built by pwnkit/src/build_pwnkit.sh (not shipped, not md5-gated)
