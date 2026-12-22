"""Check mode decision counts, retry accounting and complete matched workloads."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence"


def rows(name):
    with (root / name).open() as f:
        return list(csv.DictReader(f))


def index(name, key):
    data = rows(name)
    indexed = {(r["variant"], r[key]): r for r in data}
    assert len(indexed) == len(data)
    return indexed


base = index("early-flat/engine.csv", "pattern")
runs = index("mode/engine.csv", "pattern")
stages = index("mode/stages.csv", "stage")
traces = rows("mode/transactions.csv")
assert len(runs) == 64 and len(stages) == 164 and len(traces) == 8
assert {r["variant"] for r in traces} == {v for v, p in runs}
assert len({bytes.fromhex(r["sha256"]) for r in traces}) == 1
assert all(len(r["sha256"]) == 64 for r in traces)
for v in ("early", "wait_mode", "pack_mode", "mode"):
    for suffix in ("", "-open"):
        total = retries = held = 0
        for (ref, p), old in base.items():
            if ref != "early"+suffix:
                continue
            r = runs[v+suffix, p]
            assert int(r["decisions"]) == 8*107
            assert r["bytes"] == old["bytes"] == "5252"
            for k in ("prev_reads", "flat_reads", "ich_busy", "flat_busy"):
                assert r[k] == old[k]
            if v == "early":
                assert r["cycles"] == old["cycles"]
            if v == "mode":
                assert int(r["cycles"]) < int(old["cycles"])
            total += int(r["cycles"])
            retries += int(r["retries"])
            held += int(r["held"])
        if v in ("mode", "wait_mode"):
            assert retries == 0
        else:
            assert held == 0
        if not suffix:
            assert total == sum(int(stages[v, str(i)]["cycles"]) for i in range(41))
            assert int(stages[v, "18"]["cycles"]) == 4*8*8*107 + 3*retries + held
            if v in ("pack_mode", "mode"):
                assert all(int(stages[v, i]["cycles"]) == 0 for i in ("16", "17"))
        print(v+suffix, total, retries, held)

frames = rows("mode/runtime.csv")
assert {r["variant"] for r in frames} == {"early", "mode", "pack_mode"} and len(frames) == 3
for r in frames:
    assert r["resolution"] == "640x480" and r["reference_stream"] == "PASS"
    assert int(r["samples"]) == 640*480*3 and int(r["bytes"]) == 307332
    assert int(r["cycles"]) > 0
areas = index("mode/area.csv", "module")
timing = index("mode/timing.csv", "module")
assert len(areas) == len(timing) == 6
for r in frames:
    for module in ("slice_ctrl", "mode_commit"):
        key = r["variant"], module
        assert float(areas[key]["area_um2"]) > 0
        assert int(timing[key]["unconstrained"]) == 0
