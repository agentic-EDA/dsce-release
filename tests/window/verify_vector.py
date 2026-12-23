"""Reconcile group traces, bank dimensions and reference frame results."""
import csv
from pathlib import Path
import sys

repo = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(repo / "tests/runtime"))
from check_banks import expected

evidence = repo / "reports/evidence"


def table(name, *keys, version="vector"):
    with (evidence/version/(name + ".csv")).open() as f:
        rows = list(csv.DictReader(f))
    indexed = {tuple(r[k] for k in keys): r for r in rows}
    assert len(indexed) == len(rows)
    return indexed


banks = table("storage", "owner", "bank")
assert {k: tuple(int(r[f]) for f in ("depth", "width", "reads", "writes"))
        for k, r in banks.items()} == expected
patterns = table("inputs", "pattern", version="group")
reference = table("transactions", "variant", "channel", version="group")
streams = table("transactions", "variant", "channel")
runs = table("engine", "variant", "pattern")
cadence = table("cadence", "variant")
stages = table("stages", "variant", "stage")
assert len(patterns) == 8 and len(runs) == 24 and len(streams) == 33 and len(stages) == 123
for v in ["vector", "vector-open", "vector-stall"]:
    for channel in "ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2".split():
        for key in ["count", "sha256"]:
            assert streams[v, channel][key] == reference["group", channel][key]
    assert int(cadence[v,]["count"]) == 8*8*106
    samples = [runs[v, p] for p, in patterns]
    assert all(int(r["bytes"]) == 5252 and int(r["results"]) == 7680 and
               int(r["decisions"]) == 856 and int(r["gaps"]) == 6824 for r in samples)

    def total(key):
        return sum(int(row[key]) for row in samples)

    elapsed = total("cycles")
    assert elapsed == sum(int(stages[v, str(i)]["cycles"]) for i in range(41))
    assert (total("result_stalls") > 0) == (v == "vector-stall")
    print(v, elapsed, cadence[v,]["mean"], total("gap_cycles") / total("gaps"))

frames = table("runtime", "variant", "resolution")
base = table("runtime", "variant", "resolution", version="group")
assert len(frames) == 6
for variant, name in frames:
    w, h = map(int, name.split("x"))
    r = frames[variant, name]
    assert int(r["samples"]) == 3*w*h and r["reference_stream"] == "PASS"
    assert int(r["bytes"]) == 132 + ((w+319)//320)*320*((h+7)//8)*8
    if variant == "vector8":
        assert int(r["overlap"]) == 0
    else:
        assert 0 < int(r["overlap"]) < w*h
    if variant != "gaps":
        old, cycles = int(base["group", name]["cycles"]), int(r["cycles"])
        assert 0 < cycles < old
        print(variant, name, cycles, f"{1-cycles/old:.2%}", f"{250e6/cycles:.3f} fps at 250 MHz")
for name in ("640x480", "800x600", "1920x1080"):
    assert ("combined", name) in frames
assert all(k in frames for k in [("gaps","640x481"), ("vector8","640x480"), ("rgb24","640x480")])

area = table("area", "variant", "module")
timing = table("timing", "variant", "module")
margin = table("margin", "variant", "module")
blocks = ("pqr", "slice_ctrl", "line_store", "pixel_frontend", "mode_commit")
assert len(area) == len(timing) == len(margin) == 2 * len(blocks)
for v in ("group", "vector"):
    for block in blocks:
        key = v, block
        assert float(area[key]["area_um2"]) > 0 and int(area[key]["cells"]) > 0
        r = margin[key]
        assert int(r["sequential_cells"]) > 0 and float(r["area_um2"]) > 0
        for row in (timing[key], r):
            assert int(row["unconstrained"]) == 0
            assert int(row["electrical_violations"]) >= 0
            for check in ("setup", "hold"):
                assert float(row[f"{check}_tns_ns"]) <= 0
        assert abs(float(r["setup_ns"]) - float(r["reserve_ns"]) - 0.5) < 1e-5
    for label, rows in (("mapped", area), ("repaired", margin)):
        print(v, label, sum(float(rows[v, b]["area_um2"]) for b in blocks), "um^2")
