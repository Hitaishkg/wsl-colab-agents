#!/usr/bin/env bash
# Installs the agent's tools as the "agent" user, no root needed. Run inside the sandbox's agent shell:
#   bash /path/to/harnesses/install-harnesses.sh
# Everything goes into /home/agent. Versions are pinned; change them here on purpose, not by auto-update.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -un)" = agent ] || { echo "run as the agent user (open the sandbox, then run this)"; exit 1; }
source /etc/profile.d/agent-proxy.sh

OPENCODE_VERSION=v2.6.4
OPENCODE_SHA256=df2551f1e95cb7f2a2582643303693faf09d0cda16689d5f9f7b1ff380bdd170   # opencode-linux-x64.tar.gz
HERMES_COMMIT=364f6582025d4c9c85690e1030924699f175b02d                               # Hermes Agent v1.0.7
HERMES_INSTALLER_SHA256=${HERMES_INSTALLER_SHA256:-}   # optional: pin the installer script too
NVM_VERSION=v0.40.3
MODEL_URL=${MODEL_URL:-http://127.0.0.1:4000/v1}         # the logging proxy (see colab/)

mkdir -p ~/.local/bin ~/dl ~/.config/opencode ~/.config/pip ~/projects

# --- shell environment for every login shell (interactive or not)
install -m 644 agent-env ~/.agent-env
grep -q .agent-env ~/.profile || sed -i '1i [ -f ~/.agent-env ] && . ~/.agent-env' ~/.profile
grep -q .agent-env ~/.bashrc || echo '[ -f ~/.agent-env ] && . ~/.agent-env' >> ~/.bashrc

# --- OpenCode: exact release, checksum verified
curl -fsSL -o ~/dl/oc.tgz "https://github.com/anomalyco/opencode/releases/download/$OPENCODE_VERSION/opencode-linux-x64.tar.gz"
echo "$OPENCODE_SHA256  $HOME/dl/oc.tgz" | sha256sum -c -
tar -xzf ~/dl/oc.tgz -C ~/.local/bin && rm ~/dl/oc.tgz
sed "s#http://127.0.0.1:4000/v1#$MODEL_URL#" opencode.json > ~/.config/opencode/opencode.json

# --- Hermes Agent: pinned to a release commit
curl -fsSL -o ~/dl/hermes_install.sh https://hermes-agent.nousresearch.com/install.sh
echo "hermes installer sha256: $(sha256sum ~/dl/hermes_install.sh | cut -d' ' -f1)"
[ -z "$HERMES_INSTALLER_SHA256" ] || echo "$HERMES_INSTALLER_SHA256  $HOME/dl/hermes_install.sh" | sha256sum -c -
bash ~/dl/hermes_install.sh --commit "$HERMES_COMMIT" --skip-setup --non-interactive </dev/null
export PATH=$HOME/.local/bin:$PATH
hermes pm install chromium </dev/null || echo "WARNING: Hermes browser (chromium) not installed; retry: hermes pm install chromium"
for kv in "model.provider custom" "model.base_url $MODEL_URL" "model.default local" "model.context_length 131072" \
          "approvals.mode manual" "compression.threshold 0.75" "updates.check false" "stt.enabled false" \
          "web.search_backend ddgs"; do
  hermes config set $kv </dev/null >/dev/null && echo "hermes: $kv"
done
# Commands that send mail or post publicly stay blocked even with approvals off (sandbox-ctl approvals off).
# Hermes matches these against terminal commands only; mail or posts sent through a browser are not covered.
hermes config set approvals.deny '["*sendmail*", "*smtplib*", "*swaks*", "*mailx *", "*mutt *", "*smtp://*", "*smtps://*", "*gh issue create*", "*gh pr create*", "*gh release create*", "*gh gist create*", "*himalaya*send*", "*himalaya*reply*", "*himalaya*forward*"]' </dev/null >/dev/null && echo "hermes: approvals.deny (mail, public posting)"
# Reasoning level: Qwen-style templates accept low/high/xhigh only, not Hermes's default "medium".
sed -i 's/^  reasoning_effort: "medium"$/  reasoning_effort: "high"/' ~/.hermes/config.yaml
grep -q OPENAI_API_KEY ~/.hermes/.env 2>/dev/null || echo "OPENAI_API_KEY=local-no-key" >> ~/.hermes/.env
# Keyless web search (DuckDuckGo) inside Hermes's own environment
V=$(ls -d ~/.hermes/installs/*/environments/*/venv | head -1)
UV=$(ls ~/.hermes/tools/uv-*/uv | head -1)
"$UV" pip install --python "$V/bin/python" -q ddgs
ln -sf "$UV" ~/.local/bin/uv
# Hermes as the front door, OpenCode as its coding worker
hermes skills install official/autonomous-ai-agents/opencode --yes </dev/null
grep -q "front door and orchestrator" ~/.hermes/SOUL.md 2>/dev/null || { echo; echo; cat hermes-routing.md; } >> ~/.hermes/SOUL.md

# --- user-level installs for the agent: pip (user), nvm + Node LTS, Rust (cargo)
printf "[global]\nuser = true\nbreak-system-packages = true\n" > ~/.config/pip/pip.conf
curl -fsSL -o ~/dl/get-pip.py https://bootstrap.pypa.io/get-pip.py && python3 ~/dl/get-pip.py -q --user --break-system-packages && rm ~/dl/get-pip.py
curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" | PROFILE=/dev/null bash >/dev/null
export NVM_DIR=$HOME/.nvm; . "$NVM_DIR/nvm.sh"; nvm install --lts >/dev/null
curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --no-modify-path >/dev/null

echo
for t in opencode hermes node npm pip uv cargo; do printf "%-9s %s\n" "$t" "$(command -v $t >/dev/null || [ -x ~/.cargo/bin/$t ] && echo ok || echo MISSING)"; done
echo "Done. Open a new agent shell, then: hermes   (or opencode)"
