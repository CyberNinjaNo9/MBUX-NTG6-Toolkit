# utils/ — work over the live channel

Everything here runs over the **live root-channel** (`setup/` must be READY). All transfers are
md5-verified and echo-immune — the techniques proven in testing.

| tool | what it does |
|---|---|
| `hu-run.sh` | **Run a HU-side script, get clean output.** The workhorse: base64-push the script → run it to a `/tmp` file → pull that file (md5-verified). Immune to the interactive-shell echo/pty mangling. `echo 'cmd' \| bash utils/hu-run.sh` or `bash utils/hu-run.sh script.sh` (env: `TIMEOUT`, `RETRIES`, `TAG`). |
| `pull.sh` / `pull.py` | md5-verified, auto-retry, bounded HU→Pi file pull. `bash utils/pull.sh <hu_path…>` → `~/mbtk_artifacts/`. For a dir: list it with `hu-run` (`find DIR -type f`) then pass the paths. |
| `push.sh` | md5-verified Pi→HU **small-file** push (configs/scripts). `bash utils/push.sh <local> <hu_dest>`. Warns on large files — **never echo-push a big binary** (wedges the channel). |
| `hu-lib.sh` | **HU-side shell helpers** (not run on the Pi). Prepend to a HU-side script before `hu-run`: `hu_rb` (read 4 bytes hex), `hu_remount_rw` (device-explicit + verify-writable gate), `hu_remount_ro`, `hu_replicate_caps` (copy `security.capability`), `hu_patch4` (dd a 4-byte base64 patch), `hu_svc_restart`. |
| `plant.sh` / `collect.sh` / `baseline.sh` | the **phone-session observer**: `plant.sh` launches a transient full-caps logger (`collect.sh`) that captures DLT + `carplay25.ini` change-watch + ICMAP/eglstream sockets to `/var/opt/swmp/mbtk_log` and **survives the Pi unplug** (dies on reboot; logs persist on `/var`). `baseline.sh` = one-shot pre-change snapshot. |
| `record.sh` | append a timestamped entry to the Pi-side audit changelog (`~/mbtk_changelog/CHANGES.log`). Use for any manual HU change — no firmware restore exists, so **document everything**. |
| `query.sh` (+ `query.py` / `dlt_grep.py`) | live SysAct subsystem reads over the root-channel (`:4004`, **not** `:2021`): `ids` (activated list, via the thrift probe) / `dlt` (TOS-merge grep, no binary push). One-time: `bash utils/build-probe.sh` compiles the aarch64 `thrift_probe` from `thrift_probe.c`. |

## Patterns
```sh
# run arbitrary HU logic cleanly:
echo 'md5sum /opt/remoteui/bin/RemoteUI; grep ^PhysicalWidth= /var/opt/remoteui/configuration/CarPlay/carplay25.ini' | bash utils/hu-run.sh

# a HU-side script that uses the helpers (remount, read bytes, patch):
cat utils/hu-lib.sh my_hu_script.sh | TAG=mine bash utils/hu-run.sh

# pull several files md5-clean:
bash utils/pull.sh /etc/airplay.conf /opt/remoteui/lib/libconn_carplay.so
```

## Don't
- Don't raw-`nc`-probe `:4004` to "check the channel" — it wedges it (see Best Practices in the top-level README).
- Don't push binaries >~200 KB inline — there's no large-binary transfer path yet, so split them or stage another way.
- Don't `sed -i` an HU file — use backup + `cat NEW > TARGET` (keeps inode/owner/mode/SMACK).
