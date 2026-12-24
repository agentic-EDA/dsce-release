"""Audit slice throughput, frame fidelity, SRAM bindings and scoped area estimates."""
from collections import Counter
from decimal import Decimal
from functools import partial

from check_banks import row_banks
from check_r6 import bindings
from verify_packed import table

tri = partial(table, version="tri")
POOL = 6


def verify_short():
    variants = "packed tuple bp_tuple parallel flow launch baseflow swift lead packed-open lead-open packed-stall lead-stall".split()
    patterns = table("inputs", "pattern", version="group")
    results = {}
    for name, fields, length in [
            ("cadence", ["variant"], 1), ("engine", ["variant", "pattern"], 8),
            ("stages", ["variant", "stage"], 41), ("transactions", ["variant", "channel"], 15)]:
        old = table(name, *fields)
        rows = results[name] = tri(name, *fields)
        assert Counter(k[0] for k in rows) == {v: length for v in variants}
        for key, row in rows.items():
            if key[0].startswith("packed"):
                assert row == old[key]
            if name == "transactions":
                assert int(row["count"]) > 0
                assert dict(row, variant="packed") == old["packed", key[1]]
    totals = {}
    for v in variants:
        frames = [results["engine"][v, p] for p, in patterns]
        for f in frames:
            assert int(f["bytes"]) == 5252 and int(f["decisions"]) == 856
            assert int(f["results"]) == 7680
            assert int(f["prev_reads"]) == (6846 if v.startswith("packed") or v == "bp_tuple" else 2282)
        assert (sum(int(f["result_stalls"]) for f in frames) > 0) == v.endswith("-stall")
        total = totals[v] = sum(int(f["cycles"]) for f in frames)
        assert total == sum(int(results["stages"][v, str(i)]["cycles"]) for i in range(41))
        cadence = results["cadence"][v,]
        assert int(cadence["count"]) == 6784
        print(v, total, cadence["mean"], "cycles/group")
    for suffix in ("", "-open", "-stall"):
        assert totals["lead"+suffix] < totals["packed"+suffix]
    assert totals["lead"] < totals["swift"] < totals["launch"] < totals["flow"] < totals["parallel"]


def verify_runtime():
    runs = tri("parallel", "variant", "resolution")
    base = table("parallel", "variant", "resolution")
    expected = {"swift_horizontal": 4, "packed_3x10": 2, "swift_3x6": 2, "swift_3x8": 2,
                "swift_2x6": 2, "lead_2x6": 2, "lead_3x6": 4}
    assert Counter(v for v, _ in runs) == expected
    for (v, size), row in runs.items():
        reference = base["horizontal", size]
        assert row["reference_stream"] == "PASS"
        assert all(row[k] == reference[k] for k in ("samples", "bytes"))
        cycles = int(row["cycles"])
        assert 0 <= int(row["overlap"]) < int(row["samples"])//3 <= cycles
        print(v, size, cycles, f"{250e6/cycles:.3f} fps at 250 MHz")
    for v in expected:
        assert (v, "640x481") in runs
        c = int(runs[v, "1920x1080"]["cycles"])
        if v in ("packed_3x10", "lead_2x6"):
            assert c*60 > 250_000_000
        if v == "lead_3x6":
            assert c*60 <= 250_000_000
    stress = tri("transport", "workers", "pause", "resolution")
    assert stress.keys() == table("transport", "workers", "pause", "resolution").keys()
    assert len(stress) == 24 and all(r["byte_check"] == "PASS" for r in stress.values())
    warnings = tri("warnings", "variant", "workers", "category")
    assert len(warnings) == 12
    for worker, variant in [("1", "swift"), ("3", "lead")]:
        for category, count in [("MULTIDRIVEN", 3), ("WIDTHEXPAND", 33), ("WIDTHTRUNC", 45)]:
            for v in ("packed", variant):
                assert int(warnings[v, worker, category]["count"]) == count


def verify_area():
    options = dict(dense=True, packed=True, pool=POOL)
    fields = "depth width reads writes".split()
    banks = {k: tuple(int(r[f]) for f in fields)
             for k, r in tri("banks3", "owner", "bank").items()}
    assert banks == row_banks(3, **options)
    counts = Counter(bindings(3, 5, **options).values())
    print("logical KiB", sum(d*w for d, w, _, _ in banks.values())/8192, "macros", sum(counts.values()))
    area = tri("area", "variant", "module")
    blocks = "ich block_prediction mode_commit slice_ctrl pixel_frontend line_store".split()
    assert set(area) == {(v, m) for v in ("packed", "swift") for m in blocks} | {("lead", "ich")}
    for report in ("timing", "margin"):
        rows = tri(report, "variant", "module")
        assert rows.keys() == area.keys()
        for row in rows.values():
            assert int(row["unconstrained"]) == 0
            if report == "margin":
                assert abs(float(row["setup_ns"])-float(row["reserve_ns"])-0.5) < 1e-5
                assert float(row["hold_ns"]) > 0 and float(row["hold_tns_ns"]) == 0
                assert int(row["electrical_violations"]) == 0
                if row["variant"] != "packed":
                    assert float(row["reg2reg_ns"]) >= 0.5
                print(row["variant"], row["module"], "setup", row["setup_ns"],
                      "reg2reg", row["reg2reg_ns"], "electrical", row["electrical_violations"])
    estimates, per_engine = [], []
    for v, n, read in [("packed", 4, table), ("lead", 3, tri)]:
        r6 = read("r6", "workers", "group")
        cells = read("cells", "variant", "module")
        memory, logic = Decimal(), Decimal()
        for module, group in [("adapter", "input"), ("pixel_frontend", "original"), ("line_store", "history")]:
            names = [module] if group == "input" else [module+"_0", module+"_1"]
            allocated = 0
            for name in names:
                row = cells[v, name]
                copies = int(row["copies"])
                assert copies == (1 if group == "input" else n*3)
                assert int(row["blackbox_pairs"]) == (n*3 if group == "input" else 0)
                allocated += int(row["macros"])*copies
                logic += Decimal(row["area_um2"])*copies
            r = r6[str(n), group]
            assert allocated == int(r["macros"]) == int(r["bytes"])//256
            if n == 3:
                assert allocated == counts[group]
            assert Decimal(r["width_um"])*Decimal(r["height_um"])*allocated == Decimal(r["area_um2"])
            memory += Decimal(r["area_um2"])
        # PF and LS already use R6 above. Use only the other four engine blocks.
        compute = sum(Decimal(area["swift" if v == "lead" and m != "ich" else v, m]["area_um2"])
                      for m in blocks[:4])
        per_engine.append(compute)
        estimates.append(memory+logic+compute*6*n)
        print(v, "R6", memory, "logic", logic, "row subset", memory+logic,
              "four blocks/engine", compute, "extended estimate", estimates[-1], "um²")
    assert estimates[1] < estimates[0] and per_engine[1] < per_engine[0]


if __name__ == "__main__":
    verify_short()
    verify_runtime()
    verify_area()
