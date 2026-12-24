"""Collect FHD trials at smaller pool depths, in the acceptance CSV format."""
import csv
from pathlib import Path
import sys
from acceptance import FIELDS

writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(FIELDS)
for depth, scenario, frames in [(4,"full",1), (4,"raster",2), (5,"full",1), (5,"raster",2)]:
    lines = (Path(sys.argv[1])/f"pool{depth}"/(scenario+".log")).read_text().splitlines()
    results = [s.split(",")[1:] for s in lines if s.startswith("FRAME,")]
    assert len(results) == frames
    assert [s for s in lines if s.startswith("PASS ")] == [
        f"PASS 1920x1080 samples=6220800 bytes=2073732 cycles={r[2]}" for r in results]
    writer.writerows([[f"{scenario}{depth}", *r] for r in results])
