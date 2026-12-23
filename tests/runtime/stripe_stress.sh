#!/usr/bin/env bash
# Check ordering and padding with a test stub. No DSC arithmetic here.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(realpath "${1:?scratch directory}")
r=rtl/arch2code
for n in 1 2 3 4; do
    v=$root/transport-$n
    verilator --cc --exe --build -j 4 --assert --top-module dsce_runtime --Mdir "$v" \
        -I"$r/rtl" -DDSCE_RGB24 -DDSCE_INPUT_PROBE -DDSCE_BAND_WORKERS=$n \
        "$r/rtl/dsce_dsce_frame_package.sv" "$r/runtime/dsce_case_config_pkg.sv" \
        tests/runtime/stripe_stub.sv "$r/user/dsce_runtime.sv" "$PWD/tests/runtime/stripe_stress.cpp"
    echo "workers=$n long"
    "$v/Vdsce_runtime"
    echo "workers=$n short"
    DSCE_SHORT_PAUSE=1 "$v/Vdsce_runtime"
done
