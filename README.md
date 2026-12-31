# MBUX NTG6 Toolkit

Toolkit to enable root access to the Mercedes NTG6/HU6 head unit. It enables tweaking head-unit
behaviors, such as fullscreen CarPlay and fullscreen Android Auto. It also includes utilities to transfer
files and run detached scripts for further reverse engineering — e.g. toward wireless CarPlay/Android Auto
and turn-by-turn navigation on the instrument cluster.

The toolkit runs **on a Raspberry Pi** that acts as a USB (NCM) gadget to the head unit. Clone it into
your home directory on the Pi (`~/mbtk`) and run everything from there. **Raspberry
Pi 4B and a Pi Zero 2W** are confirmed supported, but any Linux single-board computer with
USB device/OTG support and NCM gadget mode should work too — e.g. Raspberry Pi 5 or CM5. A microcontroller
like the Pico 2W can't run the toolkit as is, though the concept introduced in this toolkit can be built into C programs for embedded systems.

**Why open source.** Head-unit mods are usually sold as opaque black boxes: you pay, you plug in, and
you have no idea what got written to your car or how to undo it. This toolkit is the opposite — every
change is **auditable and verifiable**. You can read exactly what each script does, see the precise
bytes it patches (and the backups it keeps), confirm the result on your own unit, and revert it.
Nothing is hidden and nothing phones home — you own the car, so you should be able to see and trust
every change made to it.

Once you have a root shell, you can read and patch **any** component on the head unit — which
is precisely what puts features like wireless CarPlay/Android Auto and turn-by-turn navigation on the
instrument cluster within reach. With root solved, fullscreen CarPlay and Android Auto
are just the first mods built on top. If you reverse-engineer something
new, feel free to open a PR with your mod.

Disclaimer: modifying head-unit software could risk bricking the head unit, which may or may not be
recoverable by a dealer. Proceed only if you understand what each step does and accept the risk — read
the scripts first — being able to is the whole point of this being open — and don't run anything you can't explain.
There are no guarantees and no warranty (see [License & contributing](#license--contributing)); it's your vehicle and your responsibility,
and no contributor is liable for any damage, data loss, or dealer visit that results.

**Back up first.** Before applying any change, pull a copy of every file you're about to touch to
somewhere safe *off* the head unit — the Pi or your computer, via `utils/pull.sh`. The scripts keep
on-HU backups for quick `revert`, but those live on the head unit.

<p align="center"><img src="docs/GLE-CarPlay-5x2-Full.JPG" alt="Fullscreen CarPlay on a 2020 GLE — a 5×2 app-icon grid filling the full 1920×720 panel" height="320"></p>

## Tested environment
Known-good setups. **Add yours via PR** — a row here (vehicle, HU firmware, RemoteUI build, result)
helps others gauge compatibility and tells owners whether the stock CarPlay offsets apply to their
build (if not, see [RECIPE.md](mods/carplay-fullscreen/RECIPE.md)). A handle is fine; no VIN/plate or other PII data.

| Vehicle | HU / firmware | System version | RemoteUI build | Pi | Fullscreen result (CarPlay / Android Auto) |
|---|---|---|---|---|---|
| 2020 GLE (W167) 12.3" | NTG6 / HU6, FUP4 `ntg6-fu4-v0.905.x` (E905) | `apilevel/ntg6/081` | `54eb50bd…` (md5 `efd5f66e`) | Pi 4B, Raspbian 11 | **CarPlay:** enabled (`carplay25.ini` + RemoteUI patch). **AA:** not tested. |
| 2020 GLC (X253), HU6 High `549`, 10.25″ | NTG6 / HU6, `081` | `apilevel/ntg6/081`  | `54eb50bd…` (md5 `efd5f66e`) | Pi 4B, Debian 13 | **CarPlay + Android Auto both enabled, persisted, cold-cycle verified.** CarPlay needs ini `Width=1920` for full-width touch; AA native 1920×720 via `[ScreenInfo1080]`. (#11, #15) |
| 2021 GLB 35 (X247) | NTG6 / HU6, **software 083** | `apilevel/ntg6/083` | 17,778,736 B, md5 `df683127…` (BuildID n/r) | ESP32-S3 NCM gadget | **CarPlay enabled + persisted.** 083 differs from 081: `carplay23.ini`, width literal at `0x4609bc`, mode-1 table (height already 720). AA not tested. (#12) |
| 2021 AMG E53 Estate (S213 facelift) | NTG6 / HU6, **FRUP4** `RL_NTG6_E906.101` | `apilevel/ntg6/081` | `54eb50bd…` (md5 `efd5f66e`) | Pi Zero 2 WH, RPi OS Trixie (zig build) | **CarPlay enabled + persisted, touch aligned.** Upstream offsets applied directly; ini `Width`/`Height`=`1920`/`720` required for correct touch. AA not tested. (#14) |

## Part 1: Root
Root is acquired by chaining two public exploits — **CVE-2021-4034** (PwnKit) and **CVE-2023-34404**
(the GCF `:2021` injection) — into a standing **full-caps root shell** (uid 0) that the HU
dials back to the Pi on `:4004` (the **root-channel**). It is deliberately **ephemeral** — a transient
`systemd-run` unit that is gone on power-off, so there is no permanent backdoor on your HU. `setup/`
makes **no** HU edits (link + shell only). Go through this before any modification.

### Privilege tiers
Two tiers are reachable with the scripts:

| Tier | What it can do | How to get there |
|---|---|---|
| **Non-root shell** — uid 1013, aka `phone`, (the GCF service user) | read what uid 1013 can read; stage files to `/tmp` | `gcf/open-dialback.sh` fires `reverse-shell.nonl` and catches the shell the HU dials to Pi `:4004` |
| **Full-caps root** — uid 0, aka `root`, `CapEff=0x3fffffffff` | read/patch **anything** — all caps bypass DAC **and** SMACK, including the read-only, SMACK-guarded `/opt/remoteui` | `setup.sh` → READY, which leaves this shell dialing `:4004` |

### One-time (fresh Pi)
```sh
git clone <repo-url> ~/mbtk
bash ~/mbtk/setup/provision-pi.sh   # deps (python3, nc, base64, ip, attr/getfattr…), dwc2 gadget, artifact check
# if it says so: add 'dtoverlay=dwc2' to /boot/firmware/config.txt and reboot
```

#### Build the pwnkit binaries
The two PwnKit artifacts (`pwnkit-gconv.so` — the evil gconv module; `pwnkit-launcher` — re-execs
`pkexec` with `argc==0`) are built from source (`setup/pwnkit/src/`, both halves come from the single
`pwnkit_gconv.c`). Build them **on the Pi** (the HU has no compiler); output lands in `setup/pwnkit/bin/`:
```sh
bash ~/mbtk/setup/pwnkit/src/build_pwnkit.sh   # aarch64-linux-gnu-gcc, falls back to cc on a native-aarch64 Pi
```
The build verifies the module and refuses to emit a bad one; the how and why are in
[src/README](setup/pwnkit/src/README.md).

**Portability:** the exploit keys on *firmware*, not vehicle identity. The same firmware level transfers
directly; a different FUP/firmware must be re-checked — see [src/README](setup/pwnkit/src/README.md).
Use only on an NTG6 you are authorized to test.

### At the car
Engine running — see [Network / safety](#network--safety). Plug the Pi into the head unit's data USB
port — **the same port you connect a phone to for wired
CarPlay/Android Auto** — marked with the device/media icon, *not* a charge-only port. On most NTG6 cars
it's in the center console / front armrest:

<p align="center"><img src="docs/usb-port.jpg" alt="MBUX NTG6 center-console USB ports — use the data/media port (device icon on the left), the same one a phone uses for CarPlay" height="320"></p>

```sh
DETACH=1 bash ~/mbtk/setup/setup.sh   # forks, self-drives to STATE=READY, never blocks; logs to ~/mbtk_setup.log
bash ~/mbtk/setup/status.sh           # STATE (STARTING…READY|FAILED:<step>) + recent log
```
Once **READY**, a live full-caps root shell is dialing `:4004` — the `utils/` and `mods/` ride it.
`setup.sh` self-drives to READY, hard-timeout-bounded at every step so it never hangs, and minimises the
scarce `:2021` fires automatically (see [Best Practices](#best-practices-read-before-a-live-session)).

Outputs land under `~` on the Pi: artifacts in `~/mbtk_artifacts`, the audit log in `~/mbtk_changelog`,
setup progress in `~/mbtk_setup.log` / `~/mbtk_state`.

### The chain (`setup/`)
`setup.sh` drives the whole chain: USB link (`ncm/`) → `:2021` injection (`gcf/`) → PwnKit escalation
(`pwnkit/`). You don't call these by hand — read [Best Practices](#best-practices-read-before-a-live-session)
before a live session.

## Part 2: Fullscreen CarPlay / Android Auto
This part assumes you already have wired CarPlay or Android Auto enabled. It does **not** update variant coding (often called
"coding" by sellers — which actually cannot enable fullscreen CarPlay); with root access, changing
variant coding is feasible but out of scope here.

### Part 2a: Fullscreen CarPlay

Makes wired CarPlay **fill the 1920×720 panel** instead of the 1280×708 or 1280×720 pillarboxed window. Note, for safety reasons, the scripts are currently
**BuildID-gated** — offsets are valid only for known RemoteUI BuildID. On any
other build, the scripts abort on a byte mismatch, so no patch is applied blindly. 

The method, however, is transferable to different builds, so the scripts can still be used as a reference implementation to adapt to different cars. Check [RECIPE.md](mods/carplay-fullscreen/RECIPE.md) if the script bails out due to mismatch, which can happen if your HU build is other than FUP4 (`ntg6-fu4-v0.905.x`, "E905"), and adjust accordingly.

#### How it works
CarPlay geometry has **two independent halves** that must agree on aspect (panel = **8:3**):

| lever | where | what it sets | alone |
|---|---|---|---|
| **A — ini** | `carplay25.ini [Screen]`: `Width`/`Height` → `1920`/`720` and `PhysicalWidth 195→288` (keep `PhysicalHeight=108`) | the **stream** aspect (1920×720, **8:3**) **and** the touch range (the CarPlay HID logical max comes from `Width`/`Height`) | **stream squeezed/boxed, and outer-edge taps dead** |
| **B — binary** | RemoteUI ELF selector `1280×708 → 1920×720` (2 MOVZ literals) | the **window** on the panel | **window fills the panel** (but touch still misaligned without A) |

A+B put window and stream both at **8:3** — no squeeze or box — and the matching ini `Width`/`Height` keep
touch aligned to the panel. Keep `PhysicalHeight` unchanged: `CConfigModifier` watches it (with
`RightHandDrive`/`LimitedUI`) and regenerates the ini on mismatch, which would wipe the edit. (Values shown
are the GLE 12.3″ panel; see `config.sh` / [RECIPE.md](mods/carplay-fullscreen/RECIPE.md) for other panels.)

**Which levers you actually need:** lever **B (the binary patch) is mandatory** — without it the window
stays 1280×708. Lever **A (the ini) is required whenever an ini already exists** — it's what aligns
**touch**. The CarPlay HID touch range is taken straight from ini `Width`/`Height` and never rescaled, so
leaving `Width=1280` leaves the right ~1/3 of the panel dead to taps. If a `carplay25.ini` is present,
bring `Width`/`Height` to `1920`/`720` (not just `PhysicalWidth`): set `Width=1920` always, and
`Height=720` where the panel isn't already 720 tall. The `Width`/`Height`→touch link is confirmed across
three units — a 10.25″ GLC (#11), a 12.3″ S213 (#14), and the owner's 12.3″ GLE — with the HID mechanism
established on the S213. **Leave `VideoURL` at stock:** editing it is not required — four units work
without touching it (including the S213, whose RemoteUI is byte-identical to the GLE). **Open question:** where
no ini exists — never created, or deleted first — whether the patched RemoteUI regenerates a correct one
on its own is **untested** (this is also why the AA mod only edits an ini that is already there). If you
try the no-ini path, a report or PR confirming the result is welcome.

Android Auto gets the same treatment at a different patch site — now implemented and field-verified in
[Part 2b: Fullscreen Android Auto](#part-2b-fullscreen-android-auto).

#### Usage (needs `setup.sh` == READY)
```sh
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh backup    # pull stock ini + RemoteUI off-device to the Pi (md5-verified) — do this FIRST
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh status    # read current state (READ-ONLY)
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh ini       # lever A: PhysicalWidth=288 (+ backup, + restart)
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh test      # lever B via bind-mount overlay (non-persistent)
#   -> UNPLUG Pi, connect phone/CarLinkit, confirm it fills the screen
#   -> re-plug Pi, setup.sh READY again
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh persist   # lever B ON-DISK (permanent across reboot)
#   -> power-cycle + reconnect CarPlay to confirm it survives
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh revert    # undo everything (bind + on-disk + ini) -> stock
```

#### What each mode does
- **`ini`** — apply lever A: edit `carplay25.ini` on writable `/var` (backed up first), restart RemoteUI. Persistent on its own.
- **`test`** — apply lever B non-persistently via a bind-mount; on-disk `/opt` stays pristine and it reverts on reboot. The safe "prove it first" step.
- **`persist`** — apply lever B on-disk permanently, with auto-rollback if RemoteUI won't start.
- **`revert`** — undo everything (bind + on-disk + ini) back to stock.

#### Files
- `fullscreen.sh` — orchestrator; `hu_*.sh` — the HU-side logic per mode.
- `config.sh` — the BuildID-specific constants (offsets, bytes, md5s, paths); sources the shared `setup/config.sh`.

#### Safety
- BuildID + original-byte verified before any write; aborts on mismatch, so no patch is applied blindly.
- `test` touches nothing on-disk; `persist` keeps the rw window to a single atomic `mv` and auto-rolls
  back. `RemoteUI.orig` + `carplay25.ini.bak` on HU `/var` are the revert sources (survive reboot).
  No firmware restore exists — `revert` is the recovery path.

### Part 2b: Fullscreen Android Auto
Makes wired Android Auto render **native 1920×720 square-pixel** fullscreen (sharp 1:1 pixels, no
anamorphic stretch) with full-width 1:1 touch, instead of the pillarboxed 1280-wide window. Same
**BuildID gate** safety protection as CarPlay — aborts on any byte mismatch.

**Field-verified and cold-power-cycle verified** on a car with the 10.25″ panel (`DisplayType` enum 1)
alongside CarPlay fullscreen, with OEM MBUX and the 360° camera intact. The 12.3″-panel (enum 2) offsets
are from disassembly only — **verify with `test` before `persist`**. Panel size is a per-car coding option
on NTG6, not fixed by model — match the profile to your actual panel / `DisplayType`, not your vehicle.

#### How it works
Like CarPlay, it's **two levers — a `RemoteUI` binary patch *and* an ini edit** 

- **Lever A — ini** (`aap39.ini`/`aap36.ini` on `/var`): sets `tsWidth`/`displayWidth`=`1920` and
  `tsHeight`/`displayHeight`=`720`, and appends a `[ScreenInfo1080]` block (1920×1080 cropped by
  `verticalMargin=360` → a native 1920×720 square-pixel EGLStream, matching CarPlay's surface).
  `CConfigModifier` preserves it across reconnects and cold boots.
- **Lever B — binary** (`RemoteUI` MOVZ patches): stream-config width, the `CVideoResolutionManager`
  1080→720p map, and `CConfigModifier` display/touch width — **4** literals for the enum-1 (10.25″ panel)
  profile, **7** for the enum-2 (12.3″ panel) profile.

Both are required: the ini sizes the EGLStream surface (fixing touch), the binary makes `RemoteUI` emit
the 1920×720 stream. Full disassembly and per-profile offsets are in
[RECIPE.md](mods/android-auto-fullscreen/RECIPE.md).

#### Usage (needs `setup.sh` == READY)
Select your **panel** with `PROFILE` — `glc` = 10.25″ (`DisplayType` enum 1, field-verified),
`gle` = 12.3″ (enum 2, disassembly-only). The label names the *panel*, not the car: panel size is
a per-car coding option on NTG6, so pick by your actual `DisplayType`, not your model. Runs on stock
**or** CarPlay-patched RemoteUI, preserving CarPlay fullscreen and keeping `RemoteUI.orig` strictly stock.
```sh
PROFILE=glc bash ~/mbtk/mods/android-auto-fullscreen/aa-fullscreen.sh status    # read current state (READ-ONLY)
PROFILE=glc bash ~/mbtk/mods/android-auto-fullscreen/aa-fullscreen.sh ini       # lever A: aap39/aap36.ini (+ backup)
PROFILE=glc bash ~/mbtk/mods/android-auto-fullscreen/aa-fullscreen.sh test      # lever B via bind-mount (non-persistent)
#   -> UNPLUG Pi, connect Android phone, confirm 1920×720 + that right-1/3 taps register
#   -> re-plug Pi, setup.sh READY again
PROFILE=glc bash ~/mbtk/mods/android-auto-fullscreen/aa-fullscreen.sh persist   # lever B ON-DISK (permanent across reboot)
PROFILE=glc bash ~/mbtk/mods/android-auto-fullscreen/aa-fullscreen.sh revert    # undo everything -> stock
```
On the phone, make sure **Android Auto → Developer settings → Video resolution** allows up to 1080p (the
default on modern AA).

#### Files & safety
Same shape and safety model as CarPlay: `aa-fullscreen.sh` orchestrates, `hu_*.sh` do the HU-side work per
mode, `config.sh` holds the per-`PROFILE` offsets/bytes/md5s. BuildID + original bytes verified before any
write; `test` is bind-mount-only, `persist` is a single atomic `mv` with auto-rollback; `RemoteUI.orig`
(kept strictly stock) + the ini backups on HU `/var` are the revert sources.

## Best Practices (read before a live session)
- **:2021 is a single rate-limited slot, ~4 fires/boot.** `setup.sh` auto-detects and minimises:
  reuse a live channel = **0 fires** (PROBE), WARM ≈ 1, COLD ≈ 3-5. Never fire `:2021` by hand.
- **Never raw-`nc`-probe the root-channel to "check if it's alive."** Catching the redial then closing
  it forces another fragile redial and **hangs** the channel — each recovery costs a `:2021` fire.
  An **idle** root-channel stays up. Use the robust tools (they wait 90s on accept); don't health-check.
- **Never UDC-bounce a freshly cold-booted HU** (hangs the USB-net ~8 min). Cold boot re-whitelists
  naturally. After any HU reset: `ip neigh del` the stale pin, let `arp-recover` relearn — don't bounce.
- **Never echo-push a big binary** over the shell (>~200-600 KB hangs it). `pull.sh`/`hu-run`/`push.sh`
  are safe for files/scripts; there's no large-binary transfer path yet, so don't move big binaries
  over the channel inline — split them, or stage them another way.
- **Any HU reset reboots the bus-powered Pi** (wipes /tmp + whitelist + gadget MAC) → full re-setup.
  Resets are the scarcest currency; treat the budget with respect.
- **HU filesystem:** `/` (ext4) is **RO by mount-option only** (no block-WP, no dm-verity). To write
  `/opt`: `mount -o remount,rw <rootdev> /` — **device-explicit** (plain `/` hits the initramfs rootfs
  overlay and silently fails). The root device **varies by unit** — `/dev/mmcblk0p2` on the GLE, but
  `/dev/mmcblk0p1` on GLC/GLB/S213 reports — so detect it from `/proc/mounts` rather than hard-coding it.
  `/var` is writable+NOEXEC, `/tmp` is writable+EXEC.
- **`systemd-run --wait`/`--pipe` aren't universal.** Some HU systemd builds (e.g. v219, seen on an S213)
  reject them; any inline step that shells out through `systemd-run` must fall back to a plain
  `systemd-run /bin/sh …` or it returns an empty result and wrongly concludes the step failed.
- **Editing HU files:** backup + `cat NEW > TARGET` (keeps inode/owner/mode/SMACK); **never `sed -i`**.
- **Copying a system binary:** replicate its `security.capability` xattr (`cp` drops it) or it loses
  file-caps and the service is exec-denied — see `utils/hu-lib.sh:hu_replicate_caps`.
- **No firmware restore on this HU** → every change is logged (`utils/record.sh`) and reversible
  (backups on HU `/var`, kept as the revert source).

## Network / safety
- HU `192.168.42.1`, Pi `192.168.42.50`, root-channel `:4004`, GCF inject `:2021`. (`:8081` is firewalled.)
- **Some HUs are DHCP clients, not static `192.168.42.1`.** On a unit that runs `dhclient` on `usb0`
  (seen on an S213), leasing `.1` triggers a `DHCPDECLINE` loop; instead lease the HU an address (e.g.
  `.100`) from dnsmasq bound to `usb0` and override `HU=` accordingly.
- **Stale DHCP lease after a reconnect.** The HU can present a different MAC on a later session; a
  single-address pool then logs `no address available` and the link won't come up. Clear the stale lease
  and let ARP relearn (`ip neigh del` the old pin). Reported independently on a GLC and an S213.
- Power the HU with a battery maintainer, or with the **engine running, ECO start/stop OFF** (alternator
  13.5-14.4 V); never write <12.5 V. If you use a battery maintainer, make sure it provides sufficient
  power — vehicles like the GLE need a decent one (~$500 range), not a cheap 10 A one. If you keep the
  engine on, make sure your workspace is properly ventilated to avoid CO poisoning.
- This is the owner's own vehicle; nothing here modifies another ECU over the bus.

## License & contributing
Copyright (C) 2026 the MBUX-NTG6-Toolkit contributors. Licensed under **GPLv3** — you're free to use,
study, modify, and share it, as long as derivatives stay open under the same license. That copyleft is
deliberate: it keeps the whole chain auditable and verifiable for the next owner too, instead of being
folded back into another closed black box.

This project is meant to be **collectively owned**: there's no CLA and no copyright assignment, so every
contributor keeps copyright on their own work and the project belongs to everyone who builds it.

Contributions are welcome. If you port a mod to another build (see
[RECIPE.md](mods/carplay-fullscreen/RECIPE.md)), add a new mod (the wireless CarPlay/Android Auto stack,
turn-by-turn nav on the cluster, …), or fix something, open a PR — new `mods/` are especially welcome.
