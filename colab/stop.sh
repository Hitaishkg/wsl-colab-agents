#!/usr/bin/env bash
# Kill switch for the model side: stop the watchdog, close the tunnel, delete the Colab runtime, confirm 0 units an hour.
set -uo pipefail
source "$HOME/agent-ops/lib.sh"
if [ -f "$OPS/watchdog.pid" ]; then
  wp=$(cat "$OPS/watchdog.pid")
  [ "$wp" != "$PPID" ] && kill "$wp" 2>/dev/null && log "watchdog stopped (pid $wp)"
  rm -f "$OPS/watchdog.pid"
fi
close_tunnel
pkill -u "$USER" -f "[l]ogproxy.py" 2>/dev/null && log "logging proxy stopped" || true
if session_alive; then c stop -s "$SESSION" | tail -1 >&2; log "runtime '$SESSION' deleted"; fi
for i in 1 2 3; do
  u=$(c usage)
  if echo "$u" | grep -q "Active assignments: 0"; then log "confirmed: no active runtimes, $(echo "$u" | grep -i balance)"; exit 0; fi
  sleep 5
done
log "WARNING: Colab still reports an active runtime. Check Runtime > Manage sessions."; exit 1
