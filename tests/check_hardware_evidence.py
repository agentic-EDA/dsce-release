"""Cross-check the published hardware audit against the release tables."""
import csv
from decimal import Decimal
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "reports/evidence"
PORTS = ROOT / "ports"
FREQUENCY = ROOT / "frequency"


def rows(path):
    with path.open() as file:
        return list(csv.DictReader(file))


def same(actual, expected):
    if actual != expected:
        raise ValueError(f"{actual} != {expected}")


def check_run(folder, array_count, targets):
    area = rows(folder / "area.csv")
    cells = json.loads((folder / "cell_usage.rpt").read_text(), parse_float=Decimal)["cell_usage_info"]
    for key, prefix in [("cells", ""), ("dff", "DFF_X1"), ("mux2", "MUX2_X1"), ("buffers", "BUF")]:
        same(sum(int(r[key]) for r in area), sum(c["count"] for c in cells if prefix in c["name"]))
    same(sum(Decimal(r["area_um2"]) for r in area), sum(c["area"]*c["count"] for c in cells))
    arrays = [r for r in rows(folder / "storage-review.csv") if r["version"] == "after"]
    for row in arrays:
        same(int(row["total_bits"]), int(row["count"])*int(row["depth"])*int(row["width"]))
    same(sum(int(r["total_bits"]) for r in arrays), 312642 + 1920)
    same(sum(int(r["count"]) for r in arrays), array_count)
    same(sum(int(r["count"]) for r in arrays if int(r["width"]) > 128), 68)
    same(max(int(r["width"]) for r in arrays if int(r["depth"]) > 16), 64)

    matrix = {r["case"]: int(r["cycles"]) for r in rows(folder / "rtl-matrix.csv")}
    waits = rows(folder / "waits.csv")
    same(len(matrix), 83)
    same(len(waits), 116)
    same({(r["case"], r["core"]) for r in waits},
         {(k, core) for k in matrix if k.startswith("functional--") for core in ("0", "1")})
    frame = json.loads((folder / "frame.json").read_text())
    commands = rows(folder / "controller.csv")
    for row in waits:
        same(int(row["frame_cycles"]), matrix[row["case"]])
        if row["case"] == "functional--base-rgb444-8bpc-cbr":
            same(frame["cycles"], matrix[row["case"]])
            for key in ("ich", "flatness", "command_cycles"):
                same(int(row[key]), sum(int(r["cycles"]) for r in commands
                     if r["core"] == row["core"] and (key == "command_cycles" or key == r["target"])))
    recovery = json.loads((folder / "recovery.json").read_text())
    same(recovery["frame_sha256"], frame["frame_sha256"])
    same(recovery["matched_beats"], frame["beats"])
    same(recovery["cycles"], frame["cycles"] + recovery["dsc_stalls"] + recovery["status_stalls"])
    same(frame["last_output"] - frame["first_output"] + 1, frame["beats"])
    timing = json.loads((folder / "timing.json").read_text())
    for target in targets:
        for metric in ("setup", "hold"):
            slack = timing[target][metric + "_slack_ns"]
            label = "MET" if slack >= 0 else "VIOLATED"
            same(f"{slack:.6f}   slack ({label})" in
                 (folder / f"{target}-{metric}.rpt").read_text(), True)

    same(all(int(r["before"]) >= int(r["after"]) for r in rows(folder / "lint.csv")), True)
    same(len(rows(folder / "lint-summary.csv")), 14)
    ranges = rows(folder / "ranges.csv")
    same({r["case"] for r in ranges}, set(matrix))
    for r in ranges:
        for key in ("residual", "pixel", "ich"):
            low = -65536 if key == "residual" else 0
            same(low <= int(r[key+"_min"]) <= int(r[key+"_max"]) <= 65535, True)
    return timing, matrix


def check_frequency(prefix, timing):
    reference = (PORTS / "250MHz.sdc").read_text().splitlines()
    for point, status in (("250MHz", "FAIL"), ("verified", "PASS")):
        r = timing[point]
        same(r["timing_status"], status)
        same(r["flow_status"], "PASS")
        same(r["scope"], "FULL_TOP")
        c = r["checks"]
        same(c["declared_abc_delay_ps"], 4000)
        same(c["declared_output_load_ff"], 20)
        for key in ("design_rule_violation_count", "unconstrained_endpoint_count",
                    "missing_input_delay_count", "missing_output_delay_count"):
            same(c[key], 0)
        period = r["metrics"]["clock_period_ns"]
        if point == "250MHz":
            same(period, 4)
        same(c["declared_clock_period_ns"], period)
        path = FREQUENCY / f"{prefix}{point}"
        sdc = path.with_suffix(".sdc").read_text().splitlines()
        same(sdc[1:], [line.replace("-period 4.000", f"-period {period:.3f}")
                       for line in reference[1:]])
        for key, slack in r.items():
            if key.endswith("_slack_ns"):
                metric = key.removesuffix("_slack_ns")
                text = (FREQUENCY / f"{prefix}{point}-{metric}.rpt").read_text()
                same(f"{slack:.6f}   slack (" in text, True)
    same(timing["250MHz"]["checks"]["cell_counts"], timing["verified"]["checks"]["cell_counts"])


def check():
    old, baseline = check_run(PORTS, 344, ("100MHz", "8p5ns", "120MHz", "250MHz"))
    same(old["100MHz_with_gate"]["overall_status"], "PASS")
    first = json.loads((FREQUENCY / "first-timing.json").read_text())
    check_frequency("first-", first)
    new, matrix = check_run(FREQUENCY, 352, ("verified", "250MHz"))
    check_frequency("", new)
    endpoints = rows(FREQUENCY / "endpoint-slack.csv")
    same(min(float(r["setup_slack_ns_at_6ns"]) for r in endpoints),
         new["verified"]["setup_slack_ns"])
    same(new["verified"]["metrics"]["clock_period_ns"], 6)
    same(new["gate"]["functional_status"], "PASS")
    same(new["gate"]["netlist_sha256"], new["netlist_sha256"])
    same("PASS cycles=1008285 pixels=18432 dsc_bytes=6276" in
         (FREQUENCY / "gate.txt").read_text(), True)
    same(matrix, baseline)
    same(len(rows(FREQUENCY / "first-subset.csv")), 8)
    for file in ("first-subset.csv", "rtl-matrix.csv"):
        for row in rows(FREQUENCY / file):
            same(int(row["cycles"]), baseline[row["case"]])
            for field in ("rtl_lint", "dsc", "reconstruction", "chronon_events"):
                same(row[field], "PASS")
    print("Hardware evidence checks passed")


if __name__ == "__main__":
    check()
