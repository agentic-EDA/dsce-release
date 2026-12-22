"""Validate paired measurements and the first slice controller's stage totals."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence"


def read(name, series="response-pipe"):
    with (root / series / (name + ".csv")).open() as f:
        return list(csv.DictReader(f))


def index(name, key):
    rows = read(name)
    result = {(r["variant"], r[key]): r for r in rows}
    assert len(result) == len(rows)
    return result


runs = index("engine", "pattern")
stages = index("stages", "stage")
traces = index("transactions", "channel")
variants = ("fast", "burst", "bp", "stream", "fast-open", "stream-open")
baseline = [r for r in read("engine", "schedule") if r["variant"] == "fast"]
assert len(baseline) == 8 and len(runs) == 48 and len(stages) == 246
for variant in variants:
    elapsed = 0
    for old in baseline:
        pattern = old["pattern"]
        assert runs["fast", pattern] == old
        row = runs[variant, pattern]
        for field in ("bytes", "prev_reads", "flat_reads"):
            assert row[field] == old[field]
        elapsed += int(row["cycles"])
        if variant == "stream-open":
            assert int(row["cycles"]) < int(runs["fast-open", pattern]["cycles"])
        if variant in ("burst", "bp"):
            assert int(runs["stream", pattern]["cycles"]) < int(row["cycles"]) < int(old["cycles"])
    for stage in range(41):
        r = stages[variant, str(stage)]
        assert 0 <= int(r["waiting"]) <= int(r["cycles"])
        elapsed -= int(r["cycles"])
    assert elapsed == 0

joins = index("join", "pattern")
assert len(joins) == 16 and len(traces) == 8
for v in ("fast", "stream"):
    rows = [joins[v, r["pattern"]] for r in baseline]
    stage = stages[v, "10"]
    assert sum(int(r["flat_wait"]) for r in rows) == int(stage["waiting"])
    assert sum(int(r[k]) for r in rows for k in ("flat_wait", "flat_issue", "pqr_tail")) == int(stage["cycles"])
for channel, count in (("ich", 27336), ("bp", 8*7*106)):
    for v in ("fast", "stream", "fast-open", "stream-open"):
        row = traces[v, channel]
        assert int(row["count"]) == count
        assert row["sha256"] == traces["fast", channel]["sha256"]
        assert len(bytes.fromhex(row["sha256"])) == 32

area = index("area", "module")
assert len(area) == 10
for variant in ("fast", "stream"):
    for module in ("slice_ctrl", "ich", "pixel_frontend", "line_store", "block_prediction"):
        row = area[variant, module]
        assert int(row["cells"]) > 0 and float(row["area_um2"]) > 0

frames = read("runtime")
previous = read("runtime", "schedule")
assert len(frames) == len(previous) == 3
for row, old in zip(frames, previous):
    for field in ("width", "height", "samples", "bytes"):
        assert row[field] == old[field]
    assert row["reference_stream"] == "PASS" and row["sequence"] == "switch"
    assert 0 < int(row["cycles"]) < int(old["cycles"])
print("PASS 48 short frames, 246 stage totals, two transaction streams, ten mappings and three runtime frames")
