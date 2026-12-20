# Results

Measured on 19-20 Dec 2026. One run per task, so treat this as a working check, not a benchmark.

**Setup:** Windows 11 Home laptop (WSL 2.6.3), sandbox as in this repo. Model on a Colab L4 (24 GB) through the `colab/` module:
- llama.cpp b13219, Qwen4-35B-A3B (a GGUF quant at IQ4_XS)
- 128K context, 1 slot
- about 22.2 of 23 GB GPU memory used, allocated in full at start
- generation about 55 tokens/s

**Harnesses:** OpenCode v2.6.4 and Hermes Agent v1.0.7, configured as in `harnesses/`.

## The 4 eval tasks

| Task | Harness | Result | Wall time | Model calls | Max context | Compactions |
|---|---|---|---|---|---|---|
| 1 coding fix | OpenCode | PASS | 26 s | 7 | 7K | 0 |
| 1 coding fix | Hermes | PASS | 85 s* | 6 | 14K | 0 |
| 2 web research + screenshots | OpenCode | PASS | 278 s | 23 | 26K | 0 |
| 2 web research + screenshots | Hermes | PASS | 172 s | 23 | 22K | 0 |
| 3 multi-step data | OpenCode | PASS | 59 s | 10 | 10K | 0 |
| 3 multi-step data | Hermes | PASS | 75 s | 14 | 14K | 0 |
| 4 long context (~140K tokens) | OpenCode | PASS (5/5 findings) | 370 s | 32 | 114K | 2 |
| 4 long context (~140K tokens) | Hermes | PASS (5/5 findings) | 401 s | 18 | 88K | 3 |

No loops in any run.

**Prompt caching:**
- OpenCode reused its cached prompt well: on task 4, 1.09M tokens came from cache against 222K new.
- Hermes re-read more after compaction: its worst single re-read was 49K tokens, taking 25 s.

\* Hermes asked for reasoning effort "medium". The model's chat template only accepts low/high/xhigh, so the first call of every Hermes run was rejected and retried. `install-harnesses.sh` now sets "high".

At the time, task 2 checked that example.com was refused. It now checks a private address instead, because the egress proxy allows the open web.

## Front door: Hermes orchestrating, OpenCode coding

**Job:** "build a currency converter: research the Frankfurter API's docs, then get a CLI + offline tests made, verify live". The job was given to Hermes only, and never mentioned OpenCode.

- **Run 1 (3 min 48 s):** correct result, but Hermes wrote the code itself. It had seen the routing rule and judged the job small.
- **After making the rule firm** ("all code goes to OpenCode, however small"):
  - **Run 2 (3 min 30 s):** Hermes researched the API and wrote NOTES.md, then ran `opencode run` with a full brief.
  - OpenCode wrote the code and tests, and Hermes verified the result.
  - The tests pass, and the live call works.

## Walls (`sandbox-check`)

19 of 19 checks pass, including after a cold restart of the distro.
