# utils/ — work over the live channel

All tools here operate over the **live root-channel** (`setup/` must be READY). All transfers are
md5-verified and resistant to the interactive shell's echo/TTY contamination.

## Tools

**`hu-run.sh`** — remote-execution wrapper: runs a HU-side script over the root-channel and returns
clean stdout/stderr. Base64-pushes the script, runs it to a `/tmp` file, then pulls that file
md5-verified — immune to interactive-shell echo/pty mangling (env: `TIMEOUT`, `RETRIES`, `TAG`).
```sh
echo 'id; uname -a' | bash utils/hu-run.sh      # one-liner
bash utils/hu-run.sh my_hu_script.sh            # or a script file
```

**`pull.sh` / `pull.py`** — md5-verified, auto-retry, timeout-bounded HU→Pi file pull (won't hang) → `~/mbtk_artifacts/`.
For a whole directory, list it first with `hu-run` (`find DIR -type f`) then pass the paths.
```sh
bash utils/pull.sh /opt/remoteui/bin/RemoteUI /etc/airplay.conf
```

**`push.sh`** — md5-verified Pi→HU **small-file** push (configs/scripts). Warns on large files —
never push a big binary inline (base64 over the shell), which can hang the channel.
```sh
bash utils/push.sh ./carplay25.ini /var/opt/remoteui/configuration/CarPlay/carplay25.ini
```

**`hu-lib.sh`** — HU-side shell helpers (not run on the Pi): `hu_rb` (read 4 bytes hex),
`hu_remount_rw` / `hu_remount_ro`, `hu_replicate_caps`, `hu_patch4` (dd a 4-byte base64 patch),
`hu_svc_restart`. Prepend it to a HU-side script, then run through `hu-run`.
```sh
cat utils/hu-lib.sh my_hu_script.sh | TAG=mine bash utils/hu-run.sh
```

**`record.sh`** — append a timestamped entry to the audit changelog (`~/mbtk_changelog/CHANGES.log`).
Use it for any manual HU change — no firmware restore exists, so document everything.
```sh
bash utils/record.sh PATCH "RemoteUI window selector 1280x708 -> 1920x720"
```

**`baseline.sh`** (+ `baseline.py`) — one-shot pre-change snapshot of HU state (coding, transient
units, mounts) to the audit log; run it before a change so you can diff after.
```sh
bash utils/baseline.sh
```

**`query.sh`** (+ `query.py` / `dlt_grep.py`) — live SysAct reads over the root-channel (`:4004`,
**not** `:2021`): `ids` (activated list, via the thrift probe) or `dlt` (TOS-merge grep).
```sh
bash utils/build-probe.sh     # one-time: build the aarch64 thrift probe
bash utils/query.sh ids       # live activated-subsystem list
bash utils/query.sh dlt       # capable/abort lines from SysAct's DLT log
```

## Don't
- Don't raw-`nc`-probe `:4004` to "check the channel" — it hangs it (see [Best Practices](../README.md#best-practices-read-before-a-live-session)).
- Don't push binaries >~200 KB inline — there's no large-binary transfer path yet, so split them or stage another way.
- Don't `sed -i` an HU file — use backup + `cat NEW > TARGET` (keeps inode/owner/mode/SMACK).
