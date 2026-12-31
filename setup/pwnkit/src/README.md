# pwnkit — source + build (CVE-2021-4034, aarch64)

Source for the two binaries the exploit chain loads. **Build them first** (`../bin/` is not shipped —
`build_pwnkit.sh` creates it):
- `pwnkit-gconv.so` — the evil gconv module
- `pwnkit-launcher` — re-execs pkexec with argc==0

Both are built from the **single** file `pwnkit_gconv.c`:
- `-DSHARED` compile → the module half (freestanding: raw aarch64 `svc #0` syscalls, no libc/CRT/notes)
- plain compile → the launcher half (normal libc; builds the `GCONV_PATH=.` cwd trick)

## Build (on the Pi — the HU has no compiler)
```sh
./build_pwnkit.sh          # aarch64-linux-gnu-gcc (falls back to cc on a native aarch64 Pi); outputs ../bin/
```
The script self-verifies the module exports `gconv`+`gconv_init` and carries **zero** glibc
dependency / GNU-property note (`DT_NEEDED=0`, `GLIBC_*=0`, BTI/PAC notes=0) — the exact things
that made the first attempt fail with *"could not open converter from 'UTF-8' to 'PWNKIT'"*. It
refuses to emit a module that would be rejected by an old glibc's converter-dlopen path.

## Provenance
Written in-house during development (not downloaded). The pkexec OOB primitive on this firmware
(polkit 0.112 Yocto, BuildID `beb90dfa…`) was Ghidra-verified before the PoC was trusted.

## Portability to other NTG6 units
The source has **no per-unit fingerprint** — no VIN/serial, no BT/MAC, no CPDeviceID/UUID, no IPs.
Portability keys on the target's **firmware**, not its identity:

- **Same firmware level** (FUP4 / `ntg6-fu4-v0.905.x`, polkit 0.112, glibc 2.21): expected to
  transfer directly, no changes. The module is deliberately glibc-version-agnostic (freestanding),
  which is what makes it robust across units.
- **Different FUP / firmware:** per-firmware question. Needs all three still true on the target:
  (1) the `:2021` GCF entry open (CVE-2023-34404, the uid1013 foothold), (2) `pkexec` present with
  the `argc==0` OOB **unpatched**, (3) pwnkit itself unpatched. Firmware that patched pkexec/pwnkit
  breaks the chain. `build_pwnkit.sh`'s verify step will flag a module-level portability break at
  build time, but the *target-side* preconditions must be re-confirmed on each new firmware.

⚠️ Authorization is per-unit and independent of the code: use only on an NTG6 you are authorized
to test. The binary doesn't care which car; the authorization does.
