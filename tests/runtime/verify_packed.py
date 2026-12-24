"""Check single-port row allocations, timing scope and bit-exact frame evidence."""
from collections import Counter
import csv
from decimal import Decimal
from pathlib import Path

from check_banks import row_banks
from check_r6 import bindings


def table(file, *columns, version="packed"):
    path = Path(__file__).resolve().parents[2] / "reports/evidence" / version / (file+".csv")
    with path.open() as f:
        rows = list(csv.DictReader(f))
    result = {tuple(r[k] for k in columns): r for r in rows}
    assert len(result) == len(rows) > 0, path
    return result


def verify_transactions():
    variants = ("history", "dense", "packed", "history-open", "packed-open",
                "history-stall", "packed-stall")
    patterns = table("inputs", "pattern", version="group")
    results = {}
    for report, fields, length in [
            ("cadence", ["variant"], 1), ("engine", ["variant", "pattern"], 8),
            ("stages", ["variant", "stage"], 41), ("transactions", ["variant", "channel"], 15)]:
        current = results[report] = table(report, *fields)
        old = table(report, *fields, version="rows")
        assert Counter(k[0] for k in current) == {v: length for v in variants}
        for key, row in current.items():
            if key[0].startswith("history"):
                assert row == old[key]
            if report == "transactions":
                for name in ("count", "sha256"):
                    assert row[name] == old["history", key[1]][name]
            if key[0] == "packed":
                assert dict(row, variant="dense") == current[("dense", *key[1:])]
    for v in variants:
        frames = [results["engine"][v, p] for p, in patterns]
        assert all(int(f["bytes"]) == 5252 and int(f["decisions"]) == 856 for f in frames)
        assert (sum(int(f["result_stalls"]) for f in frames) > 0) == v.endswith("-stall")
        total = sum(int(f["cycles"]) for f in frames)
        assert total == sum(int(results["stages"][v, str(i)]["cycles"]) for i in range(41))
        assert int(results["cadence"][v,]["count"]) == 6784
        print(v, total, results["cadence"][v,]["mean"], "cycles/group")


def verify_memory():
    r6 = table("r6", "workers", "group")
    assert len(r6) == 6
    for n in (1, 4):
        options = dict(dense=True, packed=True, pool=10 if n == 4 else 0)
        banks = table(f"banks{n}", "owner", "bank")
        fields = "depth width reads writes".split()
        actual = {k: tuple(int(r[f]) for f in fields) for k, r in banks.items()}
        assert actual == row_banks(n, **options)
        counts = Counter(bindings(n, 5, **options).values())
        for group, count in counts.items():
            r = r6[str(n), group]
            assert count == int(r["macros"]) and count*256 == int(r["bytes"])
            assert Decimal(r["width_um"])*Decimal(r["height_um"])*count == Decimal(r["area_um2"])
        assert sum(counts.values()) == (141 if n == 1 else 726)
        print(n, "workers", sum(d*w for d, w, _, _ in actual.values())/8192, "KiB",
              sum(counts.values()), "macros")


def verify_physical():
    for report in ("area", "timing", "margin"):
        rows = table(report, "variant", "module")
        assert set(rows) == {("dense", "pixel_frontend"), ("packed", "line_store")}
        for row in rows.values():
            assert report == "timing" or float(row["area_um2"]) > 0
            if report == "margin":
                assert int(row["unconstrained"]) == int(row["electrical_violations"]) == 0
                assert abs(float(row["setup_ns"])-float(row["reserve_ns"])-0.5) < 1e-5
                assert float(row["hold_ns"]) > 0 and float(row["hold_tns_ns"]) == 0
    cells = table("cells", "variant", "module")
    assert len(cells) == 10
    for variant in ("rows", "packed"):
        r6 = table("r6", "workers", "group", version=variant)
        logic, memory = Decimal(), Decimal()
        for module, group in (("adapter", "input"), ("pixel_frontend", "original"),
                              ("line_store", "history")):
            names = [module] if group == "input" else [module+"_0", module+"_1"]
            count = 0
            for name in names:
                row = cells[variant, name]
                copies = int(row["copies"])
                assert copies == (1 if group == "input" else 12)
                assert int(row["blackbox_pairs"]) == (12 if group == "input" else 0)
                assert int(row["cells"]) > 0 and Decimal(row["area_um2"]) > 0
                count += int(row["macros"])*copies
                logic += Decimal(row["area_um2"])*copies
            assert count == int(r6["4", group]["macros"])
            memory += Decimal(r6["4", group]["area_um2"])
        print(variant, "logic", logic, "R6", memory, "subset", (logic+memory)/1_000_000, "mm²")


def verify_runtime():
    warnings = table("warnings", "variant", "workers", "category")
    old = table("warnings", "variant", "workers", "category", version="rows")
    assert len(warnings) == 12
    for n in ("1", "4"):
        for category in ("MULTIDRIVEN", "WIDTHEXPAND", "WIDTHTRUNC"):
            key = "history", n, category
            assert warnings[key] == old[key]
            assert warnings[key]["count"] == warnings["packed", n, category]["count"]
    stress = table("transport", "workers", "pause", "resolution")
    assert len(stress) == 24
    for n in range(1, 5):
        for pause in ("long", "short"):
            for size in ("640x481", "800x600", "1920x1080"):
                r = stress[str(n), pause, size]
                assert r["byte_check"] == "PASS"
                if pause == "long":
                    assert int(r["simultaneous_stalls"]) > 0
    prior = table("parallel", "variant", "resolution", version="rows")
    frames = table("parallel", "variant", "resolution")
    assert set(frames) == {k for k in prior if k[0] != "four_slots"}
    for key, row in frames.items():
        assert row["reference_stream"] == "PASS"
        assert all(row[f] == prior[key][f] for f in ("samples", "bytes"))
        cycles = int(row["cycles"])
        assert 0 <= int(row["overlap"]) < int(row["samples"])//3 <= cycles
        if key == ("four_bands", "1920x1080"):
            assert cycles*60 < 250_000_000
        print(*key, cycles, f"{250e6/cycles:.3f} fps at 250 MHz")


if __name__ == "__main__":
    verify_transactions()
    verify_memory()
    verify_physical()
    verify_runtime()
