"""Cross-check the paired scheduler trials and runtime C Model measurements."""
import csv
from pathlib import Path
from re import fullmatch
import sys

repo = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(repo / "tests/runtime"))
from check_banks import striped_banks

evidence = repo / "reports/evidence"


def table(file, *columns, version="feedback"):
    with (evidence / version / (file + ".csv")).open() as f:
        rows = list(csv.DictReader(f))
    index = {tuple(r[k] for k in columns): r for r in rows}
    assert len(rows) == len(index), file
    return index


patterns = table("inputs", "pattern", version="group")
prior = table("engine", "variant", "pattern", version="vector")
prior_streams = table("transactions", "variant", "channel", version="vector")
runs = table("engine", "variant", "pattern")
cadence = table("cadence", "variant")
stages = table("stages", "variant", "stage")
streams = table("transactions", "variant", "channel")
variants = ["vector", "lookup", "commit", "credit", "feedback",
            "vector-open", "feedback-open", "vector-stall", "feedback-stall"]
channels = ("ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2 "
            "ich_req rate_rsp mode_setup commit_rsp").split()
assert len(patterns) == 8 and len(runs) == len(variants)*8
assert len(cadence) == len(variants) and len(stages) == len(variants)*41
assert len(streams) == len(variants)*len(channels)
for channel in channels:
    baseline = streams["vector", channel]
    assert fullmatch(r"[a-f0-9]{64}", baseline["sha256"])
    assert int(baseline["count"]) > 0
    if ("vector", channel) in prior_streams:
        assert baseline == prior_streams["vector", channel]
    for key in ("count", "sha256"):
        assert all(streams[v, channel][key] == baseline[key] for v in variants)
for name, count in {"mode": 6848, "ich_req": 27336, "ich": 27336,
                    "commit_rsp": 2*6848, "pqr": 61440, "left": 3*6848}.items():
    assert int(streams["vector", name]["count"]) == count
assert streams["vector", "rate"]["count"] == streams["vector", "rate_rsp"]["count"]

for v in variants:
    samples = [runs[v, p] for p, in patterns]
    for r in samples:
        p = r["pattern"]
        if v in ("vector", "vector-open"):
            assert r == prior[v, p]
        assert int(r["bytes"]) == 5252 and int(r["results"]) == 7680
        assert int(r["decisions"]) == 856 and int(r["gaps"]) == 6824
        if not v.startswith("vector"):
            baseline = "vector" + v.removeprefix("feedback") if v.startswith("feedback") else "vector"
            assert int(r["cycles"]) < int(runs[baseline, p]["cycles"])
    assert int(cadence[v,]["count"]) == 8*8*106
    elapsed = sum(int(r["cycles"]) for r in samples)
    assert elapsed == sum(int(stages[v, str(i)]["cycles"]) for i in range(41))
    assert (sum(int(r["result_stalls"]) for r in samples) > 0) == v.endswith("-stall")
    if v == "lookup" or v.startswith("feedback"):
        assert all(int(stages[v, str(i)]["cycles"]) == 0 for i in (4, 6))
    print(v, elapsed, cadence[v,]["mean"], "cycles/group")

warnings = table("warnings", "variant", "workers", "category")
assert len(warnings) == 12
for n in (1, 4):
    for category in ("WIDTHEXPAND", "WIDTHTRUNC", "MULTIDRIVEN"):
        assert (warnings["feedback", str(n), category]["count"] ==
                warnings["vector", str(n), category]["count"])
    rows = table(f"banks{n}", "owner", "bank")
    assert rows == table(f"banks{n}", "owner", "bank", version="vector")
    fields = ("depth", "width", "reads", "writes")
    assert {k: tuple(int(row[f]) for f in fields) for k, row in rows.items()} == striped_banks(n)
for report in ("area", "timing", "margin"):
    rows = table(report, "variant", "module")
    key = "vector", "slice_ctrl"
    assert len(rows) == 2 and rows[key] == table(report, "variant", "module", version="vector")[key]
    row = rows["feedback", "slice_ctrl"]
    if report == "area":
        assert int(row["cells"]) > 0 and float(row["area_um2"]) > 0
    if report == "margin":
        assert int(row["unconstrained"]) == int(row["electrical_violations"]) == 0
        assert abs(float(row["setup_ns"]) - float(row["reserve_ns"]) - 0.5) < 1e-5
        for check in ("hold", "setup", "reserve"):
            assert float(row[check+"_ns"]) > 0 and float(row[check+"_tns_ns"]) == 0

prior_frames = table("parallel", "variant", "resolution", version="vector")
frames = table("parallel", "variant", "resolution")
assert set(frames) == set(prior_frames)
for key, row in frames.items():
    old = prior_frames[key]
    assert row["reference_stream"] == "PASS"
    for field in ("bytes", "samples", "reference_stream"):
        assert row[field] == old[field]
    cycles = int(row["cycles"])
    assert 0 < int(row["overlap"]) < int(row["samples"])//3 <= cycles < int(old["cycles"])
    print(*key, cycles, f"{1-cycles/int(old['cycles']):.2%}", f"{250e6/cycles:.3f} fps at 250 MHz")

repeat = table("repeat", "frame")
assert set(repeat) == {("1",), ("2",)}
reference = frames["four_bands", "1920x1080"]
for row in repeat.values():
    for k in ("resolution", "samples", "bytes", "cycles", "overlap", "reference_stream"):
        assert row[k] == reference[k]
