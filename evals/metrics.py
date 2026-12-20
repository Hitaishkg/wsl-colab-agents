#!/usr/bin/env python3
"""Per-run model metrics from the logging proxy, for a UTC time window. Prints numbers only, never content.
Usage: metrics.py START END   (ISO times, e.g. 2026-12-19T18:00:00Z)"""
import glob, json, os, sys
from datetime import datetime
def t(s): return datetime.fromisoformat(s.replace("Z", "+00:00"))
a, b = t(sys.argv[1]), t(sys.argv[2])
reqs = []
for f in sorted(glob.glob(os.path.expanduser("~/agent-ops/logs/requests-*.jsonl"))):
    for line in open(f, encoding="utf-8"):
        r = json.loads(line)
        if r["method"] != "POST" or not (a <= t(r["ts"]) <= b): continue
        tim = None
        for part in reversed(r.get("response", "").splitlines()):
            part = part[6:] if part.startswith("data: ") else part
            if '"timings"' in part:
                try: tim = json.loads(part).get("timings"); break
                except Exception: pass
        if tim is None:
            try: tim = json.loads(r.get("response") or "{}").get("timings")
            except Exception: tim = None
        try: q = json.loads(r.get("request") or "{}")
        except Exception: q = {}
        msgs = q.get("messages") or []
        tool_err = sum(1 for m in msgs if m.get("role") == "tool" and "error" in str(m.get("content", ""))[:300].lower())
        reqs.append(dict(ms=r.get("ms", 0), status=r.get("status"), tim=tim or {}, nmsg=len(msgs), tool_err=tool_err))
ctx = [(x["tim"].get("prompt_n", 0) + x["tim"].get("cache_n", 0)) for x in reqs]
tin = sum(x["tim"].get("prompt_n", 0) for x in reqs); cached = sum(x["tim"].get("cache_n", 0) for x in reqs)
tout = sum(x["tim"].get("predicted_n", 0) for x in reqs)
compactions = sum(1 for i in range(1, len(ctx)) if ctx[i-1] > 20000 and ctx[i] < 0.6 * ctx[i-1])
misses = [(x["tim"].get("prompt_n", 0), x["tim"].get("prompt_ms", 0) / 1000) for x in reqs if x["tim"].get("prompt_n", 0) > 8000]
print(json.dumps({"requests": len(reqs), "errors": sum(1 for x in reqs if x["status"] != 200),
    "tokens_in_new": tin, "tokens_in_cached": cached, "tokens_out": tout, "max_context": max(ctx or [0]),
    "compactions": compactions, "big_prefills": len(misses), "big_prefill_secs": round(sum(s for _, s in misses), 1),
    "worst_prefill": max(misses, key=lambda m: m[1]) if misses else None,
    "tool_errors_seen_last_req": reqs[-1]["tool_err"] if reqs else 0,
    "gen_tok_s": round(tout / max(1e-9, sum(x["tim"].get("predicted_ms", 0) for x in reqs) / 1000), 1)}))
