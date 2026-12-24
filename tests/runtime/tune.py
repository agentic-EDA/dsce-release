"""Select high-load and slow gates on near-critical register paths."""
import csv
from pathlib import Path
import re
import sys

base = Path(sys.argv[1])
plan = dict(csv.reader((base/"drives.csv").open()))
for line in (base/"pair_top/critical.rpt").read_text().splitlines():
    r = line.split()
    if len(r) != 8 or not r[0].isdigit() or not r[6].startswith("dut/"):
        continue
    key = r[6].rsplit("/", 1)[0]
    if key in plan or not re.search(r"/_\d+_$", key):
        continue
    cap, slew, delay = map(float, r[1:4])
    kind = r[-1].strip("()").split("_X")[0]
    if kind == "OAI33" and delay > .054:
        plan[key] = "split"
    elif kind == "BUF" and cap > 6:
        plan[key] = "BUF_X4" if cap > 14 else "BUF_X2"
    elif kind not in ("DFF","OAI33","BUF") and cap >= 4 and slew > .024:
        plan[key] = kind + "_X2"
with (base/"next.csv").open("w") as f:
    csv.writer(f, lineterminator="\n").writerows(sorted(plan.items()))
