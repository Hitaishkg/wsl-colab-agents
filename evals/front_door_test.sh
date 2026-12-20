#!/bin/bash
# One mixed job given to Hermes only. It never mentions OpenCode: the routing has to happen by itself.
mkdir -p ~/projects; cd ~/projects
P='Job: build me a small currency converter. First find out, from the official docs of the free Frankfurter exchange-rate API, which endpoint gives the latest rate between two currencies and what the JSON looks like. Then get a Python command-line tool fx.py made that converts an amount, e.g. "python3 fx.py 100 USD INR", using that API, plus a unit test that mocks the API so it runs offline. Make sure the tests pass and the tool works once against the live API. Put everything in ~/projects/fx-converter/.'
S0=$(date -u +%FT%TZ); t0=$(date +%s)
( while sleep 2; do pgrep -u agent -a -f "opencode run" | grep -v pgrep >> ~/projects/.opencode-seen 2>/dev/null; done ) & W=$!
timeout 1800 hermes chat -q "$P" --oneshot --in ~/projects --run-budget 1800 </dev/null > ~/projects/.front-door.out 2>&1
rc=$?; kill $W 2>/dev/null
echo "{\"start\":\"$S0\",\"end\":\"$(date -u +%FT%TZ)\",\"secs\":$(( $(date +%s) - t0 )),\"exit\":$rc}" > ~/projects/.front-door.result
