"""Verify every instantiated byte lane and report allocated row-buffer capacity."""
import argparse
from collections import Counter
import csv
from decimal import Decimal
from pathlib import Path
import re
import sys

from check_banks import row_banks


def bindings(workers, slots):
    cells = {}
    for (owner, name), (depth, width, _, _) in row_banks(workers, slots).items():
        if owner == "runtime":
            path, group = name.removesuffix(".source"), "input"
        else:
            stripe, engine = owner.rsplit(".", 1)
            path = f"{stripe}.engine.dut.{engine}." + name.rsplit(".", 1)[0]
            group = "original" if "pixel_frontend" in engine else "history"
        for page in range((depth+255)//256):
            for byte in range((width+7)//8):
                key = f"dsce_row_1rw$dsce_runtime.{path}.memory/pages[{page}].lanes[{byte}].cell_1rw"
                cells[key] = group
    return cells


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lef", type=Path)
    parser.add_argument("horizontal", type=Path)
    parser.add_argument("parallel", type=Path)
    parser.add_argument("--slots", type=int, choices=[4, 5], default=5)
    args = parser.parse_args()
    macro = args.lef.read_text().split("MACRO dsce_sram_256x8_1rw", 1)[1].split("END dsce_sram_256x8_1rw", 1)[0]
    size = re.search(r"\bSIZE\s+([\d.]+)\s+BY\s+([\d.]+)\s*;", macro)
    width, height = map(Decimal, size.groups())
    out = csv.writer(sys.stdout, lineterminator="\n")
    out.writerow("workers group macros bytes width_um height_um area_um2".split())
    for workers, path in [(1, args.horizontal), (4, args.parallel)]:
        expected = bindings(workers, args.slots)
        actual = path.read_text().splitlines()
        if len(actual) != len(expected) or set(actual) != expected.keys():
            raise ValueError(f"Unexpected macro hierarchy or count in {path}: {len(actual)} vs {len(expected)}")
        for group, count in sorted(Counter(expected.values()).items()):
            out.writerow([workers, group, count, count*256, width, height, width*height*count])
