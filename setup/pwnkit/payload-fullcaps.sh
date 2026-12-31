#!/bin/sh
# payload-fullcaps.sh — runs in a FULL-CAPS root context (systemd-run transient unit). It writes ONLY
# the full-caps proof (fc_caps.txt), which pivot-channel.sh reads to gate standing up the channel.
# No RE dumps here — pull any file you want for reverse engineering deliberately, with utils/pull.sh.
# Self-contained, exits 0 (clean oneshot). Does NOT nc anything itself.

OUT=/var/opt/swmp/mbtk/fc
mkdir -p "$OUT" 2>/dev/null

# PROVE full caps — expect DAC_OVERRIDE(1)+MAC_OVERRIDE(32) present (CapEff ~ full).
{ echo "=== fc_payload $(date 2>/dev/null) ==="; id; grep -E 'Cap(Inh|Prm|Eff|Bnd|Amb)' /proc/self/status; } > "$OUT/fc_caps.txt" 2>&1
exit 0
