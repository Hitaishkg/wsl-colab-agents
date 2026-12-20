# Results

Measured on 19-20 Dec 2026: 3 runs per task per harness, plus front-door runs.

**Setup:** Windows 11 Home laptop (WSL 2.6.3), with the sandbox as in this repo. The model ran on a Colab L4 (24 GB) through the `colab/` module:
- llama.cpp b13219, serving a Qwen4-35B-A3B fine-tune (Heretic v3, a GGUF quant at UD-IQ4_XS; see `colab/ops.env.example`)
- 128K context, 1 slot
- about 22.2 of 23 GB GPU memory used
- generation about 55 tokens/s

**Harnesses:** OpenCode v2.6.4 and Hermes Agent v1.0.7, configured as in `harnesses/`.

## The 4 eval tasks: 24 of 24 passed

| Task | Harness | Passed | Time, s: mean (range) | Max context, tokens | Compactions | Model calls |
|---|---|---|---|---|---|---|
| 1 coding fix | OpenCode | 3/3 | 28 (24-35) | 7,059 (6,795-7,281) | 0 | 7 (6-8) |
| 1 coding fix | Hermes | 3/3 | 68 (38-85) | 14,280 (14,232-14,310) | 0 | 7 (6-8) |
| 2 web research + screenshots | OpenCode | 3/3 | 186 (135-278) | 20,508 (17,543-25,737) | 0 | 19 (16-23) |
| 2 web research + screenshots | Hermes | 3/3 | 135 (87-172) | 19,819 (17,675-21,518) | 0 | 16 (10-23) |
| 3 multi-step data | OpenCode | 3/3 | 41 (27-59) | 9,081 (7,087-10,101) | 0 | 8 (6-10) |
| 3 multi-step data | Hermes | 3/3 | 74 (72-75) | 14,597 (13,940-14,950) | 0 | 12 (10-14) |
| 4 long context (~140K tokens) | OpenCode | 3/3 (5/5 findings each) | 336 (300-370) | 113,853 (107,139-120,555) | 2 (1-2) | 28 (25-32) |
| 4 long context (~140K tokens) | Hermes | 3/3 (5/5 findings each) | 475 (401-585) | 93,705 (88,383-97,396) | 3 (3-4) | 28 (18-37) |

What it shows:
- **Both harnesses were reliable** on these tasks with this model: no failures and no loops in 24 runs.
- **OpenCode was faster** on coding and data work, and used about half the context there. Hermes starts each job with a larger system prompt and toolset.
- **Long context:** OpenCode packed more into its window before compacting (about 114K vs 94K). Hermes compacted more often and was slower, with its worst single prompt re-read at 49K tokens (25 s). Every planted finding survived compaction in all 6 runs.
- **Web research** (real browsing, screenshots, and a refused private address) was the noisiest task for both harnesses.

**Caveats:**
- 3 runs per task can show spread, but it's not a benchmark.
- In run 1, task 2 checked that example.com was refused. From run 2 on, it checks a private address instead, because the egress proxy now allows the open web.
- In run 1, Hermes asked for reasoning effort "medium". The model's template accepts only low/high/xhigh, so each Hermes run's first call was rejected and retried. Runs 2 and 3 use "high".

## Front door: Hermes orchestrating, OpenCode coding

**Job:** "build a currency converter: research the Frankfurter API's docs, then get a CLI + offline tests made, verify live". The job was given to Hermes only, and never mentioned OpenCode.

| Run | Handed coding to OpenCode | Offline tests pass | Live call works | Time |
|---|---|---|---|---|
| Before the routing rule was made firm | no (Hermes coded it itself) | yes | yes | 228 s |
| 1 | yes | yes | yes | 210 s |
| 2 | yes | yes (11 tests) | yes | 225 s |
| 3 | yes | yes | yes | 167 s |

- Runs 2 and 3 were scored by `front_door_test.sh`. Run 1 was checked by hand.
- The first scorer missed tests kept in a `tests/` folder and marked run 2 as failed. The scorer is fixed, and run 2 was re-scored (11 tests OK).

## No-prompt check

With `sandbox-ctl approvals off`, Hermes ran a routine command (`echo`) without asking. A command matching the mail deny rule (`... | sendmail ...`) was blocked:

> BLOCKED: this command matches the user-defined deny list

## Walls and controls

- `sandbox-check`: 22 of 22.
- `sandbox-test-features`: 29 of 29.

Both were measured on a fresh install in a throwaway distro after a cold restart, and again on the live sandbox.

## Cost

Rounds 2 and 3, the two front-door runs, the checks above and the probe in `refusal-bench/` together used 3.11 Colab compute units. That includes about 10 minutes lost to a blocked model swap. Round 1 used 1.33 units.
