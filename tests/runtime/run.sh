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
                                if [[ ${DSCE_RUNTIME_GROUP:-1} == 1 ]]; then windows+=(-DDSCE_GROUP_FRONT -DDSCE_GROUP_WRITE -DDSCE_GROUP_SSP); fi;;
                            *) echo "expected 0, 1 or capture" >&2; exit 2;;
                        esac;;
                    1) windows+=(-DDSCE_MODE_PACK -DDSCE_MODE_WAIT);;
                    *) echo "expected 0, pack or 1 for DSCE_RUNTIME_MODE" >&2; exit 2;;
                esac
            fi
        fi
    fi
fi
verilator --cc --exe --build -j 4 --assert -Wno-fatal --top-module dsce_runtime --Mdir "$v/obj" \
    "${windows[@]}" -DDSCE_BAND_STREAM -DDSCE_COMPACT_LINE_STORE -DDSCE_COMPACT_PQR -DDSCE_FIXED_SSP -DDSCE_NO_RECON_PROBE \
    -I"$r/rtl" "$iface" "$r/rtl/dsce_dsce_frame_package.sv" "$r/runtime/dsce_case_config_pkg.sv" \
    "${sources[@]}" rtl/direct_leaves.sv "$r/user/dsce_frame_synth_top.sv" "$r/user/dsce_runtime.sv" "$PWD/tests/runtime/check.cpp"
if (( !$# )); then set -- 640x480 1280x720 1920x1080 800x600; fi
"$v/obj/Vdsce_runtime" "$v" "$@"
