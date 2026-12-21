"""Check measured cycle, request and byte counts against runtime geometry."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence/window"
with (root / "engine.csv").open() as f:
    rows = list(csv.DictReader(f))
by_key = {(r["variant"], r["pattern"]):r for r in rows}
assert len(rows) == len(by_key) == 32
centers = [min(316, max(3, x + 1)) for x in range(0,320,3)]
# The first seven taps are read in full. Interior steps use three new taps.
per_line = 7 + sum(0 if b == a else 3 if b == a+3 else 7 for a,b in zip(centers,centers[1:]))
for pattern in ("flat","ramp","checker","edge","repeat","mixed","random","random2"):
    base, ich, flat, both = (by_key[v,pattern] for v in ("base","ich","flat","both"))
    assert int(both["cycles"]) < min(int(ich["cycles"]),int(flat["cycles"]))
    assert max(int(ich["cycles"]),int(flat["cycles"])) < int(base["cycles"])
    for row in (base,ich,flat,both):
        assert int(row["bytes"]) == 132+640*8
        if row["variant"] in ("ich","both"):
            assert int(row["prev_reads"]) == 7*3*per_line
        else:
            assert int(row["prev_reads"]) == 8*(320+len(centers))*3*7
    assert both["flat_reads"] == flat["flat_reads"]
    assert int(flat["flat_reads"]) < int(base["flat_reads"])
print("PASS 4 variants x 8 probes")
