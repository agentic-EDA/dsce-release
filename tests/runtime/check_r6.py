"""Verify every instantiated byte lane and report allocated row-buffer capacity."""
import argparse
from collections import Counter
import csv
from decimal import Decimal
from pathlib import Path
import re
import sys

from check_banks import row_banks


def bindings(workers, slots, **options):
    cells = {}
    for (owner, name), (depth, width, _, _) in row_banks(workers, slots, **options).items():
        if owner == "runtime":
            instance, group = name.removesuffix(".source") + ".memory", "input"
        else:
            stripe, engine = owner.rsplit(".", 1)
            base = f"{stripe}.engine.dut.{engine}"
            if name == "high_bits":
                cells[f"dsce_line_store$dsce_runtime.{base}/high_memory"] = "history"
                continue
            child = "original_memory" if name == "original_pixels" else name.rsplit(".", 1)[0] + ".memory"
            instance = base + "." + child
            group = "original" if "pixel_frontend" in engine else "history"
        for page in range((depth+255)//256):
            for byte in range((width+7)//8):
                key = f"dsce_row_1rw$dsce_runtime.{instance}/pages[{page}].lanes[{byte}].cell_1rw"
                cells[key] = group
    return cells


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lef", type=Path)
    parser.add_argument("horizontal", type=Path)
    parser.add_argument("parallel", type=Path)
    parser.add_argument("--workers", type=int, choices=(2, 3, 4), default=4)
    parser.add_argument("--slots", type=int, choices=[4, 5], default=5)
    parser.add_argument("--dense", action="store_true")
    parser.add_argument("--packed", action="store_true")
    parser.add_argument("--pool", type=int, choices=range(21), default=0,
                        help="Number of banks per shared stripe in the parallel run")
    args = parser.parse_args()
    macro = args.lef.read_text().split("MACRO dsce_sram_256x8_1rw", 1)[1].split("END dsce_sram_256x8_1rw", 1)[0]
    size = re.search(r"\bSIZE\s+([\d.]+)\s+BY\s+([\d.]+)\s*;", macro)
    width, height = map(Decimal, size.groups())
    out = csv.writer(sys.stdout, lineterminator="\n")
    out.writerow("workers group macros bytes width_um height_um area_um2".split())
    for workers, path in [(1, args.horizontal), (args.workers, args.parallel)]:
        expected = bindings(workers, args.slots, dense=args.dense, packed=args.packed,
                            pool=args.pool if workers > 1 else 0)
        actual = path.read_text().splitlines()
        if len(actual) != len(expected) or set(actual) != expected.keys():
            raise ValueError(f"Unexpected macro hierarchy or count in {path}: {len(actual)} vs {len(expected)}")
        for group, count in sorted(Counter(expected.values()).items()):
            out.writerow([workers, group, count, count*256, width, height, width*height*count])
