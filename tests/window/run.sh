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
    *) echo "expected base, ich, flat or both" >&2; exit 2;;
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
"$variant/Vprobe" flat ramp checker repeat edge random mixed random2 >"$variant.csv"
cat "$variant.csv"
