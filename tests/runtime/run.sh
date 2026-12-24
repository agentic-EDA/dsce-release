#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
v=$(realpath "${1:?provide runtime vector directory}")
shift
r=rtl/arch2code
iface=$r/interfaces/rdy_vld/rdy_vld_if.sv
if [[ ! -f $iface ]]; then iface=${A2C_DIR:?}/interfaces/rdy_vld/rdy_vld_if.sv; fi
sources=()
for src in "$r"/rtl/dsce_*.sv; do
    case "$src" in *frame_package.sv|*dsce_verif.sv|*verif_host.sv) continue;; esac
    sources+=("$src")
done
windows=()
rgb24_default=0
row_default=0
packed_default=0
fast_default=0
if [[ ${DSCE_RUNTIME_WINDOWS:-1} == 1 ]]; then
    windows=(-DDSCE_ICH_WINDOW -DDSCE_FLAT_WINDOW)
    if [[ ${DSCE_RUNTIME_SCHEDULE:-1} == 1 ]]; then
        windows+=(-DDSCE_OVERLAP_PQR -DDSCE_GROUP_ICH -DDSCE_PQR_TAPS)
        if [[ ${DSCE_RUNTIME_PIPE:-1} == 1 ]]; then
            windows+=(-DDSCE_ICH_PIPE -DDSCE_BP_PIPE)
            if [[ ${DSCE_RUNTIME_EARLY_FLAT:-1} == 1 ]]; then
                windows+=(-DDSCE_EARLY_FLAT)
                case ${DSCE_RUNTIME_MODE:-pack} in
                    0) ;;
                    pack) windows+=(-DDSCE_MODE_PACK)
                        case ${DSCE_RUNTIME_PQR:-capture} in
                            0) ;;
                            1) windows+=(-DDSCE_PQR_PREFETCH -DDSCE_PQR_BURST);;
                            capture) windows+=(-DDSCE_PQR_PREFETCH -DDSCE_PQR_BURST -DDSCE_PQR_CAPTURE)
                                if [[ ${DSCE_RUNTIME_GROUP:-1} == 1 ]]; then
                                    windows+=(-DDSCE_GROUP_FRONT -DDSCE_GROUP_WRITE -DDSCE_GROUP_SSP)
                                    if [[ ${DSCE_RUNTIME_VECTOR:-1} == 1 ]]; then
                                        windows+=(-DDSCE_VECTOR_PQR)
                                        if [[ ${DSCE_RUNTIME_FEEDBACK:-1} == 1 ]]; then
                                            windows+=(-DDSCE_ICH_QUEUE -DDSCE_COMMIT_QUEUE -DDSCE_RC_QUEUE)
                                            if [[ ${DSCE_RUNTIME_COMPACT:-1} == 1 ]]; then
                                                windows+=(-DDSCE_LOCAL_RECON -DDSCE_FLAT_BURST -DDSCE_SHARED_ORIG)
                                                if [[ ${DSCE_RUNTIME_HISTORY:-1} == 1 ]]; then
                                                    windows+=(-DDSCE_ROW_HISTORY)
                                                    packed_default=${DSCE_RUNTIME_PACKED:-1}
                                                    fast_default=${DSCE_RUNTIME_FAST:-$packed_default}
                                                    if [[ ${DSCE_PACK_CHROMA:-$packed_default} == 1 ]]; then windows+=(-DDSCE_PACK_CHROMA); fi
                                                fi
                                                if [[ ${DSCE_DENSE_ORIG:-$packed_default} == 1 ]]; then windows+=(-DDSCE_DENSE_ORIG); fi
                                                row_default=1
                                            fi
                                        fi
                                        rgb24_default=1
                                    fi
                                fi;;
                            *) echo "expected 0, 1 or capture" >&2; exit 2;;
                        esac;;
                    1) windows+=(-DDSCE_MODE_PACK -DDSCE_MODE_WAIT);;
                    *) echo "expected 0, pack or 1 for DSCE_RUNTIME_MODE" >&2; exit 2;;
                esac
            fi
        fi
    fi
fi
# Fast scheduling uses the packed three-plane return format and a shared
# synchronous RGB port. Preserve the earlier schedules for the ablations.
if [[ $fast_default == 1 && ${DSCE_DENSE_ORIG:-$packed_default} == 1 && ${DSCE_PACK_CHROMA:-$packed_default} == 1 ]]; then
    windows+=(-DDSCE_ICH_TUPLE -DDSCE_BP_TUPLE -DDSCE_FLAT_FLOW -DDSCE_STREAM_SETUP -DDSCE_EARLY_BASE)
    if [[ ${DSCE_ICH_PREFETCH:-1} == 1 ]]; then windows+=(-DDSCE_LOOKAHEAD_ORIG); fi
else
    fast_default=0
fi
cpp=()
# Keep historical schedules on their original byte-wide interface unless
# the caller explicitly asks for the RGB24-only experiment.
if [[ ${DSCE_RUNTIME_RGB24:-$rgb24_default} == 1 ]]; then
    windows+=(-DDSCE_RGB24)
    workers=${DSCE_RUNTIME_WORKERS:-$rgb24_default}
    case "$workers" in
        0) ;;
        1|2|3|4) windows+=("-DDSCE_BAND_WORKERS=$workers")
            if [[ ${DSCE_RUNTIME_ROWS:-$row_default} == 1 ]]; then
                windows+=(-DDSCE_ROW_STREAM)
                pool=0
                if [[ $workers == 4 && $packed_default == 1 && ${DSCE_ROW_PREFETCH:-1} == 1 ]]; then
                    pool=10
                elif [[ $workers == 3 && $fast_default == 1 && ${DSCE_ROW_PREFETCH:-1} == 1 ]]; then
                    pool=6
                fi
                pool=${DSCE_POOL_SLOTS:-$pool}
                case "$pool" in
                    0) ;;
                    [1-9]|1[0-9]|20) windows+=("-DDSCE_INPUT_POOL=$pool");;
                    *) echo "DSCE_POOL_SLOTS must be 0..20" >&2; exit 2;;
                esac
                if [[ ${DSCE_ROW_PREFETCH:-1} == 1 ]]; then windows+=(-DDSCE_ROW_PREFETCH); fi
            fi;;
        *) echo "DSCE_RUNTIME_WORKERS must be 0..4" >&2; exit 2;;
    esac
    cpp+=(-DDSCE_INPUT_PROBE -CFLAGS -DDSCE_RGB24)
elif [[ ${DSCE_RUNTIME_WORKERS:-0} != 0 ]]; then
    echo "Parallel stripes require DSCE_RUNTIME_RGB24=1" >&2
    exit 2
fi
if [[ -n ${DSCE_R6_MODEL:-} && ${1:-} != --memory ]]; then
    windows+=(-DDSCE_R6)
    sources+=("$r/user/dsce_row_1rw.sv" "$DSCE_R6_MODEL")
fi
rtl=("${windows[@]}" -DDSCE_BAND_STREAM -DDSCE_COMPACT_LINE_STORE -DDSCE_COMPACT_PQR -DDSCE_FIXED_SSP -DDSCE_NO_RECON_PROBE
     -I"$r/rtl" "$iface" "$r/rtl/dsce_dsce_frame_package.sv" "$r/runtime/dsce_case_config_pkg.sv"
     "${sources[@]}" rtl/direct_leaves.sv "$r/user/dsce_frame_synth_top.sv" "$r/user/dsce_runtime.sv")
if [[ ${1:-} == --r6 ]]; then
    : "${DSCE_R6_MODEL:?provide the 256x8 SRAM model}"
    post=""
    if [[ -n ${2:-} ]]; then post="; script $2"; fi
    yosys -Q -m slang -p "read_slang --keep-hierarchy --no-proc --top dsce_runtime ${rtl[*]};
        select -write $v/macros.txt t:dsce_sram_256x8_1rw*$post"
    exit
fi
if [[ ${1:-} == --memory ]]; then
    extra=""
    if [[ $row_default == 1 ]]; then extra='dsce_pixel_frontend*'; fi
    # Collect logical memories before technology mapping. Keep the engine
    # hierarchy to separate wrapper banks from reconstructed line stores.
    yosys -Q -m slang -p "read_slang --keep-hierarchy --top dsce_runtime ${rtl[*]};
        select dsce_runtime dsce_line_store* $extra; proc; opt; memory_collect; opt_clean;
        write_rtlil -selected \"$v/memories.il\""
    exit
fi
parallel=()
if [[ ${DSCE_SIM_THREADS:-1} == 4 ]]; then parallel=(--threads 4 --output-groups 32); fi
verilator "${parallel[@]}" --cc --exe --build -j 4 --assert -Wno-fatal --top-module dsce_runtime --Mdir "$v/obj" \
    "${rtl[@]}" "${cpp[@]}" "$PWD/tests/runtime/check.cpp"
if (( !$# )); then set -- 640x480 1280x720 1920x1080 800x600; fi
"$v/obj/Vdsce_runtime" "$v" "$@"
