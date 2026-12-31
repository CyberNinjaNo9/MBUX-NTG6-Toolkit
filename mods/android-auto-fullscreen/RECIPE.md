# RECIPE — Android Auto fullscreen

Mechanics are identical to the *proven* CarPlay lever B, which is why this is trusted enough to
stage — but no byte has hit the HU for AA yet. Mark every result PROVISIONAL until a car test.

This is the **binary route** (recommended for us). The config-route alternative is at the bottom.

---

## 0. The site

AA stream geometry is emitted by, inside `/opt/remoteui/bin/RemoteUI` (same ELF as CarPlay lever B):

```
rmui::device::android::CVideoResolution720P::generateStreamConfigurationImpl
```
It's a `switch(DisplayType enum)` — the **same coded DisplayType** that drives the CarPlay selector.
`w1 = [x21,#0x8]` (the enum); it writes W/H into the stream-config struct (`[x0,#0x10]=W`,
`[x0,#0x14]=H`, also `[x19,#8]/[x19,#0xc]`) per case:

| DisplayType enum | resolution | width site | height site |
|---|---|---|---|
| 0 | 960×540  | `0x47a398` | `0x47a39c` |
| 1 | 1280×720 | `0x47a3a8` | `0x47a3ac` (h already 720 → width-only) |
| **2** | **1280×704** | **`0x47a3e0`** | **`0x47a3e4`** |

**Our unit hits enum 2** (same DisplayType as CarPlay), so lever-B here is **WIDTH + HEIGHT**
(704→720), not width-only. Max width any case emits is 1280 → **AA is natively 1280-clamped, not
1920.** It needs the patch.

---

## 1. The patch (our `efd5f66e` build) — enum-2 pair

| offset | instr | from → to | bytes (LE) | b64 |
|---|---|---|---|---|
| `0x47a3e0` (4694496) | `mov w2,#imm` | `1280 → 1920` | `02 a0 80 52` → `02 f0 80 52` | `AvCAUg==` |
| `0x47a3e4` (4694500) | `mov w1,#imm` | `704 → 720`   | `01 58 80 52` → `01 5a 80 52` | `AVqAUg==` |

Byte transforms verified against the `MOVZ W<d>,#N` encoder (`0x52800000 | (N<<5) | d`); note the
**Rd differs** from CarPlay's pair (AA width is `w2`/d=2; AA height is `w1`/d=1). The height new-bytes
`01 5a 80 52` happen to equal CarPlay's height patch (both `#720`, d=1) — coincidence, not shared site.

**Build-agnostic variant** (what `msg153` actually does — covers any enum): bump **every** width
immediate `{0x500=1280, 0x3c0=960} → 0x780=1920` and **every** height `{0x21c=540, 0x2c0=704} →
0x2d0=720` across all three cases. Minimal-for-our-panel is just the enum-2 pair above; the
all-cases version is safer if you can't confirm the enum on-car.

---

## 2. Touch — NO second patch

`CVideoResolution720P::generateTouchScreenOffsetImpl` (string `0xcbe605`, fn ~`0x47a440–0x47a59x`,
switch `0x47a4f8`): the enum-1/2 branch writes a **(0,0)** offset (`str xzr,[x21,#-0x10]!` +
`str xzr,[x29,#0x40]`) and delegates scaling to `CDeviceHandler::StateMachine`. **There are no
hardcoded offset immediates** — touch scaling derives from the *advertised* stream resolution, not a
baked-in 1280. So after the width/height bump, touch stays aligned **iff** AA normalizes touch coords
to the advertised res (standard for projection), and since advertised = panel = 1920×720 that's the
clean 1:1 case.

→ **Nothing to pre-stage for touch.** One on-car check only: after the bump, tap a corner icon and
confirm the hit lands. (The desync you'd guard against only appears if touch were mapped against a
fixed 1280 elsewhere — SP PKG sees no such constant in this function.)

---

## 3. Porting to a different build (`54eb50bd…` is OUR build-id; `efd5f66e` its md5)

The offsets in §1 are for **`efd5f66e` only** — the binary is stripped, so **do NOT port raw
offsets** (Dr.Binary's `msg139` hardcoded-offset script already mismatches other builds). Use the
**string-anchor method** (`msg153`), same workflow as `../carplay-fullscreen/RECIPE.md` §2 Method B:

1. Find the `.rodata` string `"VideoResolution720P::generateStreamConfigurationImpl"`.
2. Resolve the function via its `adrp`+`add` xref (log line references the string).
3. Walk the `switch` and rewrite every resolution `MOVZ` immediate per the transform in §1.
4. Recompute offsets/bytes/md5 and (if wiring into scripts) feed them as the AA constants.

Encoder/decoder: reuse the Python in `../carplay-fullscreen/RECIPE.md` §3 (identical `MOVZ`
encoding), just pass the AA `N`/`d` values.

---

## 4. Running it (reuse the CarPlay scripts — do not write new ones)

The CarPlay `hu_test.sh`/`hu_persist.sh` are generic 4-byte patchers driven by config constants
(`FS_OFF1/2`, `*_B64`, md5 gates). To apply AA lever-B, run that same machinery with the **AA
offsets/bytes** substituted — e.g. export an AA constant set and point `fullscreen.sh` at it, or add
an `aap` mode. Because it's the **same RemoteUI binary**, you can patch the CarPlay window pair *and*
the AA pair in a single on-disk `remount-rw → cp+caps+patch → atomic mv → remount-ro` write (the
proven CarPlay persist path). The md5-stock gate must be updated to the combined-patch md5 if you do
both at once.

**Order for a first AA run:**
1. `status` — confirm on-disk RemoteUI is stock (`efd5f66e`) and read bytes at `0x47a3e0/0x47a3e4`.
2. `test` (bind-mount a `/tmp` patched copy) — **non-persistent**, reverts on reboot.
3. Unplug Pi → start an AA session → confirm it fills the panel + corner-tap touch check.
4. Only then `persist`.

---

## 5. Alternative: config route (`aap39.ini` anamorphic) — NOT recommended for us

MCHU6 tool's route. Writes `/var/opt/remoteui/configuration/AndroidAuto/aap39.ini` (version-suffixed;
the factory base `aap.ini` is on RO `/opt`). Keys the vendor changes: **`displayWidth`, `density`,
`pixelAspectRatio`** (NOT `displayPosX`). The anamorphic model: factory `1280/360/300/1.5` → full
`1920/240/200/1.0` — `pixelAspectRatio 1.5→1.0` stretches the native-1280 stream to fill 1920.

Two reasons we prefer the binary route:
- **Render quality:** anamorphic = stretched 1280 (possibly soft); binary patch = true 1920.
- **Persistence:** `aap39.ini` is a **LOCKED file** (grouped with Certs/mdnsd) — MCHU6 can't tell from
  the payload whether "locked" = write-locked (needs full-caps, which we have) or **regenerated each
  boot** (needs re-apply via a permanent service we don't plant). Open on-car test: edit `/var`
  `aap39.ini`, reboot, see if it survives or reverts.

Exact values aren't in the vendor payload (server-delivered template `/tmp/pwn/aap_tpl`), so the
config route would also need the first-session capture to pin numbers. Document-only; not staged.

---

## Provenance
- Site/offsets/anchors/touch analysis: SP PKG (Dr.Binary `msg139`/`msg153` + our RemoteUI `efd5f66e`).
- Config route + locked-file persistence: MCHU6 tool teardown (`[[mchu6-tool-teardown]]`).
- Byte transforms independently re-verified here against the `MOVZ` encoder.
- **On-car runs: 0.** All PROVISIONAL until a live AA session confirms a route.
