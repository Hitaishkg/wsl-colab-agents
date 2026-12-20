#!/bin/bash
# One command to get everything ready: model on Colab + tunnel (start.sh), logging proxy, watchdog.
# Stop everything with ~/agent-ops/stop.sh (or the Windows kill.ps1).
OPS="$HOME/agent-ops"; source "$OPS/lib.sh"
"$OPS/start.sh" || { echo "start failed, see $OPS/logs/ops.log"; exit 1; }
if pgrep -u "$USER" -f "[l]ogproxy.py" >/dev/null; then echo "logging proxy already running"
else setsid nohup python3 "$OPS/logproxy.py" >>"$OPS/logs/logproxy.out" 2>&1 </dev/null & log "logging proxy started (pid $!)"; echo "logging proxy started"; fi
if [ -f "$OPS/watchdog.pid" ] && kill -0 "$(cat "$OPS/watchdog.pid")" 2>/dev/null; then echo "watchdog already running"
else setsid nohup "$OPS/watchdog.sh" >>"$OPS/logs/watchdog.out" 2>&1 </dev/null & echo "watchdog started"; fi
echo "Ready. On Windows run windows\\agent.ps1 (or the sandbox tab in Windows Terminal), then hermes."
