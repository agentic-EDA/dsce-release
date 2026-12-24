"""Verify timing closure on covered paths, the area delta and the local proof manifest."""
import csv
from decimal import Decimal as D
import json
from pathlib import Path
import re

DATA = Path(__file__).resolve().parents[2] / "reports/evidence"


def table(name):
    with (DATA / name).open() as f:
        return list(csv.DictReader(f))


def check_usage(scope, row):
    usage = DATA / "repair" / (scope+".json")
    entries = json.loads(usage.read_text(), parse_float=D)["cell_usage_info"]
    cells = {e["name"]: e["count"] for e in entries}
    assert len(cells) == len(entries)
    assert cells.pop("dsce_sram_256x8_1rw") == int(row["macros"])
    assert sum(cells.values()) == int(row["cells"])
    assert sum(v for k,v in cells.items() if k.startswith("DFF")) == int(row["dff"])
    assert sum(e["area"]*e["count"] for e in entries) == D(row["area_um2"])


def check():
    if not __debug__:
        raise RuntimeError("verification requires assertions")
    assert (DATA/"pipeline/250MHz.sdc").read_bytes() == (DATA/"repair/clock.sdc").read_bytes()
    timing = table("repair/timing.csv")
    results = {(r["scope"],r["step"]): r for r in timing}
    assert len(results) == len(timing) == 6
    raw = {r["scope"]: r for r in table("integration/sta.csv")}
    raw_area = {r["scope"]: r for r in table("repair/raw-area.csv")}
    direct = (DATA/"repair/direct.rpt").read_text()
    assert direct.count("(VIOLATED)") == 4 and direct.count("Startpoint: rst_n ") == 4
    for pin in ("config_rdy","pixel_rdy","dsc_vld","status_vld"):
        assert f"Endpoint: {pin} " in direct
    for name, module, tag, macros in [("pair","pair_top","pair",38),("runtime","dsce_runtime","top",504)]:
        if name == "pair":
            before, after = results[name,"raw"], results[name,"tune2"]
            for field in ("setup_ns","hold_ns","setup_tns_ns","hold_tns_ns","electrical","cells"):
                assert before[field] == raw[module][field]
        else:
            before, after = results[name,"direct"], results[name,"sync"]
            assert D(before["setup_ns"]) < 0 and int(before["electrical"]) == 0
        check_usage(module, after)
        for row in timing:
            if row["scope"] == name:
                assert row["dff"] == before["dff"] and int(row["macros"]) == macros
        assert D(after["setup_ns"]) >= 0 and D(after["hold_ns"]) >= 0
        assert D(after["setup_tns_ns"]) == D(after["hold_tns_ns"]) == 0
        assert int(after["electrical"]) == 0
        assert int(after["unconstrained"]) == (64 if name == "pair" else 0)
        paths = [("max","setup_ns"),("min","hold_ns")]
        if tag == "pair":
            paths.append(("reg","setup_ns"))
        for suffix, key in paths:
            report = (DATA/"repair"/f"{tag}-{suffix}.rpt").read_text()
            assert "Startpoint:" in report and "Endpoint:" in report
            assert D(re.search(r"([-.\d]+)\s+slack \(MET\)",report)[1]) == D(after[key])
        print(name, "setup", after["setup_ns"], "hold", after["hold_ns"], "area", after["area_um2"])
    assert D(results["pair","tree"]["setup_ns"]) < 0 < D(results["pair","tune1"]["setup_ns"])
    proof = table("repair/proof.csv")
    assert len(proof) == 28
    assert sum(int(r["instances"]) for r in proof if r["replacement"] == "decomp") == 342
    assert sum(int(r["instances"]) for r in proof if r["original"] == "identity") == 144
    assert len(proof) == len({(r["original"],r["replacement"]) for r in proof})
    added = 0
    for row in proof:
        a,b,n = row["original"],row["replacement"],int(row["instances"])
        assert n > 0 and row["proof"] == ("SAT-2-zero" if a.startswith("DFF") else "SAT")
        if a == "identity":
            assert b.startswith("BUF_X")
            added += n
        elif b == "decomp":
            assert a == "OAI33_X1"
            added += 2*n
        else:
            assert a.split("_X")[0] == b.split("_X")[0]
    before, after = raw_area["runtime"], results["runtime","sync"]
    assert added == int(after["cells"])-int(before["cells_per_copy"])
    print(len(proof), "substitution classes,", added, "additional cells,",
          D(after["area_um2"])-D(before["total_um2"]), "additional um^2")


if __name__ == "__main__":
    check()
