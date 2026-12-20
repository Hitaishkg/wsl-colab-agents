#!/usr/bin/env bash
# Runs the eval suite as the agent user (model must be up). Usage: run_all.sh [first_run] [last_run]
#   default 1 1: each of the 4 tasks once on each harness, then the front-door test once.
# Results: ~/runs/results.jsonl (one JSON line per run). Model-side numbers: in your ops distro,
#   ~/agent-ops/metrics.py START END for each run's start/end (summarise.py does all of them).
cd "$(dirname "$0")"
for R in $(seq "${1:-1}" "${2:-${1:-1}}"); do
  for H in ${HARNESSES:-opencode hermes}; do for N in 1 2 3 4; do bash ./run_test.sh "$H" "$N" "$R"; done; done
  bash ./front_door_test.sh "$R"
done
