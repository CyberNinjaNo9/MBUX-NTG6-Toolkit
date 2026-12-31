#!/bin/bash
# build-probe.sh — compile the static thrift_probe for the HU (aarch64) ON THE PI.
# The Pi's default gcc is 32-bit armhf; the HU is aarch64, so use the aarch64 cross-gcc.
# One-time (re-run if thrift_probe.c changes). Output: utils/thrift_probe (checked by preflight).
set -eu
cd "$(cd "$(dirname "$0")" && pwd)"   # build in the dir holding this script (= utils/)
CC="${CC:-aarch64-linux-gnu-gcc}"
if ! command -v "$CC" >/dev/null 2>&1; then
  echo "WARNING: $CC not found (apt install gcc-aarch64-linux-gnu). Falling back to gcc ($(gcc -dumpmachine)) — probably 32-bit, may NOT run on the HU."
  CC=gcc
fi
"$CC" -Wall -Wextra -static -O2 -o thrift_probe thrift_probe.c
chmod +x thrift_probe
echo "built with: $CC"
file thrift_probe 2>/dev/null || true
case "$(file -b thrift_probe 2>/dev/null)" in
  *aarch64*) echo "OK: aarch64 — good for the HU" ;;
  *) echo "!! NOT aarch64 — will likely fail on the HU; install gcc-aarch64-linux-gnu and rebuild." ;;
esac
ls -la thrift_probe
