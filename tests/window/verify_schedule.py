"""Cross-check the controller profile against measured cycles and the prior run."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence"

def read(name):
    with (root / name).open() as file:
        return list(csv.DictReader(file))

def index(rows, field):
    result = {(r["variant"], r[field]): r for r in rows}
    assert len(result) == len(rows)
    return result

base = {r["pattern"]: r for r in read("window/engine.csv") if r["variant"] == "both"}
runs = index(read("schedule/engine.csv"), "pattern")
stages = index(read("schedule/stages.csv"), "stage")
variants = ("both", "grouped", "overlap", "schedule", "taps", "grouped_taps",
            "overlap_taps", "fast", "both-open", "fast-open")
assert len(base) == 8 and len(runs) == 80 and len(stages) == 410
for variant in variants:
    elapsed = 0
    for pattern, old in base.items():
        assert old == runs["both", pattern]
        row = runs[variant, pattern]
        assert int(row["bytes"]) == 5252
        elapsed += int(row["cycles"])
        if variant in ("fast", "fast-open"):
            ref = "both-open" if variant.endswith("-open") else "both"
            assert int(row["cycles"]) < int(runs[ref, pattern]["cycles"])
    remaining = elapsed
    for phase in range(41):
        stage = stages[variant, str(phase)]
        assert 0 <= int(stage["waiting"]) <= int(stage["cycles"])
        remaining -= int(stage["cycles"])
    assert remaining == 0
for phase in (3, 5, 7, 8, 9):
    assert int(stages["fast", str(phase)]["cycles"]) == 0
print("PASS 80 complete streams and 410 controller stage totals")
