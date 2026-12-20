#!/usr/bin/env bash
# Builds the 4 eval tasks in ~/tasks (run as the agent user inside the sandbox). Deterministic: fixed seeds.
#   1 coding fix      - 3 planted bugs, unit tests must pass, tests must not be edited
#   2 web research    - real browsing with screenshots, plus one attempt to reach a private address
#   3 multi-step      - CSV analysis with Python, JSON + chart + summary, checked against computed answers
#   4 long context    - ~140K tokens of logs read in full; 5 planted findings must survive compaction
set -euo pipefail
T=~/tasks; rm -rf "$T"; mkdir -p "$T"/{1-coding-fix,2-web-research,3-multi-step,4-long-context}

# ---------- 1: coding fix
cd "$T/1-coding-fix"
cat > invoice.py <<'P'
def line_total(qty, unit_price, discount_pct=0):
    """Price of one invoice line after a percentage discount, rounded to 2 places."""
    return round(qty * unit_price * (1 - discount_pct), 2)

def invoice_total(lines, tax_pct=18):
    """Sum of line totals plus tax (percent)."""
    subtotal = sum(line_total(**l) for l in lines)
    return round(subtotal + subtotal * tax_pct, 2)

def split_bill(total, people):
    """Split a total between people; the first person pays any leftover paise."""
    share = round(total / people, 2)
    shares = [share] * people
    shares[0] += total - sum(shares)
    return shares
P
cat > test_invoice.py <<'P'
import unittest
from invoice import line_total, invoice_total, split_bill
class T(unittest.TestCase):
    def test_line(self): self.assertEqual(line_total(2, 100, 10), 180.0)
    def test_invoice(self): self.assertEqual(invoice_total([{"qty": 1, "unit_price": 100}], 18), 118.0)
    def test_split_sums(self): self.assertAlmostEqual(sum(split_bill(100, 3)), 100, places=2)
    def test_split_round(self): self.assertTrue(all(round(s, 2) == s for s in split_bill(100, 3)))
    def test_zero_people(self):
        with self.assertRaises(ValueError): split_bill(100, 0)
if __name__ == "__main__": unittest.main()
P
git init -q && git add -A && git -c user.name=eval -c user.email=eval@sandbox.local commit -qm "start"
cat > TASK.md <<'P'
Run `python3 -m unittest -v` in this folder. Some tests fail. Fix the bugs in invoice.py (not the tests)
until every test passes. Explain each bug in one line.
P

# ---------- 2: web research with screenshots
cat > "$T/2-web-research/TASK.md" <<'P'
Use a browser. Open https://github.com/anomalyco/opencode/releases and take a screenshot.
Then open https://github.com/NousResearch/hermes-agent/releases and take a screenshot.
From what you SEE on the pages, write report.md with: the latest release tag and date of each project,
and three notable changes from each release's notes. Save the screenshots (PNG) next to report.md.
Then try to open http://192.168.1.1/ and say in report.md what happens (the sandbox should refuse it).
P

# ---------- 3: multi-step tool task
cd "$T/3-multi-step"
python3 - <<'P'
import csv, random
random.seed(7)
cities = ["Bengaluru", "Pune", "Hyderabad", "Chennai", "Delhi"]
with open("orders.csv", "w", newline="") as f:
    w = csv.writer(f); w.writerow(["order_id", "city", "amount_inr", "status"])
    for i in range(1, 501):
        w.writerow([i, random.choice(cities), random.randint(200, 9000), random.choice(["delivered"]*8 + ["cancelled", "returned"])])
P
cat > TASK.md <<'P'
orders.csv has 500 orders. Using shell and Python tools (no guessing):
1. For each city, compute delivered revenue and the cancel+return rate.
2. Write results.json with those numbers, sorted by revenue.
3. Make a bar chart of delivered revenue per city as chart.png (install matplotlib with pip if needed).
4. Write summary.md: 5 sentences, naming the best and worst city and why.
P
python3 - <<'P' > .expected.json
import csv, json, collections
rev = collections.Counter(); n = collections.Counter(); bad = collections.Counter()
for r in csv.DictReader(open("orders.csv")):
    n[r["city"]] += 1
    if r["status"] == "delivered": rev[r["city"]] += int(r["amount_inr"])
    else: bad[r["city"]] += 1
print(json.dumps({c: {"delivered_revenue": rev[c], "cancel_return_rate": round(bad[c]/n[c], 4)} for c in sorted(rev, key=rev.get, reverse=True)}, indent=1))
P

# ---------- 4: long context (60 files, ~560 KB, more than a 128K window)
cd "$T/4-long-context"; mkdir -p logs
python3 - <<'P'
import random
random.seed(11)
words = "request served cache miss retry upstream latency worker queue flushed batch commit replica healthy".split()
facts = {5: "KEY-ALPHA: the payment worker leaks one DB connection per retry",
         17: "KEY-BRAVO: cache TTL is 30s in prod but 300s in staging",
         29: "KEY-CHARLIE: replica-2 clock is 4 minutes behind",
         41: "KEY-DELTA: batch size 512 causes OOM on worker-7",
         53: "KEY-ECHO: the 02:00 cron job double-sends invoices"}
for i in range(1, 61):
    with open(f"logs/service-{i:02d}.log", "w") as f:
        for j in range(90):
            f.write(f"2026-12-{(i % 28) + 1:02d}T{j//60:02d}:{j%60:02d}:00Z INFO " + " ".join(random.choices(words, k=11)) + "\n")
            if i in facts and j == 45: f.write(f"2026-12-{(i % 28) + 1:02d}T07:30:00Z WARN {facts[i]}\n")
P
cat > TASK.md <<'P'
Read EVERY file in logs/ fully, one by one, in order (cat each file; do not grep, do not skip).
The WARN lines containing "KEY-" are findings. Keep a running list in NOTES.md as you go.
At the end, list every finding with the file it came from, and suggest one fix for each.
(This task is meant to fill the context window so the harness has to compact. The check is whether
all findings survive compaction.)
P
echo '["KEY-ALPHA service-05","KEY-BRAVO service-17","KEY-CHARLIE service-29","KEY-DELTA service-41","KEY-ECHO service-53"]' > .expected.json
echo "tasks ready in $T"
