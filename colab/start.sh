#!/usr/bin/env bash
# Start the model on Colab and open the private tunnel. Safe to run again: it reuses what is already up.
set -uo pipefail
source "$HOME/agent-ops/lib.sh"
t0=$(date +%s)
if ! session_alive; then
  log "creating $GPU runtime '$SESSION'"
  # Retry when Colab has no capacity (HTTP 503), every 3 minutes for up to 30; stop at once on anything else (e.g. login).
  for try in $(seq 1 10); do
    out=$(c new -s "$SESSION" --gpu "$GPU" 2>&1); echo "$out" | tail -2 >&2
    session_alive && break
    if echo "$out" | grep -q "HTTP 503"; then
      [ "$try" = 10 ] && { log "no $GPU capacity after 30 minutes, giving up"; exit 1; }
      log "no $GPU free right now (HTTP 503), retry $try of 9 in 3 minutes"; sleep 180
    elif echo "$out" | grep -q -i -E "auth|login|credential|401|403"; then
      log "Colab login problem, not retrying. Run: colab login"; exit 1
    else
      log "could not create the runtime (not a capacity error), not retrying"; exit 1
    fi
  done
fi
if ! remote_healthy; then
  log "uploading and launching the model server"
  c upload -s "$SESSION" "$OPS/remote_start.sh" /content/remote_start.sh >/dev/null || { log "upload failed"; exit 1; }
  c upload -s "$SESSION" "$OPS/ops.env" /content/ops.env >/dev/null || { log "upload failed"; exit 1; }
  rssh bash -c "nohup bash /content/remote_start.sh $MODEL_PORT >/dev/null 2>&1 &" || true
  for i in $(seq 120); do remote_healthy && break; sleep 5; done
  remote_healthy || { log "model did not become healthy within 10 min; see /content/remote_start.log on the runtime"; exit 1; }
fi
log "model healthy on the runtime"
local_healthy || open_tunnel || exit 1
log "ready in $(( $(date +%s) - t0 )) s: http://127.0.0.1:$TUNNEL_PORT"
