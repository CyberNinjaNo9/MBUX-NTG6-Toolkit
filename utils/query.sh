#!/bin/bash
# query.sh — live SysAct subsystem state over the root-channel (root shell) (NO :2021). Needs setup.sh == READY.
# The decisive read for "did the coding actually take" (a plain 0x036E DID read only shows the dataset).
# Two routes (Ghidra ThriftStubPass):
#   bash query.sh ids        ACTIVATED half: getSubsystemIdentifications thrift -> live activated list
#                            (DASHCAM present = activated; CARPLY_WF expected absent)
#   bash query.sh dlt        CAPABLE half: grep SysAct's DLT TOS-merge log (capable + abort, names printed)
#   bash query.sh raw --method NAME [--arg-i32 N]    experimentation
#   SOCKET=/run/thriftme/<name> bash query.sh ids    override socket auto-pick
# One-time: utils/build-probe.sh on the Pi (aarch64 static thrift_probe). EXPERIMENTAL thrift wire =
# Daimler thrift-LISA; probe hexdumps so a LISA-envelope NAK is visible. getSubsystem/
# getSubsystemActivationState are server-side OperationNotImplemented — don't use them.
set -u
_PORT_OVERRIDE="${PORT:-}"
KIT="$(cd "$(dirname "$0")/.." && pwd)"; . "$KIT/setup/config.sh"
[ -n "$_PORT_OVERRIDE" ] && PORT="$_PORT_OVERRIDE"
BIND_HOST="${BIND_HOST:-0.0.0.0}"
[ "$#" -ge 1 ] || { echo "usage: query.sh ids | dlt | raw --method NAME [--arg-i32 N]" >&2; exit 2; }
mode="$1"
case "$mode" in
  dlt)
    if sudo -n fuser -k "${PORT}/tcp" >/dev/null 2>&1 || fuser -k "${PORT}/tcp" >/dev/null 2>&1; then sleep 1; fi
    PORT="$PORT" BIND_HOST="$BIND_HOST" WAIT="${WAIT:-90}" python3 -I "$KIT/utils/dlt_grep.py" ;;
  ids|raw)
    PROBE="${PROBE:-$KIT/utils/thrift_probe}"
    [ -f "$PROBE" ] && [ -x "$PROBE" ] || { echo "probe not built -> bash $KIT/utils/build-probe.sh (on the Pi)" >&2; exit 3; }
    if sudo -n fuser -k "${PORT}/tcp" >/dev/null 2>&1 || fuser -k "${PORT}/tcp" >/dev/null 2>&1; then sleep 1; fi
    PORT="$PORT" BIND_HOST="$BIND_HOST" PROBE="$PROBE" WAIT="${WAIT:-90}" SOCKET="${SOCKET:-}" python3 -I "$KIT/utils/query.py" "$@" ;;
  *) echo "usage: query.sh ids | dlt | raw --method NAME [--arg-i32 N]" >&2; exit 2 ;;
esac
rc=$?
echo "query.sh rc=$rc (root-channel still up — reconnect: nc -l -p $PORT)"
exit "$rc"
