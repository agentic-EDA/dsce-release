#!/usr/bin/env bash
# Probe the FHD sensitivity to input pool depth. Each setting needs a fresh build.
set -euo pipefail
out=$(realpath -m "${1:?fresh directory}")
main=$(realpath "${2:?runtime vectors}")
export DSCE_POOL_SLOTS="${3:?pool slots}" DSCE_RUNTIME_WORKERS=3 DSCE_SIM_THREADS=4 DSCE_METRICS=1
: "${DSCE_R6_MODEL:?R6 functional model}"
unset DSCE_INTERRUPT DSCE_PAYLOAD_RESET DSCE_INPUT_GAPS DSCE_BLOCK DSCE_PACED DSCE_RASTER
mkdir -p "$out"
ln -s "$main/inputs" "$main/cases" "$out/"
bash tests/runtime/run.sh "$out" 1920x1080 >"$out/full.log" 2>&1
DSCE_RASTER=1 DSCE_BLOCK=1024 "$out/obj/Vdsce_runtime" "$out" 1920x1080 1920x1080 >"$out/raster.log"
