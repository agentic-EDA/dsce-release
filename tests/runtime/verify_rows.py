"""Cross-check row storage, R6 allocation, module measurements and C Model runs."""
from collections import Counter
import csv
from decimal import Decimal
from pathlib import Path

from check_banks import row_banks
from check_r6 import bindings


def table(file, *columns, version="rows"):
    path = Path(__file__).resolve().parents[2] / "reports/evidence" / version / (file+".csv")
    with path.open() as src:
        rows = list(csv.DictReader(src))
    by_key = {tuple(row[k] for k in columns): row for row in rows}
    assert rows and len(by_key) == len(rows), file
    return by_key


patterns = table("inputs", "pattern", version="group")
variants = ["feedback", "local_recon", "flat_burst", "shared_orig", "compact",
            "history", "feedback-open", "history-open", "feedback-stall", "history-stall"]
results = {}
for report, fields, length in [
        ("cadence", ["variant"], 1), ("engine", ["variant", "pattern"], 8),
        ("stages", ["variant", "stage"], 41), ("transactions", ["variant", "channel"], 15)]:
    current = results[report] = table(report, *fields)
    old = table(report, *fields, version="feedback")
    assert len(current) == length*len(variants)
    for v in variants:
        assert sum(k[0] == v for k in current) == length
    for key, row in current.items():
        assert key[0] in variants
        if key[0].startswith("feedback"):
            assert row == old[key]
        if report == "transactions":
            for name in ("count", "sha256"):
                assert row[name] == old["feedback", key[1]][name]
for v in variants:
    frames = [results["engine"][v, p] for p, in patterns]
    for f in frames:
        assert int(f["bytes"]) == 5252 and int(f["decisions"]) == 856
        assert int(f["results"]) == 7680 and int(f["gaps"]) == 6824
    assert (sum(int(f["result_stalls"]) for f in frames) > 0) == v.endswith("-stall")
    total = sum(int(f["cycles"]) for f in frames)
    assert total == sum(int(results["stages"][v, str(i)]["cycles"]) for i in range(41))
    assert int(results["cadence"][v,]["count"]) == 6784
    print(v, total, results["cadence"][v,]["mean"], "cycles/group")

warnings = table("warnings", "variant", "workers", "category")
old = table("warnings", "variant", "workers", "category", version="feedback")
assert len(warnings) == 12
macros = table("r6", "workers", "group")
assert len(macros) == 6
for n in (1, 4):
    for category in ("MULTIDRIVEN", "WIDTHEXPAND", "WIDTHTRUNC"):
        key = "feedback", str(n), category
        assert warnings[key] == old[key]
        assert warnings[key]["count"] == warnings["history", str(n), category]["count"]
    banks = table(f"banks{n}", "owner", "bank")
    fields = ("depth", "width", "reads", "writes")
    logical = {k: tuple(int(row[f]) for f in fields) for k, row in banks.items()}
    assert logical == row_banks(n)
    counts = Counter(bindings(n, 5).values())
    for group, count in counts.items():
        r = macros[str(n), group]
        assert count == int(r["macros"]) and count*256 == int(r["bytes"])
        assert Decimal(r["width_um"])*Decimal(r["height_um"])*count == Decimal(r["area_um2"])
    print(n, "workers", sum(d*w for d, w, _, _ in logical.values())/8192, "KiB", sum(counts.values()), "macros")

for report in ("area", "timing", "margin"):
    rows = table(report, "variant", "module")
    assert len(rows) == 8
    old = table(report, "variant", "module", version="vector")
    assert rows["vector", "line_store"] == old["vector", "line_store"]
    for module in ("flatness", "mode_commit", "pixel_frontend", "line_store"):
        for version in (("vector", "history") if module == "line_store" else ("feedback", "compact")):
            row = rows[version, module]
            if report != "timing":
                assert float(row["area_um2"]) > 0
            if report == "margin":
                assert int(row["unconstrained"]) == int(row["electrical_violations"]) == 0
                assert abs(float(row["setup_ns"])-float(row["reserve_ns"])-0.5) < 1e-5
                assert float(row["hold_ns"]) > 0 and float(row["hold_tns_ns"]) == 0

stress = table("transport", "workers", "pause", "resolution")
assert len(stress) == 24
for n in range(1, 5):
    for pause in ("long", "short"):
        for size in ("640x481", "800x600", "1920x1080"):
            r = stress[str(n), pause, size]
            assert r["byte_check"] == "PASS"
            if pause == "long":
                assert int(r["simultaneous_stalls"]) > 0

prior = table("parallel", "variant", "resolution", version="feedback")
frames = table("parallel", "variant", "resolution")
assert set(frames) == set(prior) | {("four_slots", "1920x1080"), ("four_slots", "640x481")}
for (variant, resolution), row in frames.items():
    baseline = prior["four_bands" if variant == "four_slots" else variant, resolution]
    for field in ("samples", "bytes", "reference_stream"):
        assert row[field] == baseline[field]
    assert row["reference_stream"] == "PASS"
    cycles = int(row["cycles"])
    assert 0 <= int(row["overlap"]) < int(row["samples"])//3 <= cycles
    if resolution == "1920x1080":
        assert int(row["overlap"]) > 0
        if variant == "four_bands":
            assert cycles*60 < 250_000_000 < int(frames["four_slots", resolution]["cycles"])*60
        if variant != "four_slots":
            assert cycles < int(baseline["cycles"])
    print(variant, resolution, cycles, f"{250e6/cycles:.3f} fps at 250 MHz")
