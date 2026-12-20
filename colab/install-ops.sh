#!/usr/bin/env bash
# Optional module: an on-demand model on a Colab GPU, reached through a private SSH tunnel and a logging proxy.
# Run in your normal WSL distro (NOT the sandbox):  bash colab/install-ops.sh
set -euo pipefail
cd "$(dirname "$0")"
OPS=$HOME/agent-ops
mkdir -p "$OPS/logs"; chmod 700 "$OPS" "$OPS/logs"
install -m 700 lib.sh start.sh stop.sh up.sh watchdog.sh remote_start.sh agent-strict "$OPS/"
install -m 600 logproxy.py "$OPS/"
install -m 700 ../evals/metrics.py "$OPS/"
[ -f "$OPS/ops.env" ] && echo "kept your existing $OPS/ops.env" || install -m 600 ops.env.example "$OPS/ops.env"

if ! command -v colab >/dev/null; then
  echo "Next: install Google's Colab CLI, then sign in:"
  echo "  uv tool install google-colab-cli --with keyrings.alt   &&   colab login"
fi
if [ ! -f "$HOME/.ssh/colab_ed25519" ]; then
  echo "Next: make an SSH key used only for Colab runtimes:"
  echo "  ssh-keygen -t ed25519 -f ~/.ssh/colab_ed25519 -C colab-only"
fi
echo "Installed in $OPS. Edit $OPS/ops.env to pick the GPU and model, then run: ~/agent-ops/up.sh"
