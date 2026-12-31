# utils/ — work over the live channel

Everything here runs over the **live root-channel** (`setup/` must be READY). All transfers are
md5-verified and echo-immune.

## Tools

- **`hu-run.sh`** — the workhorse: run a HU-side script and get clean output. Base64-pushes the script,
  runs it to a `/tmp` file, then pulls that file md5-verified — immune to interactive-shell echo/pty
  mangling. `echo 'cmd' | bash utils/hu-run.sh` or `bash utils/hu-run.sh script.sh`
  (env: `TIMEOUT`, `RETRIES`, `TAG`).

- **`pull.sh` / `pull.py`** — md5-verified, auto-retry, bounded HU→Pi file pull → `~/mbtk_artifacts/`.
  For a whole directory, list it first with `hu-run` (`find DIR -type f`) then pass the paths.

- **`push.sh`** — md5-verified Pi→HU **small-file** push (configs/scripts). Warns on large files —
  never echo-push a big binary (it wedges the channel).

- **`hu-lib.sh`** — HU-side shell helpers (not run on the Pi). Prepend to a HU-side script before
  `hu-run`: `hu_rb` (read 4 bytes hex), `hu_remount_rw` / `hu_remount_ro`, `hu_replicate_caps`,
  `hu_patch4` (dd a 4-byte base64 patch), `hu_svc_restart`.

- **`record.sh`** — append a timestamped entry to the audit changelog (`~/mbtk_changelog/CHANGES.log`).
  Use it for any manual HU change — no firmware restore exists, so document everything.

- **`baseline.sh`** (+ `baseline.py`) — one-shot pre-change snapshot of HU state (coding, transient
  units, mounts) to the audit log; run it before a change so you can diff after.

- **`query.sh`** (+ `query.py` / `dlt_grep.py`) — live SysAct reads over the root-channel (`:4004`,
  **not** `:2021`): `ids` (activated list, via the thrift probe) or `dlt` (TOS-merge grep). One-time:
  `bash utils/build-probe.sh` builds the aarch64 `thrift_probe` from `thrift_probe.c`.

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
