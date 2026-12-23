"""Reconcile matched streams, controller stages, group cadence and STA margins."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence/group"


def index(name, *keys):
    with (root / (name + ".csv")).open() as f:
        rows = list(csv.DictReader(f))
    result = {tuple(r[k] for k in keys): r for r in rows}
    assert len(result) == len(rows)
    return result


runs = index("engine", "variant", "pattern")
stages = index("stages", "variant", "stage")
cadence = index("cadence", "variant")
traces = index("transactions", "variant", "channel")
inputs = index("inputs", "pattern")
patterns = {p for p, in inputs}
assert len(patterns) == 8 and all(len(bytes.fromhex(r["sha256"])) == 32 for r in inputs.values())
variants = ["capture", "front", "writeback", "ssp", "group"]
variants += [v+"-open" for v in variants] + ["group-stall"]
channels = "ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2".split()
assert len(runs) == 88 and len(stages) == 451 and len(cadence) == 11 and len(traces) == 121
for v in variants:
    elapsed = 0
    for p in patterns:
        ref = "capture-open" if v.endswith("-open") else "capture"
        old, new = runs[ref, p], runs[v, p]
        assert int(new["bytes"]) == 5252 and int(new["results"]) == 7680
        assert int(new["decisions"]) == 856 and int(new["result_stalls"]) == 0
        for field in ("prev_reads", "flat_reads", "gap_cycles", "gaps", "first_latency"):
            assert new[field] == old[field]
        if v in ("group", "group-open"):
            assert int(new["cycles"]) < int(old["cycles"])
        elapsed += int(new["cycles"])
    remaining = elapsed
    for stage in range(41):
        r = stages[v, str(stage)]
        assert 0 <= int(r["waiting"]) <= int(r["cycles"])
        remaining -= int(r["cycles"])
    assert remaining == 0
    row = cadence[v,]
    assert int(row["count"]) == 8*8*106
    assert 0 < float(row["min"]) <= float(row["mean"]) <= float(row["max"])
    for ch in channels:
        a, b = traces["capture", ch], traces[v, ch]
        assert int(a["count"]) > 0 and a["count"] == b["count"]
        assert a["sha256"] == b["sha256"] and len(bytes.fromhex(a["sha256"])) == 32
    print(v, elapsed, row["mean"])

for v in ("capture", "group"):
    raw = index("timing", "variant")[v,]
    repaired = index("margin", "variant")[v,]
    area = index("area", "variant")[v,]
    assert float(repaired["area_um2"]) >= float(area["area_um2"]) > 0
    for r in (raw, repaired):
        assert int(r["unconstrained"]) == 0
        assert min(float(r[k]) for k in ("setup_ns", "hold_ns", "reg2reg_ns")) > 0
        assert float(r["setup_tns_ns"]) == float(r["hold_tns_ns"]) == 0
    assert int(repaired["electrical_violations"]) == 0
    assert abs(float(repaired["setup_ns"]) - float(repaired["reserve_ns"]) - 0.5) < 1e-5
    if v == "group":
        assert float(repaired["reserve_ns"]) > 0 and float(repaired["reserve_tns_ns"]) == 0

assert (int(index("margin", "variant")[("group",)]["sequential_cells"]) -
        int(index("margin", "variant")[("capture",)]["sequential_cells"])) == 3*32 + 5

frames = index("runtime", "variant", "resolution")
assert len(frames) == 6
for name, size in (("640x480", 307332), ("800x600", 576132), ("1920x1080", 2073732)):
    w, h = map(int, name.split("x"))
    old, new = frames["capture", name], frames["group", name]
    for row in (old, new):
        assert row["reference_stream"] == "PASS"
        assert int(row["samples"]) == w*h*3 and int(row["bytes"]) == size
    a, b = int(old["cycles"]), int(new["cycles"])
    assert 0 < b < a
    print(name, a, b, f"{1-b/a:.2%}", f"{250e6/b:.3f} fps at 250 MHz")
