# Shared helpers. Sourced by start.sh, stop.sh and watchdog.sh.
source "$HOME/agent-ops/ops.env"
mkdir -p "$LOGS"
log() { echo "$(date -u +%FT%TZ) [$(basename "$0")] $*" | tee -a "$LOGS/ops.log" >&2; }
c() { colab "$@" </dev/null 2>&1 | grep -v -i keyring; return "${PIPESTATUS[0]}"; }
rssh() { colab ssh -s "$SESSION" -i "$KEY" -- "$@" </dev/null 2>/dev/null; }

session_alive() { c sessions | grep -q "^\[$SESSION\]"; }
remote_healthy() { rssh curl -s -m 3 "http://127.0.0.1:$MODEL_PORT/health" | grep -q ok; }
local_healthy() { curl -s -m 3 "http://127.0.0.1:$TUNNEL_PORT/health" | grep -q ok; }
tunnel_pid() { cat "$OPS/tunnel.pid" 2>/dev/null; }
tunnel_up() { local p; p=$(tunnel_pid); [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }

open_tunnel() {
  close_tunnel
  setsid nohup ssh -N -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
    -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes \
    -o "ProxyCommand=colab ssh --proxy-mode -s $SESSION -i $KEY" \
    -L "127.0.0.1:$TUNNEL_PORT:127.0.0.1:$MODEL_PORT" "root@colab-$SESSION" \
    </dev/null >>"$LOGS/tunnel.log" 2>&1 &
  echo $! >"$OPS/tunnel.pid"
  for _ in $(seq 60); do local_healthy && { log "tunnel up (pid $(tunnel_pid))"; return 0; }; sleep 1; done
  log "tunnel did not come up"; return 1
}
close_tunnel() {
  local p; p=$(tunnel_pid)
  if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then kill "$p"; log "tunnel closed (pid $p)"; fi
  rm -f "$OPS/tunnel.pid"
}
