#!/bin/sh
# fc_payload.sh — runs in a FULL-CAPS root context (either `systemd-run fc_payload.sh`, or
# bind-mounted over a benign oneshot's ExecStart and respawned by systemd PID1). With zero
# CapabilityBoundingSet on this HU, a root service gets the FULL cap set → CAP_DAC_OVERRIDE +
# CAP_MAC_OVERRIDE → bypasses BOTH DAC and SMACK → read/write anything.
#
# Self-contained, exits 0 (clean oneshot). Stages outputs to /var/opt/swmp/mbtk/fc (persistent
# /var, world-readable so the later phone-shell pull can grab them). Does NOT nc anything itself.
#
# GATING: the HARVEST (reads) is non-destructive and always runs. The carplay25.ini IN-PLACE WRITE
# (the persistent fullscreen edit) runs ONLY if /tmp/.fc_p1_go exists — the operator stages that
# file ONLY on the user's explicit go. No gate file => read-only run.

OUT=/var/opt/swmp/mbtk/fc
mkdir -p "$OUT" 2>/dev/null

# (a) PROVE full caps — expect DAC_OVERRIDE(1)+MAC_OVERRIDE(32) now present (CapEff should be ~full)
{ echo "=== fc_payload $(date 2>/dev/null) ==="; id; grep -E 'Cap(Inh|Prm|Eff|Bnd|Amb)' /proc/self/status; } > "$OUT/fc_caps.txt" 2>&1

# (b) HARVEST the DAC-blocked RE targets — NOW readable with full caps. base64 + size + md5 each.
> "$OUT/fc_harvest.txt"
harvest() {
  [ -f "$1" ] || return
  base64 "$1" > "$OUT/$(echo "$1" | tr '/' '_').b64" 2>/dev/null \
    && echo "OK  $1  $(wc -c < "$1")B  md5=$(md5sum "$1" 2>/dev/null | cut -d' ' -f1)" >> "$OUT/fc_harvest.txt" \
    || echo "FAIL $1" >> "$OUT/fc_harvest.txt"
}
# known paths
for f in /opt/sys/bin/SysAct /opt/sys/bin/GDVariantCodingService \
         /var/opt/swmp/pss_config.cfg ; do harvest "$f"; done
# name-based locate for the ones whose exact path is uncertain (full caps → traversal OK; scoped)
for n in servicebroker remotevariantcoding persistence.xml carlifeservice.cfg carlife_public_key.pub ; do
  for p in $(find /opt /var/opt -xdev -name "$n" 2>/dev/null | head -3); do harvest "$p"; done
done

# (c) USER-GATED persistent fullscreen (in-place; DAC_OVERRIDE makes the write land on the real file)
if [ -f /tmp/.fc_p1_go ]; then
  TGT=/var/opt/remoteui/configuration/CarPlay/carplay25.ini
  cp "$TGT" "$OUT/carplay25.bak" 2>/dev/null
  sed -i -e 's/^Width=.*/Width=1920/' -e 's/^Height=.*/Height=720/' \
         -e 's/winid=[0-9]*/winid=1920/' -e 's/dstw=[0-9]*/dstw=1920/' -e 's/dsth=[0-9]*/dsth=720/' \
         "$TGT"
  { echo "=== carplay25.ini AFTER in-place write (Physical* must be UNCHANGED = sentinel) ==="; \
    grep -nE '^Width=|^Height=|^PhysicalWidth=|^PhysicalHeight=|VideoURL' "$TGT"; } > "$OUT/carplay25_after.txt" 2>&1
  echo "P1 PERSISTENT in-place write DONE (backup in $OUT/carplay25.bak)" >> "$OUT/fc_harvest.txt"
else
  echo "P1 write SKIPPED (no /tmp/.fc_p1_go gate) — harvest-only run" >> "$OUT/fc_harvest.txt"
fi

chmod -R 0666 "$OUT"/* 2>/dev/null   # so the later phone-shell pull can read them
exit 0
