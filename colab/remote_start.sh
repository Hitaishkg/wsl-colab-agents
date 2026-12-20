#!/usr/bin/env bash
# Runs ON the Colab runtime (uploaded and started by start.sh over colab ssh).
# Installs a pinned llama.cpp, downloads the model named in ops.env and serves it on 127.0.0.1 only.
set -euo pipefail
source /content/ops.env
PORT="${1:-$MODEL_PORT}"
LOG=/content/remote_start.log
exec >>"$LOG" 2>&1
echo "$(date -u +%FT%TZ) remote_start begin"
if curl -s -m 2 "http://127.0.0.1:$PORT/health" | grep -q ok; then echo "already running"; exit 0; fi
LLAMA="$HOME/.local/bin/llama"
if [ ! -x "$LLAMA" ]; then
  curl -LsSf https://llama.app/install.sh | LLAMA_VERSION="$LLAMA_VERSION" SKIP_ROCM=1 SKIP_VULKAN=1 sh
fi
read -r MODEL IMAGES < <(MODEL_REPO="$MODEL_REPO" MODEL_REV="$MODEL_REV" MODEL_FILES="$MODEL_FILES" MMPROJ_FILE="${MMPROJ_FILE:-}" python3 - <<'PY'
import os
from huggingface_hub import hf_hub_download
R, V = os.environ["MODEL_REPO"], os.environ["MODEL_REV"]
paths = [hf_hub_download(R, f, revision=V) for f in os.environ["MODEL_FILES"].split()]
mm = os.environ.get("MMPROJ_FILE") or ""
print(paths[0], hf_hub_download(R, mm, revision=V) if mm else "-")
PY
)
echo "$(date -u +%FT%TZ) files ready"
MM=(); [ "$IMAGES" != "-" ] && MM=(--mmproj "$IMAGES")
# shellcheck disable=SC2086
nohup setsid "$LLAMA" serve -m "$MODEL" "${MM[@]}" --host 127.0.0.1 --port "$PORT" $LLAMA_ARGS \
  >/content/server.log 2>&1 < /dev/null &
echo "$(date -u +%FT%TZ) server launched pid $!"
