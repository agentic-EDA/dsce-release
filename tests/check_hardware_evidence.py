"""Cross-check the published hardware audit against the release tables."""
import csv
from decimal import Decimal
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "reports/evidence"
AUDIT = ROOT / "audit"
WIDTH = ROOT / "width"


def rows(path):
    with path.open() as file:
        return list(csv.DictReader(file))


def same(actual, expected):
    if actual != expected:
        raise ValueError(f"{actual} != {expected}")


def check():
    area = rows(AUDIT / "area.csv")
    cells = json.loads((WIDTH / "cell_usage.rpt").read_text(), parse_float=Decimal)["cell_usage_info"]
    for key, prefix in [("cells", ""), ("dff", "DFF_X1"), ("mux2", "MUX2_X1"), ("buffers", "BUF")]:
        same(sum(int(r[key]) for r in area), sum(c["count"] for c in cells if prefix in c["name"]))
    same(sum(Decimal(r["area_um2"]) for r in area), sum(c["area"]*c["count"] for c in cells))
    arrays = [r for r in rows(WIDTH / "storage-review.csv") if r["version"] == "after"]
    for row in arrays:
        same(int(row["total_bits"]), int(row["count"])*int(row["depth"])*int(row["width"]))
    same(sum(int(r["total_bits"]) for r in arrays), 463642 + 1920)
    same(sum(int(r["count"]) for r in arrays), 356)
    same(sum(int(r["count"]) for r in arrays if int(r["width"]) > 128), 68)
    same(max(int(r["width"]) for r in arrays if int(r["depth"]) > 16), 64)

    matrix = {r["case"]: int(r["cycles"]) for r in rows(WIDTH / "rtl-matrix.csv")}
    waits = rows(AUDIT / "waits.csv")
    same(len(matrix), 83)
    same(len(waits), 116)
    same({(r["case"], r["core"]) for r in waits},
         {(k, core) for k in matrix if k.startswith("functional--") for core in ("0", "1")})
    frame = json.loads((AUDIT / "frame.json").read_text())
    commands = rows(AUDIT / "controller.csv")
    for row in waits:
        same(int(row["frame_cycles"]), matrix[row["case"]])
        if row["case"] == "functional--base-rgb444-8bpc-cbr":
            same(frame["cycles"], matrix[row["case"]])
            for key in ("ich", "flatness", "command_cycles"):
                same(int(row[key]), sum(int(r["cycles"]) for r in commands
                     if r["core"] == row["core"] and (key == "command_cycles" or key == r["target"])))
    recovery = json.loads((AUDIT / "recovery.json").read_text())
    same(recovery["frame_sha256"], frame["frame_sha256"])
    same(recovery["matched_beats"], frame["beats"])
    same(recovery["cycles"], frame["cycles"] + recovery["dsc_stalls"] + recovery["status_stalls"])
    same(frame["last_output"] - frame["first_output"] + 1, frame["beats"])
    for metric in ("setup", "hold"):
        slack = (AUDIT / f"{metric}.rpt").read_text().split()[-1]
        same(slack + "   slack (MET)" in (WIDTH / f"100MHz-{metric}.rpt").read_text(), True)
    print("Hardware evidence checks passed")


if __name__ == "__main__":
    check()
