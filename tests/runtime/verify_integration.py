"""Reconcile Yosys hierarchy totals, LEF footprints, OpenROAD usage and video runs."""
from decimal import Decimal as D
import csv
import re
from pathlib import Path
from acceptance import verify


def read(name):
    with (Path(__file__).resolve().parents[2] / "reports/evidence/integration" / name).open() as f:
        return list(csv.DictReader(f))


def pools():
    rows = read("pools.csv")
    assert [r["run"] for r in rows] == ["full4", "raster4", "raster4", "full5", "raster5", "raster5"]
    previous = 0
    for i, r in enumerate(rows):
        assert r["size"] == "1920x1080" and int(r["bytes"]) == 2073732
        assert int(r["beats"]) == 259217 and int(r["frame"]) == 1+(i % 3 == 2)
        assert int(r["finish"]) == int(r["interval"]) + previous
        assert int(r["interval"]) == int(r["cycles"]) + 2*(i % 3 == 2)
        assert (int(r["peak_pixels"]) > 0) == r["run"].startswith("raster")
        assert 0 <= int(r["longest_input_stall"]) <= int(r["input_stalls"]) < int(r["cycles"])
        previous = int(r["finish"]) if i % 3 == 1 else 0
        print(r["run"], r["frame"], r["cycles"], r["peak_pixels"])


def area():
    rows = {r["scope"]: r for r in read("area.csv")}
    a, p, t = (rows[name] for name in ("adapter", "pair", "runtime"))
    assert (int(a["copies"]), int(p["copies"]), int(t["copies"])) == (1, 9, 1)
    assert tuple(int(r["macros_per_copy"]) for r in (a, p, t)) == (162, 38, 504)
    for key in ("logic_um2_per_copy", "macro_um2_per_copy", "cells_per_copy", "macros_per_copy"):
        assert D(a[key])+9*D(p[key]) == D(t[key])
    for r in rows.values():
        assert D(r["macro_um2_per_copy"]) == D("60.05")*D("118.965")*D(r["macros_per_copy"])
        assert D(r["total_um2"]) == D(r["copies"])*(D(r["logic_um2_per_copy"])+D(r["macro_um2_per_copy"]))
    blocks = read("blocks.csv")
    for key, col in (("logic_um2","logic_um2_per_copy"),("cells","cells_per_copy"),("macros","macros_per_copy")):
        assert sum(D(block[key]) for block in blocks) == D(p[col])
    assert all(0 <= int(block["dff"]) <= int(block["cells"]) for block in blocks)
    print("Mapped area (um²)", t["total_um2"])
    sta = read("sta.csv")
    assert [r["scope"] for r in sta] == ["pair_top", "dsce_runtime"]
    for row in sta:
        assert sum(int(r["violations"]) for r in read("electrical.csv") if r["scope"] == row["scope"]) == int(row["electrical"])
        tag = "pair" if row["scope"] == "pair_top" else "top"
        keys = {"max":"setup_ns", "min":"hold_ns"}
        if tag == "pair":
            keys["reg"] = "reg_setup_ns"
        for kind, key in keys.items():
            path = Path(__file__).resolve().parents[2]/"reports/evidence/integration"/f"{tag}-{kind}.rpt"
            slack = re.search(r"([-.\d]+)\s+slack \(", path.read_text())[1]
            assert D(slack) == D(row[key])
        scope = {"pair_top": p, "dsce_runtime": t}[row["scope"]]
        assert int(row["macros"]) == int(scope["macros_per_copy"])
        assert int(row["cells"]) == int(scope["cells_per_copy"])
        if row["scope"] == "pair_top":
            total = sum(D(row[key]) for key in ("internal_W", "switching_W", "leakage_W"))
            assert abs(total - D(row["total_W"])) < total*D("0.00001")
        for key in ("setup", "hold"):
            assert D(row[key+"_tns_ns"]) <= min(0,D(row[key+"_ns"]))
        print(row["scope"], "setup (ns)", row["setup_ns"], "hold (ns)", row["hold_ns"])


if __name__ == "__main__":
    verify(read("frames.csv"))
    pools()
    area()
