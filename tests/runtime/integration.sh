#!/usr/bin/env bash
# Run from repository root, with a fresh output directory and prepared vectors.
set -euo pipefail
out=$(realpath -m "${1:?results}")
main=$(realpath "${2:?runtime vectors}")
edges=$(realpath "${3:?edge vectors}")
mkdir -p "$out"
: "${DSCE_R6_MODEL:?R6 functional model}"
export DSCE_RUNTIME_WORKERS=3 DSCE_POOL_SLOTS=6 DSCE_SIM_THREADS=4 DSCE_METRICS=1
unset DSCE_INTERRUPT DSCE_PAYLOAD_RESET DSCE_INPUT_GAPS DSCE_BLOCK DSCE_PACED DSCE_RASTER
fhd=1920x1080
bash tests/runtime/run.sh "$main" "$fhd" "$fhd" >"$out/full.log" 2>&1
exe="$main/obj/Vdsce_runtime"
DSCE_PACED=1 DSCE_BLOCK=1024 "$exe" "$main" "$fhd" "$fhd" "$fhd" >"$out/burst.log"
DSCE_PACED=1 DSCE_BLOCK=3584 "$exe" "$main" "$fhd" "$fhd" >"$out/slow.log"
DSCE_RASTER=1 DSCE_BLOCK=1024 "$exe" "$main" "$fhd" "$fhd" >"$out/raster.log"
DSCE_RASTER=1 DSCE_BLOCK=3584 "$exe" "$main" "$fhd" "$fhd" >"$out/heavy.log"
DSCE_INTERRUPT=1 "$exe" "$main" 640x480 800x600 >"$out/reset.log"
DSCE_PAYLOAD_RESET=1 "$exe" "$edges" 640x481 >"$out/deep.log"
mkdir -p "$out/mix/inputs" "$out/mix/cases"
for d in inputs cases; do
    ln -s "$main/$d/640x480" "$edges/$d/640x481" "$main/$d/$fhd" "$out/mix/$d/"
done
"$exe" "$out/mix" 640x480 640x481 "$fhd" 640x480 >"$out/switch.log"
python3 tests/runtime/acceptance.py --logs "$out" --csv "$out/frames.csv"
