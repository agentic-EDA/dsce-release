"""Compare control and mux cells with SRAM and frame engines retained as black boxes."""
from decimal import Decimal
from pathlib import Path
from nangate import liberty
import argparse
import csv
import json
import os
import re
import subprocess


def module_top(name):
    if name == "adapter":
        return "dsce_runtime"
    block, i = name.rsplit("_", 1)
    return f"dsce_{block}$dsce_runtime.workers[0].stripes[0].engine.dut.{block}_c{i}_i0"


def script_for(name, output, lib):
    top = module_top(name)
    # Keep the engine hierarchy for the adapter, including its complete
    # handshake interface. Map both core indices separately for the leaves.
    frame = "blackbox dsce_frame_synth_top*" if name == "adapter" else ""
    abc = f"abc -liberty {lib} -constr synth/memlib/abc_nangate.constr -D 4000"
    return f"""
design -load raw
{frame}
hierarchy -top {top}
proc
flatten
opt -full
wreduce
alumacc
peepopt
opt -full
memory
opt -full
read_liberty -lib {lib}
techmap
opt -full
check -assert
dfflibmap -liberty {lib}
{abc}
simplemap t:$mux
{abc}
opt -fast
clean
delete t:$scopeinfo
select -assert-none t:$*
check -assert -mapped -nolatches
tee -o {output} stat -json -top {top}
"""


def summarize(module, hist, variant, areas, pool):
    macros = frames = cells = 0
    area = Decimal(0)
    for name, n in hist.items():
        name = name.lstrip(chr(92))
        if name.startswith("dsce_sram_256x8_1rw"):
            macros += n
        elif name.startswith("dsce_frame_synth_top"):
            frames += n
        else:
            cells += n
            area += n*areas[name]
    pairs = 9 if variant == "lead" else 12
    assert frames == (pairs if module == "adapter" else 0)
    if module == "adapter":
        assert macros == {"rows": 540, "packed": 270, "lead": 27*pool}[variant]
    elif module.startswith("pixel_frontend"):
        assert macros == (12 if variant == "rows" else 9)
    else:
        assert macros == (15 if variant == "rows" else 10)
    assert cells > 0
    return [variant, module, 1 if frames else pairs, frames, macros, cells, area]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--collect-only", action="store_true")
    parser.add_argument("--tri", type=int, choices=range(1, 21), metavar="SLOTS",
                        help="map the faster three-worker profile with SLOTS per stripe")
    args = parser.parse_args()
    root = args.output.resolve()
    lib = liberty()
    areas = {}
    for block in re.split(r"(?m)^\s*cell\s*\(", Path(lib).read_text())[1:]:
        name = block.split(")", 1)[0].strip(' "')
        match = re.search(r"\barea\s*:\s*([0-9.eE+-]+)\s*;", block)
        if match:
            areas[name] = Decimal(match[1])
    modules = ["adapter", "pixel_frontend_0", "pixel_frontend_1", "line_store_0", "line_store_1"]
    rows = []
    for variant in (("lead",) if args.tri else ("rows", "packed")):
        d = root / variant
        d.mkdir(exist_ok=True, parents=True)
        if not args.collect_only:
            commands = "blackbox dsce_sram_256x8_1rw*\ndesign -save raw\n"
            commands += "".join(script_for(m, d/(m+".json"), lib) for m in modules)
            script = d/"cells.ys"
            script.write_text(commands)
            active = variant != "rows"
            env = dict(os.environ, DSCE_RUNTIME_WORKERS="3" if args.tri else "4",
                       DSCE_RUNTIME_FAST="1" if args.tri else "0", DSCE_ICH_PREFETCH="1",
                       DSCE_DENSE_ORIG=str(int(active)),
                       DSCE_PACK_CHROMA=str(int(active)), DSCE_POOL_SLOTS=str(args.tri or 10) if active else "0",
                       DSCE_ROW_PREFETCH="1")
            with (d/"mapping.log").open("w") as log:
                subprocess.run(["bash", "tests/runtime/run.sh", d, "--r6", script], env=env,
                               stdout=log, stderr=subprocess.STDOUT, check=True)
        for module in modules:
            stats = json.loads((d/(module+".json")).read_text())["modules"]
            top = stats[chr(92)+module_top(module)]
            rows.append(summarize(module, top["num_cells_by_type"], variant, areas, args.tri or 0))
    with (root/"cells.csv").open("w") as f:
        out = csv.writer(f, lineterminator="\n")
        out.writerow("variant module copies blackbox_pairs macros cells area_um2".split())
        out.writerows(rows)


if __name__ == "__main__":
    main()
