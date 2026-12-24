#!/usr/bin/env bash
# Map one complete pair from the three-worker RTL with actual R6 interfaces.
set -euo pipefail
out=$(realpath -m "${1:?output directory}")
mkdir -p "$out"
lib=$(python3 tests/runtime/nangate.py)
export DSCE_RUNTIME_WORKERS=3 DSCE_POOL_SLOTS=6
cat >"$out/pair.ys" <<END
blackbox dsce_sram_256x8_1rw*
hierarchy -top dsce_frame_synth_top\$dsce_runtime.workers[0].stripes[0].engine
rename -top pair_top
proc
opt -full
wreduce
alumacc
peepopt
opt -full
memory
opt -full
techmap
opt -fast
read_liberty -lib $lib
dfflibmap -liberty $lib
write_rtlil $out/preabc.il
abc -liberty $lib -constr synth/memlib/abc_nangate.constr -D 4000
write_rtlil $out/postabc.il
opt_clean
delete t:\$scopeinfo
check -assert -mapped -nolatches
tee -o $out/stat.json stat -json -liberty $lib -top pair_top
write_verilog -noattr -noexpr $out/pair.v
END
bash tests/runtime/run.sh "$out" --r6 "$out/pair.ys"
