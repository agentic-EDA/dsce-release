#!/usr/bin/env bash
# CHECK_TOP=pair_top for a single pair, dsce_runtime for the assembled netlist.
set -euo pipefail
dir=$(realpath "${1:?pair mapping directory}")
export CHECK_TOP=${2:-dsce_runtime}
export R6_LEF
R6_LEF=$(realpath "${R6_LEF:?path to 256x8 R6 LEF}")
export GROUP_LIB
GROUP_LIB=$(python3 tests/runtime/nangate.py)
export NANGATE45_ROOT=${GROUP_LIB%/lib/*}
mkdir -p "$dir/target"
cp reports/evidence/pipeline/250MHz.sdc "$dir/target/clock.sdc"
export G6_SDC="$dir/target/clock.sdc"
script="$PWD/tests/runtime/integrated_sta.tcl"
mkdir -p "$dir/$CHECK_TOP"
cd "$dir/$CHECK_TOP"
ln -sfn ../integrated.v integrated.v
"${OPENSTA_BIN:?}" -no_init -exit -threads 2 "$script" >sta.log 2>&1
