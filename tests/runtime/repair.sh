#!/usr/bin/env bash
# Always rebuild from the unmodified netlist. Reuse earlier STA decisions only.
set -euo pipefail
base=${1:?original mapping}
out=${2:?output directory}
plan=(--probe "$base/probe")
if [[ -n ${3:-} ]]; then
    python3 tests/runtime/tune.py "$3"
    plan+=(--previous "$3" --plan "$3/next.csv")
fi
lib=$(python3 tests/runtime/nangate.py)
python3 tests/runtime/repair_map.py "$base" "$out" "$lib" "${plan[@]}"
DSCE_REPAIR=1 bash tests/runtime/pair_sta.sh "$out" pair_top
