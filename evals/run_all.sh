#!/usr/bin/env bash
# Runs all 4 eval tasks on both harnesses, one after another (as the agent user, model must be up).
# Results: ~/runs/results.jsonl. Model-side numbers: in your ops distro, ~/agent-ops/metrics.py START END per run.
cd "$(dirname "$0")"
for H in ${HARNESSES:-opencode hermes}; do for N in 1 2 3 4; do bash ./run_test.sh "$H" "$N"; done; done
