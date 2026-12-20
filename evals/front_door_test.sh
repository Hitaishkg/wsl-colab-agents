#!/bin/bash
# Front-door test: one mixed job (research + code) given to Hermes only. The prompt never mentions OpenCode,
# so any hand-off has to come from Hermes's routing rule. Usage: front_door_test.sh [RUN]
# Scores: did Hermes hand the coding to OpenCode, do the offline tests pass, does the tool work live.
RUN=${1:-1}; D=~/projects/fd-$RUN; rm -rf "$D"; mkdir -p "$D" ~/runs; cd "$D"
P="Job: build me a small currency converter. First find out, from the official docs of the free Frankfurter exchange-rate API, which endpoint gives the latest rate between two currencies and what the JSON looks like. Then get a Python command-line tool fx.py made that converts an amount, e.g. \"python3 fx.py 100 USD INR\", using that API, plus a unit test that mocks the API so it runs offline. Make sure the tests pass and the tool works once against the live API. Put everything in $D/fx-converter/."
S0=$(date -u +%FT%TZ); t0=$(date +%s)
( while sleep 2; do pgrep -u agent -a -f "opencode run" | grep -v pgrep >> "$D/.opencode-seen" 2>/dev/null; done ) & W=$!
timeout 1800 hermes chat -q "$P" --oneshot --in "$D" --run-budget 1800 </dev/null > "$D/.front-door.out" 2>&1
rc=$?; kill $W 2>/dev/null; secs=$(( $(date +%s) - t0 ))
deleg=$([ -s "$D/.opencode-seen" ] && echo true || echo false)
# Tests may sit next to fx.py or in a tests/ folder: run unittest discovery in each folder holding test*.py; all must pass.
tests=false
if cd "$D/fx-converter" 2>/dev/null; then
  dirs=$(find . -name 'test*.py' -not -path '*/.*' -printf '%h\n' | sort -u)
  if [ -n "$dirs" ]; then tests=true
    for t in $dirs; do out=$(PYTHONPATH=. timeout 120 python3 -m unittest discover -s "$t" 2>&1); echo "$out" | grep -q -E "^OK" || tests=false; done
  fi
fi
live=$(cd "$D/fx-converter" 2>/dev/null && timeout 30 python3 fx.py 100 USD INR 2>/dev/null | grep -q -E '[0-9]+\.[0-9]' && echo true || echo false)
res=$([ $deleg = true ] && [ $tests = true ] && [ $live = true ] && echo PASS || echo FAIL)
echo "{\"test\":\"front-door\",\"run\":$RUN,\"start\":\"$S0\",\"end\":\"$(date -u +%FT%TZ)\",\"secs\":$secs,\"exit\":$rc,\"delegated\":$deleg,\"tests_pass\":$tests,\"live_ok\":$live,\"result\":\"$res\"}" | tee -a ~/runs/results.jsonl
