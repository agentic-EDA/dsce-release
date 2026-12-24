"""Compare complete Verilator warning headers, allowing source line shifts."""
import argparse
from collections import Counter
import csv
from pathlib import Path
import re
import sys


def warnings(path):
    rows = Counter(re.sub(r":\d+:\d+:", ":", line) for line in path.read_text().splitlines()
                   if line.startswith("%Warning-"))
    if not rows:
        raise ValueError(f"No Verilator warnings found in {path}")
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("old", type=Path, help="directory with baseline horizontal.log and four_bands.log")
    parser.add_argument("new", type=Path, help="directory with new logs under the same names")
    parser.add_argument("--packed", action="store_true", help="compare row buffers with the packed profile")
    parser.add_argument("--tri", action="store_true", help="compare the horizontal and three-worker builds")
    args = parser.parse_args()
    variants = ("history", "packed") if args.packed else ("feedback", "history")
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["variant", "workers", "category", "count"])
    runs = [(1, "horizontal.log", "horizontal.log"), (4, "four_bands.log", "four_bands.log")]
    if args.tri:
        runs = [(1, "horizontal.log", "swift_horizontal.log"), (3, "packed_3x10.log", "lead_3x6.log")]
    for n, old, new in runs:
        if args.tri:
            variants = ("packed", new.split("_")[0])
        baseline_dir = args.new if args.tri and n == 3 else args.old
        baseline = warnings(baseline_dir/old)
        current = warnings(args.new/new)
        if baseline != current:
            raise ValueError(f"Added {current-baseline}, removed {baseline-current}")
        for name, rows in zip(variants, (baseline, current), strict=True):
            kinds = Counter(line.split(":", 1)[0][9:] for line in rows.elements())
            for category, count in sorted(kinds.items()):
                writer.writerow([name, n, category, count])
