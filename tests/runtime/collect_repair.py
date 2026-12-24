"""Extract path-free summaries of the original and repaired OpenROAD runs."""
import csv
from decimal import Decimal
import json
from pathlib import Path
import re
from shutil import copyfile
import subprocess
import sys


def stats(path):
    cells = json.loads((path/"usage.rpt").read_text(),parse_float=Decimal)["cell_usage_info"]
    counts = {c["name"]: c["count"] for c in cells}
    macro = counts.pop("dsce_sram_256x8_1rw")
    area = sum(c["area"]*c["count"] for c in cells)
    dff = sum(n for k,n in counts.items() if k.startswith("DFF"))
    log = (path/"sta.log").read_text()
    assert "has no liberty cell" in log and "[ERROR" not in log
    assert abs(Decimal(re.search(r"^  Total\s+\d+\s+([\d.]+)",log,re.M)[1])-area) < Decimal(".01")
    slack = [re.search("^"+key+r" ([-.\d]+)",log,re.M)[1] for key in
             ("worst slack max","tns max","worst slack min","tns min")]
    setup = (path/"check_setup.rpt").read_text()
    unconstrained = sum(map(int,re.findall(r"(\d+) unconstrained endpoint",setup)))
    electrical = (path/"electrical.rpt").read_text().count("(VIOLATED)")
    return [sum(counts.values()), dff, macro, format(area,"f"), *slack, unconstrained, electrical]


def main(source, reset, first, final, previous=None):
    data = final/"evidence"
    data.mkdir(exist_ok=True)
    clock = (source/"pair_top").resolve().parent/"target/clock.sdc"
    copyfile(clock, data/"clock.sdc")
    copyfile(source/"area.csv",data/"raw-area.csv")
    with (data/"timing.csv").open("w") as f:
        w = csv.writer(f,lineterminator="\n")
        w.writerow(("scope step cells dff macros area_um2 setup_ns setup_tns_ns hold_ns "
                    "hold_tns_ns unconstrained electrical").split())
        for name, path in (("raw",source), ("tree",reset), ("tune1",first), ("tune2",final)):
            bound = (path/"pair_top").resolve().parent
            assert (bound/"target/clock.sdc").read_bytes() == clock.read_bytes()
            if bound != path.resolve():
                # Only the adapter was remapped. Verify the entire pair is identical.
                with (bound/"integrated.v").open() as a, (path/"integrated.v").open() as b:
                    for line in a:
                        if line.startswith("module dsce_runtime("):
                            assert next(b).startswith("module dsce_runtime(")
                            break
                        assert line == next(b)
                    else:
                        raise AssertionError("missing runtime boundary")
            w.writerow(["pair",name,*stats(path/"pair_top")])
        if previous:
            assert (previous/"target/clock.sdc").read_bytes() == clock.read_bytes()
            w.writerow(["runtime","direct",*stats(previous/"dsce_runtime")])
            before = previous/"dsce_runtime/max.rpt"
            paths = before.read_text().split("Startpoint:")[1:5]
            assert all("rst_n " in r and "(VIOLATED)" in r for r in paths)
            (data/"direct.rpt").write_text("\n".join("Startpoint:"+r.rstrip() for r in paths)+"\n")
        assert (final/"target/clock.sdc").read_bytes() == clock.read_bytes()
        w.writerow(["runtime","sync",*stats(final/"dsce_runtime")])
    subprocess.run([sys.executable,"tests/runtime/path_excerpt.py",final],check=True)
    for name in ("pair-max.rpt","pair-min.rpt","pair-reg.rpt","top-max.rpt","top-min.rpt","proof.csv"):
        copyfile(final/name,data/name)
    for scope in ("pair_top","dsce_runtime"):
        copyfile(final/scope/"usage.rpt",data/(scope+".json"))
    print((data/"timing.csv").read_text())


if __name__ == "__main__":
    main(*map(Path,sys.argv[1:]))
