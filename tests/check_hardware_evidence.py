"""Cross-check the published hardware audit against the release tables."""
import csv
from decimal import Decimal
import hashlib
import json
import re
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


def check_run(folder, array_count, targets, ram_bits=312642):
    area = rows(folder / "area.csv")
    cells = json.loads((folder / "cell_usage.rpt").read_text(), parse_float=Decimal)["cell_usage_info"]
    # Historical area tables counted only the minimum drive MUX2.
    mux = "MUX2_X1" if folder.name in ("ports", "frequency", "ich-rc", "clock-4ns") else "MUX2_X"
    for key, prefix in [("cells", ""), ("dff", "DFF_X1"), ("mux2", mux), ("buffers", "BUF")]:
        same(sum(int(r[key]) for r in area), sum(c["count"] for c in cells if prefix in c["name"]))
    same(sum(Decimal(r["area_um2"]) for r in area), sum(c["area"]*c["count"] for c in cells))
    arrays = [r for r in rows(folder / "storage-review.csv") if r["version"] == "after"]
    for row in arrays:
        same(int(row["total_bits"]), int(row["count"])*int(row["depth"])*int(row["width"]))
    same(sum(int(r["total_bits"]) for r in arrays), ram_bits + 1920)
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


def check_frequency(prefix, timing, folder=FREQUENCY, *, closed=False):
    reference = (PORTS / "250MHz.sdc").read_text().splitlines()
    targets = (("250MHz", "PASS"),) if closed else (("250MHz", "FAIL"), ("verified", "PASS"))
    for point, status in targets:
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
        path = folder / f"{prefix}{point}"
        sdc = path.with_suffix(".sdc").read_text().splitlines()
        same(sdc[1:], [line.replace("-period 4.000", f"-period {period:.3f}")
                       for line in reference[1:]])
        for key, slack in r.items():
            if key.endswith("_slack_ns"):
                metric = key.removesuffix("_slack_ns")
                text = (folder / f"{prefix}{point}-{metric}.rpt").read_text()
                same(f"{slack:.6f}   slack (" in text, True)
    if closed:
        same(timing["overall_status"], "PASS")
        same(r["functional_status"], "PASS")
        for key in ("setup", "hold"):
            same(r["metrics"][key + "_tns_ns"], 0)
            same(r[key + "_slack_ns"] >= 0, True)
        groups = r["checks"]["reported_path_groups"]
        same(groups["io_setup"], {"paths": 0, "worst_slack_ns": None})
        same((folder / "250MHz-io_setup.rpt").read_text().strip(), "No paths found.")
        for key in ("setup", "hold", "reg2reg_setup", "input_setup", "output_setup",
                    "input_hold", "output_hold"):
            same(groups[key]["paths"] > 0, True)
            same(groups[key]["worst_slack_ns"] >= 0, True)
            same(groups[key]["worst_slack_ns"], r[key + "_slack_ns"])
    else:
        same(timing["250MHz"]["checks"]["cell_counts"], timing["verified"]["checks"]["cell_counts"])


def check_reset_and_offsets(folder, previous, timing):
    paths = (folder / "before-pqr-setup.rpt").read_text().split("Startpoint:")[1:]
    violations = [path for path in paths if "slack (VIOLATED)" in path]
    same(len(violations), 10)
    same(all(p.startswith(" rst_n ") and "Endpoint: pqr_c" in p for p in violations), True)
    transitions = rows(folder / "pqr-transition.csv")
    same(sorted(int(r["core"]) for r in transitions), [0, 1])
    for row in transitions:
        same((row["state_ports"], row["result"]), ("75", "PASS"))
        same(row["previous_pqr_rtlil_sha256"] != row["current_pqr_rtlil_sha256"], True)

    offsets = rows(folder / "rc-offset-storage.csv")
    before = {"rc_delay_debit": (14, 31), "rc_throttle_frac": (0, 10)}
    after = dict.fromkeys((*before, "rc_row[0].xform", "rc_row[2].xform"), (0, 31))
    same(len(offsets), 2 * (len(before) + len(after)))
    for version, data, expected in (("before", previous, before), ("after", timing, after)):
        for core in ("0", "1"):
            group = [r for r in offsets if r["version"] == version and r["core"] == core]
            same({r["signal"]: (int(r["lsb"]), int(r["msb"])) for r in group}, expected)
            for row in group:
                same(row["netlist_sha256"], data["netlist_sha256"])
                same(int(row["dff_bits"]), int(row["msb"]) - int(row["lsb"]) + 1)
    return sum(int(r["dff_bits"]) * (1 if r["version"] == "after" else -1) for r in offsets)


def check_ich_rc(previous, baseline, *, closed=False):
    folder = ROOT / ("clock-4ns" if closed else "ich-rc")
    targets = ("250MHz",) if closed else ("verified", "250MHz")
    timing, matrix = check_run(folder, 352, targets, ram_bits=313154)
    check_frequency("", timing, folder, closed=closed)
    same(timing["liberty_sha256"], previous["liberty_sha256"])
    same(timing["gate"]["netlist_sha256"], timing["netlist_sha256"])
    same(timing["gate"]["functional_status"], "PASS")
    same("PASS cycles=1008285 pixels=18432 dsc_bytes=6276" in
         (folder / "gate.txt").read_text(), True)
    same(matrix, baseline)
    comparisons = rows(folder / "rc-compare.csv")
    same(len({r["case"] for r in comparisons}), 3)
    for field, total in (("cycles", 360000), ("accepted", 280580), ("events", 72299),
                         ("multi", 4258), ("invalid", 12446)):
        same(sum(int(r[field]) for r in comparisons), total)
    same({r["result"] for r in comparisons}, {"PASS"})
    if closed:
        mux = rows(folder / "mux-compare.csv")
        same(len(mux), 3)
        same({r["case"] for r in mux}, {r["case"] for r in comparisons})
        same({r["result"] for r in mux}, {"PASS"})
        same(sum(int(r["cycles"]) for r in mux), 141687)
        for field in ("groups", "overflow", "underflow", "retries", "beats"):
            same(all(int(r[field]) > 0 for r in mux), True)
    else:
        for module in ("ich", "rate_control"):
            for version in ("before", "after"):
                path = (folder / f"{module}-{version}.rpt").read_text()
                same("5.000000" in path, True)
                slack = float(re.search(r"([-+.\d]+)\s+slack \(", path)[1])
                same(slack > 0, version == "after")
    for name, count in (("first-subset.csv", 8), ("rtl-matrix.csv", 83)):
        cases = rows(folder / name)
        same(len({r["case"] for r in cases}), count)
        for row in cases:
            same(int(row["cycles"]), baseline[row["case"]])
            same(row["cycles"], row["before_cycles"])
            for field in ("rtl_lint", "dsc", "reconstruction", "chronon_events"):
                same(row[field], "PASS")
    for row in rows(folder / "lint-summary.csv"):
        for field in ("new", "WIDTHCONCAT", "SELRANGE"):
            same(int(row[field]), 0)
    arrays = rows(folder / "storage-review.csv")

    def inventory(version):
        return sorted(tuple(v for k, v in r.items() if k != "version")
                      for r in arrays if r["version"] == version and r["array"] != "event_bank[].entries")

    same(inventory("before"), inventory("after"))
    words = rows(folder / "rc-event-storage.csv")
    same(len(words), 256)
    for version, data, width in (("before", previous, 40 if closed else 36), ("after", timing, 40)):
        banks = [r for r in arrays if r["version"] == version and r["array"] == "event_bank[].entries"]
        same(len(banks), 1)
        same([int(banks[0][k]) for k in ("count", "depth", "width", "reads", "writes")],
             [32, 4, width, 1, 1])
        group = [r for r in words if r["version"] == version]
        same({tuple(int(r[k]) for k in ("core", "bank", "row")) for r in group},
             {(c, b, n) for c in range(2) for b in range(16) for n in range(4)})
        for r in group:
            same(r["netlist_sha256"], data["netlist_sha256"])
            same([int(r[k]) for k in ("wire_width", "tied_zero_bits", "dff_bits")],
                 [width, width-36, 36])
    budgets = {"ich": 314}
    modules = rows(folder / "storage-modules.csv")
    if closed:
        budgets["rate_control"] = check_reset_and_offsets(folder, previous, timing)
        same(sum(int(r["after_ff_bits"]) for r in modules), 49654)
        same(sum(int(r["instances"]) for r in modules), 178)
        old = {r["module"]: r for r in rows(ROOT / "ich-rc/storage-modules.csv")}
        same({r["module"] for r in modules}, set(old))
        for r in modules:
            for key in ("ram_bits", "rom_bits", "ff_bits"):
                same(r["before_" + key], old[r["module"]]["after_" + key])
            for key in ("ram_bits", "rom_bits"):
                same(r["before_" + key], r["after_" + key])
    for row in modules:
        extra = budgets.get(row["module"], 0)
        same(int(row["after_ff_bits"]) <= int(row["before_ff_bits"]) + extra, True)
    accepted = timing[targets[0]]
    period = 4 if closed else 5
    same(accepted["metrics"]["clock_period_ns"], period)
    endpoints = {r["instance_or_port"]: float(r[f"setup_slack_ns_at_{period}ns"])
                 for r in rows(folder / "endpoint-slack.csv")}
    same(len(endpoints), 168)
    same(min(endpoints.values()), accepted["setup_slack_ns"])
    for core in ("c0", "c1"):
        for module in ("ich", "rate_control"):
            same(endpoints[f"{module}_{core}_i0"] >= 0, True)
    return timing


def check_margin(previous, baseline, *, pipeline=False):
    folder = ROOT / ("pipeline" if pipeline else "margin")
    prior_folder = ROOT / ("margin" if pipeline else "clock-4ns")
    timing, matrix = check_run(folder, 352, ("250MHz",), ram_bits=313154)
    check_frequency("", timing, folder, closed=True)
    same(timing["liberty_sha256"], previous["liberty_sha256"])
    same((folder / "250MHz.sdc").read_bytes(), (prior_folder / "250MHz.sdc").read_bytes())
    same(timing["gate"], {"netlist_sha256": timing["netlist_sha256"], "functional_status": "PASS"})
    same("PASS cycles=1008285 pixels=18432 dsc_bytes=6276" in (folder / "gate.txt").read_text(), True)
    current = timing["250MHz"]
    same(current["setup_slack_ns"] > previous["250MHz"]["setup_slack_ns"], True)
    area = rows(folder / "area.csv")
    same(round(sum(Decimal(r["area_um2"]) for r in area)), current["metrics"]["area_um2"])
    old_area = rows(prior_folder / "area.csv")
    same(sum(int(r["dff"]) for r in old_area) - sum(int(r["dff"]) for r in area), -133 if pipeline else 92)
    endpoints = rows(folder / "endpoint-slack.csv")
    same(len({r["instance_or_port"] for r in endpoints}), 168)
    same(min(float(r["setup_slack_ns_at_4ns"]) for r in endpoints), current["setup_slack_ns"])
    same(matrix, baseline)
    for file, count in (("first-subset.csv", 8), ("rtl-matrix.csv", 83)):
        records = rows(folder / file)
        same(len(records), count)
        same(len({r["case"] for r in records}), count)
        for r in records:
            same(int(r["cycles"]), baseline[r["case"]])
            same(r["cycles"], r["before_cycles"])
            for k in ("rtl_lint", "dsc", "reconstruction", "chronon_events"):
                same(r[k], "PASS")
    for r in rows(folder / "lint-summary.csv"):
        for k in ("new", "WIDTHCONCAT", "SELRANGE"):
            same(int(r[k]), 0)
    if pipeline:
        partitions = rows(folder / "frontend-comparison.csv")
        same(len(partitions), 178)
        same(len({r["partition"] for r in partitions}), 178)
        same([r["partition"] for r in partitions if r["mapping_sha256"] != r["regression_sha256"]],
             ["part-0018", "part-0019"])
        for row in partitions:
            for field in ("mapping_sha256", "regression_sha256", "common_without_src_sha256"):
                same(bool(re.fullmatch("[0-9a-f]{64}", row[field])), True)
        for name in ("mux", "mode", "modecompact"):
            runs = rows(folder / (name + "-compare.csv"))
            same(len(runs), 3)
            same(len({r["case"] for r in runs}), 3)
            same({r["result"] for r in runs}, {"PASS"})
            if name == "mux":
                same(sum(int(r["cycles"]) for r in runs), 141687)
            else:
                same({(r["commits"], r["simultaneous"]) for r in runs}, {("2400", "1200")})
        same((folder / "frame-bank.txt").read_text().count("PASS reset during stalled output"), 2)
    else:
        for file in ("rc-compare.csv", "compact-compare.csv"):
            runs = rows(folder / file)
            same(len({r["case"] for r in runs}), 3)
            same(sum(int(r["cycles"]) for r in runs), 360000)
            same({r["result"] for r in runs}, {"PASS"})
            if file.startswith("compact"):
                same(sum(int(r["slices"]) for r in runs), 336)
        pqr = rows(folder / "pqr-transition.csv")
        same([r["core"] for r in pqr], ["0", "1"])
        for old, new in zip(rows(prior_folder / "pqr-transition.csv"), pqr):
            same(old["current_pqr_rtlil_sha256"], new["previous_pqr_rtlil_sha256"])
            same((new["state_ports"], new["result"]), ("75", "PASS"))

    modules = rows(folder / "storage-modules.csv")
    same(sum(int(r["instances"]) for r in modules), 178)
    prior = {r["module"]: r for r in rows(prior_folder / "storage-modules.csv")}
    same({r["module"] for r in modules}, set(prior))
    for r in modules:
        for k in ("ff_bits", "ram_bits", "rom_bits"):
            same(r["before_" + k], prior[r["module"]]["after_" + k])
            delta = 92 if (r["module"], k) == ("rate_control", "ff_bits") else 0
            if pipeline:
                delta = -136 if (r["module"], k) == ("frame_output", "ff_bits") else 0
            same(int(r["before_" + k]) - int(r["after_" + k]), delta)
    arrays = rows(folder / "storage-review.csv")
    prior_arrays = rows(prior_folder / "storage-review.csv")
    for version in ("before", "after"):
        if pipeline and version == "after":
            for row in prior_arrays:
                if row["array"] in ("mc_group_ich_pixels", "mc_group_orig_within"):
                    same(row["reads"], "16")
                    row["reads"] = "17"
        same([list(r.values())[1:] for r in arrays if r["version"] == version],
             [list(r.values())[1:] for r in prior_arrays if r["version"] == "after"])
    for version, data, width in (("before", previous, 9 if pipeline else 32), ("after", timing, 9)):
        scale = [r for r in rows(folder / "rc-scale-storage.csv") if r["version"] == version]
        words = [r for r in rows(folder / "rc-event-storage.csv") if r["version"] == version]
        same((len(scale), len(words)), (4, 128))
        same({r["netlist_sha256"] for r in scale + words}, {data["netlist_sha256"]})
        same({(r["core"], r["signal"]) for r in scale},
             {(c, n) for c in "01" for n in ("rc_current_scale", "rc_scale_adjust_counter")})
        for r in scale:
            same([int(r[k]) for k in ("lsb", "msb", "dff_bits")], [0, width - 1, width])
        same(len({(r["core"], r["bank"], r["row"]) for r in words}), 128)
        for r in words:
            same([int(r[k]) for k in ("wire_width", "tied_zero_bits", "dff_bits")], [40, 4, 36])

    proof = timing["sizing"]
    same((proof["exact_diff"], proof["cell_sat"]), ("PASS", "PASS"))
    plan = folder / "drive-plan.csv"
    same(hashlib.sha256(plan.read_bytes()).hexdigest(), proof["drive_plan_sha256"])
    changes = rows(plan)
    same(len(changes), proof["resized_cells"])
    same(len({r["instance"] for r in changes}), len(changes))
    same(len({(r["from_cell"], r["to_cell"]) for r in changes}), proof["proven_cell_pairs"])
    for r in changes:
        same("DFF" in r["from_cell"] + r["to_cell"], False)
    placement = rows(folder / "local-placement.csv")
    blocks = {"bp", "flat", "pqr-td", "mc-td", "rc-td"}
    if pipeline:
        blocks.add("so-td")
    same({(r["block"], r["stage"]) for r in placement},
         {(b, s) for b in blocks for s in ("mapped", "placed", "resized")})
    same(2 * sum(int(r["resized"]) for r in placement), len(changes))
    routing = rows(folder / "local-routing.csv")
    same({(r["block"], r["stage"]) for r in routing}, {(b, s) for b in blocks for s in ("route", "clean")})
    for r in routing:
        rpt = (folder / f"{r['block']}-{r['stage']}.rpt").read_text()
        same(r["setup_ns"] + "   slack (" in rpt, True)
        if r["stage"] == "clean":
            same((float(r["tns_ns"]), int(r["violations"])), (0, 0))
            same(min(float(r[k]) for k in ("setup_ns", "hold_ns")) > 0, True)
    return timing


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
    prior = check_ich_rc(new, matrix)
    first_4ns = check_ich_rc(prior, matrix, closed=True)
    margin = check_margin(first_4ns, matrix)
    check_margin(margin, matrix, pipeline=True)
    print("Hardware evidence checks passed")


if __name__ == "__main__":
    check()
