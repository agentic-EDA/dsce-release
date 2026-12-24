#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
v=$(realpath "${1:?provide runtime vector directory}")
shift
variant=${1:-base}
# All three group schedulers share the capture datapath.
profile=$variant
trial=$profile
fast_flags=()
case "$profile" in
    tuple) fast_flags=(-DDSCE_ICH_TUPLE);;
    bp_tuple) fast_flags=(-DDSCE_BP_TUPLE);;
    parallel|flow|launch|baseflow|swift|lead)
        fast_flags=(-DDSCE_ICH_TUPLE -DDSCE_BP_TUPLE)
        if [[ $trial != parallel ]]; then fast_flags+=(-DDSCE_FLAT_FLOW); fi
        case "$trial" in launch|swift|lead) fast_flags+=(-DDSCE_STREAM_SETUP);; esac
        case "$trial" in baseflow|swift|lead) fast_flags+=(-DDSCE_EARLY_BASE);; esac
        if [[ $trial == lead ]]; then fast_flags+=(-DDSCE_LOOKAHEAD_ORIG); fi;;
esac
if (( ${#fast_flags[@]} )); then profile=packed;variant=packed;fi
case "$profile" in local_recon|flat_burst|shared_orig|compact|history|dense|packed) variant=feedback;; esac
scheduler=$variant
case "$scheduler" in lookup|commit|credit|feedback) variant=vector;; esac
baseline=$variant
case "$variant" in front|writeback|ssp|group|vector) baseline=capture;; esac
case "$baseline" in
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
        if [[ $baseline != bp ]]; then flags+=(-DDSCE_ICH_PIPE); fi
        if [[ $baseline != burst ]]; then flags+=(-DDSCE_BP_PIPE); fi
        case "$baseline" in early|wait_mode|pack_mode|mode|prefetch|burst_pqr|pqr|capture) flags+=(-DDSCE_EARLY_FLAT);; esac
        case "$baseline" in wait_mode|mode) flags+=(-DDSCE_MODE_WAIT);; esac
        case "$baseline" in pack_mode|mode|prefetch|burst_pqr|pqr|capture) flags+=(-DDSCE_MODE_PACK);; esac
        case "$baseline" in prefetch|pqr|capture) flags+=(-DDSCE_PQR_PREFETCH);; esac
        case "$baseline" in burst_pqr|pqr|capture) flags+=(-DDSCE_PQR_BURST);; esac
        case "$baseline" in capture) flags+=(-DDSCE_PQR_CAPTURE);; esac
        ;;
    *) echo "expected base, ich, flat, both, overlap, grouped schedule, taps, grouped_taps, overlap_taps, fast, burst, bp, stream, early, wait_mode, pack_mode, mode, prefetch, burst_pqr, pqr, capture, front, writeback, ssp, group, vector, lookup, commit, credit, feedback, local_recon, flat_burst, shared_orig, compact, history, dense, packed, tuple, bp_tuple, parallel, flow, launch, baseflow, swift or lead" >&2; exit 2;;
esac
case "$variant" in front|group|vector) flags+=(-DDSCE_GROUP_FRONT);; esac
case "$variant" in writeback|group|vector) flags+=(-DDSCE_GROUP_WRITE);; esac
case "$variant" in ssp|group|vector) flags+=(-DDSCE_GROUP_SSP);; esac
if [[ $variant == vector ]]; then flags+=(-DDSCE_VECTOR_PQR); fi
case "$scheduler" in lookup|feedback) flags+=(-DDSCE_ICH_QUEUE);; esac
case "$scheduler" in commit|feedback) flags+=(-DDSCE_COMMIT_QUEUE);; esac
case "$scheduler" in credit|feedback) flags+=(-DDSCE_RC_QUEUE);; esac
case "$profile" in local_recon|compact|history|dense|packed) flags+=(-DDSCE_LOCAL_RECON);; esac
case "$profile" in flat_burst|compact|history|dense|packed) flags+=(-DDSCE_FLAT_BURST);; esac
case "$profile" in shared_orig|compact|history|dense|packed) flags+=(-DDSCE_SHARED_ORIG);; esac
if [[ $profile == history || $profile == dense || $profile == packed ]]; then flags+=(-DDSCE_ROW_HISTORY); fi
if [[ $profile == dense || $profile == packed ]]; then flags+=(-DDSCE_DENSE_ORIG); fi
if [[ $profile == packed ]]; then flags+=(-DDSCE_PACK_CHROMA); fi
flags+=("${fast_flags[@]}")
r=rtl/arch2code
iface=$r/interfaces/rdy_vld/rdy_vld_if.sv
if [[ ! -f $iface ]]; then iface=${A2C_DIR:?}/interfaces/rdy_vld/rdy_vld_if.sv; fi
if [[ ${DSCE_GROUP_STALL:-0} == 1 ]]; then
    extra=()
    if [[ $variant == vector ]]; then extra+=(--results); fi
    if [[ $scheduler == feedback || ${DSCE_FEEDBACK_STALL:-0} == 1 ]]; then extra+=(--feedback); fi
    variant=$trial-stall
    python3 tests/window/stall_group.py "$r/rtl/dsce_dsce_frame.sv" "$v/$variant.sv" "${extra[@]}"
else
    variant=$trial
fi
sources=()
if [[ -n ${DSCE_R6_MODEL:-} && ($profile == compact || $profile == shared_orig || $profile == history || $profile == dense || $profile == packed) ]]; then
    flags+=(-DDSCE_R6)
    sources+=("$r/user/dsce_row_1rw.sv" "$DSCE_R6_MODEL")
fi
for src in "$r"/rtl/dsce_*.sv; do
    case "$src" in *frame_package.sv|*dsce_verif.sv|*verif_host.sv) continue;; esac
    if [[ $src == "$r/rtl/dsce_dsce_frame.sv" && ${DSCE_GROUP_STALL:-0} == 1 ]]; then src="$v/$variant.sv"; fi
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
