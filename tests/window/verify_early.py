"""Compare flatness issue policies with and without output backpressure."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence"


def read(name):
    with (root / name).open() as f:
        rows = list(csv.DictReader(f))
    result = {(r["variant"], r["pattern"]): r for r in rows}
    assert len(rows) == len(result)
    return result


base = read("response-pipe/engine.csv")
join = read("response-pipe/join.csv")
runs = read("early-flat/engine.csv")
patterns = [p for v, p in join if v == "stream"]
assert len(patterns) == 8 and len(runs) == 16
for suffix in ("", "-open"):
    before = after = tail = 0
    for pattern in patterns:
        old = base["stream"+suffix, pattern]
        new = runs["early"+suffix, pattern]
        for field in ("prev_reads", "flat_reads", "ich_busy", "flat_busy", "bytes"):
            assert old[field] == new[field]
        for field in ("flat_issue", "flat_wait"):
            assert join["stream", pattern][field] == new[field]
        assert int(new["cycles"]) < int(old["cycles"])
        before += int(old["cycles"])
        after += int(new["cycles"])
        tail += int(new["pqr_tail"])
    print("early"+suffix, before, after, f"{1-after/before:.2%}", tail)

with (root / "early-flat/stages.csv").open() as f:
    stages = list(csv.DictReader(f))
assert [int(r["stage"]) for r in stages] == list(range(41))
assert sum(int(r["cycles"]) for r in stages) == sum(
    int(runs["early", p]["cycles"]) for p in patterns)
assert int(stages[10]["cycles"]) == sum(
    int(runs["early", p][field]) for p in patterns for field in ("flat_issue", "flat_wait"))
