"""Audit the mapped hierarchy and charge each R6 instance only once."""
import argparse
from collections import defaultdict
import csv
from decimal import Decimal
import json
from pathlib import Path
from nangate import liberty
import re
import sys

from area_r6 import summarize

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("lef", type=Path)
    args = parser.parse_args()
    root = args.directory
    lib = liberty()
    areas = {}
    for block in re.split(r"(?m)^\s*cell\s*\(", Path(lib).read_text())[1:]:
        name = block.split(")", 1)[0].strip(' "')
        match = re.search(r"\barea\s*:\s*([0-9.eE+-]+)\s*;", block)
        if match:
            areas[name] = Decimal(match[1])
    macro = args.lef.read_text().split("MACRO dsce_sram_256x8_1rw", 1)[1].split("END dsce_sram_256x8_1rw", 1)[0]
    width, height = map(Decimal, re.search(r"\bSIZE\s+([\d.]+)\s+BY\s+([\d.]+)\s*;", macro).groups())
    adapter = json.loads((root/"adapter.json").read_text())["modules"]["\\dsce_runtime"]["num_cells_by_type"]
    _, _, _, pairs, am, ac, aa = summarize("adapter", adapter, "lead", areas, 6)
    design = json.loads((root/"stat.json").read_text())
    modules = {k.lstrip("\\"): v for k, v in design["modules"].items()}

    blocks = defaultdict(lambda: [0, 0, Decimal(), 0])

    def count(name, group="wrapper", copies=1):
        cells, macros, area = 0, 0, Decimal()
        for kind, n in modules[name]["num_cells_by_type"].items():
            k = kind.lstrip("\\")
            if k.startswith("dsce_sram_256x8_1rw"):
                macros += n
                blocks[group][3] += copies*n
            elif k in areas:
                cells += n
                area += areas[k]*n
                blocks[group][0] += copies*n
                blocks[group][1] += copies*n*int("DFF" in k)
                blocks[group][2] += copies*n*areas[k]
            else:
                subgroup = group
                if name.startswith("dsce_dsce_frame$"):
                    subgroup = k.split("$")[0].removeprefix("dsce_")
                    if "__fanout_" in subgroup:
                        subgroup = "fanout"
                child_cells, child_macros, child_area = count(k, subgroup, copies*n)
                cells += n*child_cells
                macros += n*child_macros
                area += n*child_area
        return cells, macros, area

    pc, pm, pa = count("pair_top")
    assert (pairs, am, pm, am+pairs*pm) == (9, 162, 38, 504)
    assert sum(b[0] for b in blocks.values()) == pc
    assert sum(b[2] for b in blocks.values()) == pa
    assert sum(b[3] for b in blocks.values()) == pm
    with (root/"blocks.csv").open("w") as f:
        detail = csv.writer(f, lineterminator="\n")
        detail.writerow(["pair_block", "cells", "dff", "logic_um2", "macros"])
        for key in sorted(blocks, key=lambda k: -blocks[k][2]):
            detail.writerow([key, *blocks[key]])
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow("scope copies cells_per_copy logic_um2_per_copy macros_per_copy macro_um2_per_copy total_um2".split())
    for name, copies, cells, logic, macros in [
            ("adapter", 1, ac, aa, am), ("pair", pairs, pc, pa, pm),
            ("runtime", 1, ac+pairs*pc, aa+pairs*pa, am+pairs*pm)]:
        footprint = macros*width*height
        writer.writerow([name, copies, cells, logic, macros, footprint, (logic+footprint)*copies])


if __name__ == "__main__":
    main()
