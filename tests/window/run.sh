#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
v=$(realpath "${1:?provide runtime vector directory}")
shift
variant=${1:-base}
case "$variant" in
    base) flags=();;
    ich) flags=(-DDSCE_ICH_WINDOW);;
    flat) flags=(-DDSCE_FLAT_WINDOW);;
    both) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW);;
    overlap) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_OVERLAP_PQR);;
    grouped) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_GROUP_ICH);;
    schedule) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_GROUP_ICH -DDSCE_OVERLAP_PQR);;
    taps) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_PQR_TAPS);;
    grouped_taps) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_GROUP_ICH -DDSCE_PQR_TAPS);;
    overlap_taps) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_OVERLAP_PQR -DDSCE_PQR_TAPS);;
    fast) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_GROUP_ICH -DDSCE_OVERLAP_PQR -DDSCE_PQR_TAPS);;
    burst|bp|stream|early|wait_mode|pack_mode|mode|prefetch|burst_pqr|pqr|capture) flags=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW -DDSCE_GROUP_ICH -DDSCE_OVERLAP_PQR -DDSCE_PQR_TAPS)
        if [[ $variant != bp ]]; then flags+=(-DDSCE_ICH_PIPE); fi
        if [[ $variant != burst ]]; then flags+=(-DDSCE_BP_PIPE); fi
        case "$variant" in early|wait_mode|pack_mode|mode|prefetch|burst_pqr|pqr|capture) flags+=(-DDSCE_EARLY_FLAT);; esac
        case "$variant" in wait_mode|mode) flags+=(-DDSCE_MODE_WAIT);; esac
        case "$variant" in pack_mode|mode|prefetch|burst_pqr|pqr|capture) flags+=(-DDSCE_MODE_PACK);; esac
        case "$variant" in prefetch|pqr|capture) flags+=(-DDSCE_PQR_PREFETCH);; esac
        case "$variant" in burst_pqr|pqr|capture) flags+=(-DDSCE_PQR_BURST);; esac
        if [[ $variant == capture ]];then flags+=(-DDSCE_PQR_CAPTURE);fi;;
    *) echo "expected base, ich, flat, both, overlap, grouped schedule, taps, grouped_taps, overlap_taps, fast, burst, bp, stream, early, wait_mode, pack_mode, mode, prefetch, burst_pqr, pqr or capture" >&2; exit 2;;
esac
r=rtl/arch2code
iface=$r/interfaces/rdy_vld/rdy_vld_if.sv
if [[ ! -f $iface ]]; then iface=${A2C_DIR:?}/interfaces/rdy_vld/rdy_vld_if.sv; fi
sources=()
for src in "$r"/rtl/dsce_*.sv; do
    case "$src" in *frame_package.sv|*dsce_verif.sv|*verif_host.sv) continue;; esac
    sources+=("$src")
done
verilator --cc --exe --build -j 4 --assert -Wno-fatal --top-module probe --Mdir "$v/$variant" "${flags[@]}" \
    -DDSCE_BAND_STREAM -DDSCE_COMPACT_LINE_STORE -DDSCE_COMPACT_PQR -DDSCE_FIXED_SSP -DDSCE_NO_RECON_PROBE \
    -I"$r/rtl" "$iface" "$r/rtl/dsce_dsce_frame_package.sv" "$r/runtime/dsce_case_config_pkg.sv" \
    "${sources[@]}" rtl/direct_leaves.sv "$r/user/dsce_frame_synth_top.sv" tests/window/probe.sv "$PWD/tests/window/check.cpp"
cd "$v"
prefix=$variant
if [[ -n ${DSCE_NO_STALLS:-} ]]; then prefix=$variant-open; fi
trace=()
if [[ ${DSCE_TRACE:-0} == 1 ]]; then trace=("+trace=$prefix"); fi
"$variant/Vprobe" "${trace[@]}" flat ramp checker repeat edge random mixed random2 >"$prefix.csv" 2>"$prefix-stages.csv" || {
    tail "$prefix-stages.csv" >&2
    exit 1
}
cat "$prefix.csv"
