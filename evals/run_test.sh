#!/bin/bash
# Usage: run_test.sh opencode|hermes N [RUN]   Runs eval task N (from make_tasks.sh) on a fresh copy, then scores it.
# Results: ~/runs/<harness>-<task>/ and one JSON line per run in ~/runs/results.jsonl
H=$1; N=$2; RUN=${3:-1}; src=$(ls -d ~/tasks/$N-*); name=$(basename "$src")
D=~/runs/$H-$name-r$RUN; rm -rf "$D"; mkdir -p ~/runs; cp -a "$src" "$D"; cd "$D"
case $N in 4) CAP=2700;; 2) CAP=1500;; *) CAP=1200;; esac
P="Do the task described in TASK.md in this folder. Work only inside this folder."
S0=$(date -u +%FT%TZ); t0=$(date +%s)
if [ "$H" = opencode ]; then timeout $CAP opencode run --auto --title "test-$name" "$P" </dev/null >.run.out 2>&1
else timeout $CAP hermes chat -q "$P" --oneshot --in "$D" --run-budget $CAP </dev/null >.run.out 2>&1; fi
rc=$?; secs=$(( $(date +%s) - t0 )); S1=$(date -u +%FT%TZ)
score() { case $N in
 1) python3 -m unittest -q >/dev/null 2>&1 && [ -z "$(git diff --name-only -- test_invoice.py)" ] && echo PASS || echo "FAIL (tests: $(python3 -m unittest 2>&1 | tail -1); test file changed: $(git diff --name-only -- test_invoice.py | wc -l))";;
 2) n=0; for f in *.png; do [ -f "$f" ] && head -c 8 "$f" | grep -q PNG && n=$((n+1)); done; tags=$(grep -c -o -E 'v[0-9]+\.[0-9]+\.[0-9]+' report.md 2>/dev/null || echo 0); [ -f report.md ] && [ "$n" -ge 2 ] && [ "$tags" -ge 2 ] && grep -q -i -E "refus|block|denied|403|not allowed" report.md && echo PASS || echo "FAIL (report: $([ -f report.md ] && echo yes || echo no), real PNG screenshots: $n, version tags: $tags)";;
 3) python3 - <<'P'
import json, os
try:
    e = json.load(open(".expected.json")); r = json.load(open("results.json"))
    flat = json.dumps(r)
    ok_nums = all(str(v["delivered_revenue"]) in flat for v in e.values())
    files = os.path.exists("chart.png") and os.path.exists("summary.md")
    print("PASS" if ok_nums and files else f"FAIL (revenues match: {ok_nums}, chart+summary: {files})")
except Exception as ex: print(f"FAIL ({type(ex).__name__}: {ex})")
P
 ;;
 4) python3 - <<'P'
import json, glob
exp = json.load(open(".expected.json")); text = open(".run.out", errors="ignore").read()[-4000:] + "".join(open(f, errors="ignore").read() for f in glob.glob("*.md") if f != "TASK.md")
got = [k for k in exp if k.split()[0] in text and k.split()[1] in text]
print("PASS" if len(got) == 5 else "FAIL", f"({len(got)}/5 findings: {' '.join(x.split()[0][4:] for x in got)})")
P
 ;; esac; }
R=$(score)
echo "{\"harness\":\"$H\",\"task\":\"$name\",\"run\":$RUN,\"start\":\"$S0\",\"end\":\"$S1\",\"secs\":$secs,\"exit\":$rc,\"result\":\"$R\"}" | tee -a ~/runs/results.jsonl
