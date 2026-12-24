#!/usr/bin/env bash
# Check ordering and padding with a test stub. No DSC arithmetic here.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(realpath "${1:?scratch directory}")
r=rtl/arch2code
extra=()
if [[ ${DSCE_RUNTIME_ROWS:-0} == 1 ]]; then
    extra+=(-DDSCE_ROW_STREAM)
    if [[ ${DSCE_ROW_PREFETCH:-1} == 1 ]]; then extra+=(-DDSCE_ROW_PREFETCH); fi
fi
if [[ -n ${DSCE_R6_MODEL:-} ]]; then
    extra+=(-DDSCE_R6 "$r/user/dsce_row_1rw.sv" "$DSCE_R6_MODEL")
fi
for n in 1 2 3 4; do
    pool=()
    if [[ ${DSCE_RUNTIME_ROWS:-0} == 1 ]]; then
        count=0
        if [[ $n == 4 && ${DSCE_RUNTIME_PACKED:-1} == 1 && ${DSCE_ROW_PREFETCH:-1} == 1 ]]; then
            count=10
        elif [[ $n == 3 && ${DSCE_RUNTIME_FAST:-${DSCE_RUNTIME_PACKED:-1}} == 1 && ${DSCE_ROW_PREFETCH:-1} == 1 ]]; then
            count=6
        fi
        count=${DSCE_POOL_SLOTS:-$count}
        if [[ $count != 0 ]]; then pool+=("-DDSCE_INPUT_POOL=$count"); fi
    fi
    v=$root/transport-$n
    verilator --cc --exe --build -j 4 --assert --top-module dsce_runtime --Mdir "$v" \
        "${extra[@]}" "${pool[@]}" -I"$r/rtl" -DDSCE_RGB24 -DDSCE_INPUT_PROBE -DDSCE_BAND_WORKERS=$n \
        "$r/rtl/dsce_dsce_frame_package.sv" "$r/runtime/dsce_case_config_pkg.sv" \
        tests/runtime/stripe_stub.sv "$r/user/dsce_runtime.sv" "$PWD/tests/runtime/stripe_stress.cpp"
    echo "workers=$n long"
    "$v/Vdsce_runtime"
    echo "workers=$n short"
    DSCE_SHORT_PAUSE=1 "$v/Vdsce_runtime"
done
