#!/bin/bash
# status.sh — show setup progress without disturbing it (STATE + recent log + proc).
KIT="$(cd "$(dirname "$0")" && pwd)"; . "$KIT/config.sh"
LOG="${LOG:-$HOME/mbtk_setup.log}"; STATE="${STATE:-$HOME/mbtk_state}"
echo "STATE   : $(cat "$STATE" 2>/dev/null || echo '(none yet)')"
P=$(pgrep -fa 'setup\.sh' 2>/dev/null | grep -v status | head -1)
echo "running : ${P:-<no setup.sh process (finished or not started)>}"
echo "log     : $LOG"
echo "---- last 25 log lines ----"
tail -25 "$LOG" 2>/dev/null || echo "(no log yet)"
