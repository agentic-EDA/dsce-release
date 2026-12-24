#!/usr/bin/env bash
# Fresh directory, main runtime vectors and boundary-height vectors.
set -euo pipefail
out=$(realpath -m "${1:?new output directory}")
main=$(realpath "${2:?main vectors}")
edges=$(realpath "${3:?edge vectors}")
: "${DSCE_R6_MODEL:?R6 functional model}"
unset DSCE_INTERRUPT DSCE_PAYLOAD_RESET DSCE_INPUT_GAPS DSCE_BLOCK DSCE_PACED DSCE_RASTER DSCE_SYNC_RESET_CHECK
export DSCE_RUNTIME_WORKERS=3 DSCE_POOL_SLOTS=6 DSCE_SIM_THREADS=4 DSCE_METRICS=1
for d in inputs cases; do
    mkdir -p "$out/$d"
    ln -s "$main/$d/640x480" "$edges/$d/640x481" "$main/$d/1920x1080" "$out/$d/"
done
DSCE_SYNC_RESET_CHECK=1 DSCE_INTERRUPT=1 bash tests/runtime/run.sh "$out" 640x480 >"$out/reset.log" 2>&1
exe="$out/obj/Vdsce_runtime"
DSCE_SYNC_RESET_CHECK=1 DSCE_PAYLOAD_RESET=1 "$exe" "$edges" 640x481 >"$out/deep.log"
DSCE_RASTER=1 DSCE_BLOCK=1024 "$exe" "$main" 1920x1080 1920x1080 >"$out/raster.log"
"$exe" "$out" 640x480 640x481 1920x1080 640x480 >"$out/switch.log"
python3 tests/runtime/repair_video.py "$out"
