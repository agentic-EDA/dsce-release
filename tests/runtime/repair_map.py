"""Apply a balanced reset tree and drive substitutions to the runtime netlist."""
import argparse
import csv
from pathlib import Path
import re


def electrical(path):
    pins = set()
    for line in path.read_text().splitlines():
        if "(VIOLATED)" in line:
            pin = re.sub(r"^workers\[\d+\]\.stripes\[\d+\]\.engine/", "", line.split()[0])
            if "/" in pin:
                pins.add(pin.rsplit("/",1)[0])
    return pins


def region(name):
    if name == "dsce_runtime":
        return ""
    if name == "pair_top":
        return "pair/"
    return name.split(".engine.")[1].replace(".", "/", 2) + "/"


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("lib", type=Path)
    p.add_argument("--plan", type=Path)
    p.add_argument("--previous", type=Path, help="prior STA directory with residual electrical failures")
    p.add_argument("--probe", type=Path, help="screen adapter drivers independently of engine mapping")
    args = p.parse_args()
    src = args.source
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    assert out.resolve() != src.resolve()
    cells = set(re.findall(r"(?m)^\s*cell\s*\((\w+)\)", args.lib.read_text()))
    if args.probe:
        bad = (electrical(args.probe/"dsce_runtime/electrical.rpt") |
               electrical(src/"pair_top/electrical.rpt"))
    else:
        bad = electrical(src/"dsce_runtime/electrical.rpt") | electrical(src/"pair_top/electrical.rpt")
    plan = {}
    if args.plan:
        with args.plan.open() as f:
            plan = {k:v for k,v in csv.reader(f)}
    if args.probe:
        # Names of adapter cells change on remapping. Only keep pair decisions.
        plan = {k:v for k,v in plan.items() if k.startswith("dut/")}
    if args.previous:
        residual = electrical(args.previous/"pair_top/electrical.rpt")
        bad.update(residual)
        if residual & plan.keys():
            raise ValueError("An already resized cell still violates its electrical limit")
    branches = 8
    root = "dsce_rst_root"
    tree = f"  wire {root};\n  BUF_X4 dsce_root (.A(rst_n), .Z({root}));\n"
    for i in range(branches):
        tree += f"  wire dsce_rst_{i};\n  BUF_X8 dsce_leaf_{i} (.A({root}), .Z(dsce_rst_{i}));\n"
    changes = {}
    sinks = 0
    with (src/"integrated.v").open() as f, (out/"integrated.v").open("w") as g:
        prefix = None
        for line in f:
            if line.startswith("module "):
                prefix = region(line.split()[1].split("(")[0])
            if prefix == "dut/":
                if line == "  wire rst_n;\n":
                    line += tree
                if ".rst_n(rst_n)" in line:
                    line = line.replace(".rst_n(rst_n)",f".rst_n(dsce_rst_{sinks%branches})")
                    sinks += 1
            if "_X" in line and line.endswith(" (\n"):
                cell, inst, _ = line.split()
                key = prefix + inst
                if key in bad or key in plan:
                    assert key not in changes, key
                    kind, size = cell.rsplit("_X",1)
                    new = plan.get(key,kind+"_X"+str(int(size)*2))
                    if new == "split":
                        assert cell == "OAI33_X1"
                        ports = {}
                        for part in f:
                            if part == "  );\n":
                                break
                            pin, wire = re.fullmatch(r"    \.(\w+)\(([^)]+)\),?\n",part).groups()
                            ports[pin] = wire
                        assert set(ports) == {"A1","A2","A3","B1","B2","B3","ZN"}
                        for side in "AB":
                            wire = f"dsce_n{side}{inst}"
                            pins = ", ".join(f".A{i}({ports[side+str(i)]})" for i in (1,2,3))
                            g.write(f"  wire {wire};\n  NOR3_X1 split{side}{inst} ({pins}, .ZN({wire}));\n")
                        g.write(f"  OR2_X2 merge{inst} (.A1(dsce_nA{inst}), .A2(dsce_nB{inst}), .ZN({ports['ZN']}));\n")
                        changes[key] = cell, new
                        continue
                    if (new not in cells and key not in plan) or new == "isolate":
                        pin = "Q" if kind == "DFF" else "ZN"
                        net = "dsce_iso"+inst
                        body = []
                        for part in f:
                            body.append(part)
                            if part == "  );\n":
                                break
                        body = "".join(body)
                        old = re.search(r"\."+pin+r"\(([^)]+)\)",body)[1]
                        body = body.replace(f".{pin}({old})", f".{pin}({net})")
                        g.write(f"  wire {net};\n"+line+body)
                        g.write(f"  BUF_X2 iso{inst} (.A({net}), .Z({old}));\n")
                        changes[key] = cell, "isolate"
                        continue
                    if new not in cells or new.split("_X")[0] != kind:
                        raise ValueError((key,cell,new))
                    changes[key] = cell, new
                    line = line.replace(cell,new,1)
            g.write(line)
    missing = (bad | set(plan))-changes.keys()
    assert not missing, sorted(missing)[:5]
    assert sinks == 167, sinks
    with (out/"drives.csv").open("w") as f:
        w = csv.writer(f,lineterminator="\n")
        for key, (_, cell) in sorted(changes.items()):
            w.writerow([key,cell])
    print("Reset sinks", sinks, "sized",len(changes))


if __name__ == "__main__":
    main()
