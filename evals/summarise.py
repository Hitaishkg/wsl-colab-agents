#!/usr/bin/env python3
"""Turns eval runs into a results table: pass rate, then mean and range of time, max context and compactions.
Run in your ops distro (it reads the logging proxy's logs through metrics.py), feeding it the sandbox's results:
  wsl -d agent-sandbox -u root -- cat /home/agent/runs/results.jsonl | python3 summarise.py [--since 2026-12-20]
Prints a Markdown table. Never reads or prints prompt or answer text, only counts."""
import json, os, statistics, subprocess, sys
from collections import defaultdict

since = sys.argv[sys.argv.index("--since") + 1] if "--since" in sys.argv else ""
metrics = os.path.join(os.path.dirname(os.path.abspath(__file__)), "metrics.py")
if not os.path.exists(metrics):
    metrics = os.path.expanduser("~/agent-ops/metrics.py")
groups = defaultdict(list)
for line in sys.stdin:
    line = line.strip()
    if not line.startswith("{"):
        continue
    r = json.loads(line)
    if r["start"] < since:
        continue
    m = json.loads(subprocess.run([sys.executable, metrics, r["start"], r["end"]], capture_output=True, text=True).stdout or "{}")
    key = ("front door", "Hermes -> OpenCode") if r.get("test") == "front-door" else (r["task"], r["harness"])
    groups[key].append((r, m))


def stat(xs):
    xs = [x for x in xs if x is not None]
    if not xs:
        return "-"
    mean = statistics.mean(xs)
    return f"{mean:,.0f} ({min(xs):,.0f}-{max(xs):,.0f})" if len(xs) > 1 else f"{mean:,.0f}"


print("| Task | Harness | Passed | Time, s: mean (range) | Max context, tokens | Compactions | Model calls |")
print("|---|---|---|---|---|---|---|")
for (task, h), runs in sorted(groups.items()):
    ok = sum(1 for r, _ in runs if str(r["result"]).startswith("PASS"))
    print(f"| {task} | {h} | {ok}/{len(runs)} | {stat([r['secs'] for r, _ in runs])} | "
          f"{stat([m.get('max_context') for _, m in runs])} | {stat([m.get('compactions') for _, m in runs])} | "
          f"{stat([m.get('requests') for _, m in runs])} |")
fd = [r for (t, _), rs in groups.items() if t == "front door" for r, _ in rs]
if fd:
    print(f"\nFront door: delegated to OpenCode in {sum(1 for r in fd if r.get('delegated'))}/{len(fd)}, "
          f"tests passed in {sum(1 for r in fd if r.get('tests_pass'))}/{len(fd)}, "
          f"live call worked in {sum(1 for r in fd if r.get('live_ok'))}/{len(fd)}.")
