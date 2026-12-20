#!/usr/bin/env bash
# Every CHECK_EVERY_S seconds: keep the tunnel up, restart a lost runtime, and stop after IDLE_STOP_MIN idle minutes.
# Idle time comes from logs/last_request (a timestamp the logging proxy writes); it never reads prompt logs.
set -uo pipefail
source "$HOME/agent-ops/lib.sh"
echo $$ >"$OPS/watchdog.pid"
trap 'rm -f "$OPS/watchdog.pid"' EXIT
date +%s >"$LOGS/last_request"   # start the idle clock now
log "watchdog started (idle stop after $IDLE_STOP_MIN min)"
fails=0
while true; do
  sleep "$CHECK_EVERY_S"
  idle=$(( ( $(date +%s) - $(cat "$LOGS/last_request" 2>/dev/null || date +%s) ) / 60 ))
  if [ "$idle" -ge "$IDLE_STOP_MIN" ]; then
    log "no requests for $idle min: stopping"; "$OPS/stop.sh"; exit 0
  fi
  local_healthy && { fails=0; continue; }
  if session_alive; then
    if remote_healthy; then log "tunnel down, model alive: reopening"; open_tunnel || fails=$((fails+1))
    else log "model not answering on the runtime: running start"; "$OPS/start.sh" || fails=$((fails+1)); fi
  else
    log "runtime gone: running start"; "$OPS/start.sh" || fails=$((fails+1))
  fi
  if [ "$fails" -ge 3 ]; then log "3 recoveries failed in a row: stopping everything"; "$OPS/stop.sh"; exit 1; fi
done
