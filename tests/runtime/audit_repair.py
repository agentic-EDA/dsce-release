"""Check the actual netlist delta and SAT-prove each local Liberty substitution."""
from collections import Counter
import csv
from pathlib import Path
import re
import subprocess
import sys

from repair_map import region


def audit(source, out):
    changes = Counter()
    reset = Counter()
    with (source/"integrated.v").open() as gold, (out/"integrated.v").open() as gate:
        for a in gold:
            if a.startswith("module "):
                scope = region(a.split()[1].split("(")[0])
                copies = 1 if not scope else 9
            assert not re.search(r"dsce_(?:iso_|n[AB]_|rst_|root |leaf_)", a)
            b = next(gate)
            if a == b:
                continue
            if b == "  wire dsce_rst_root;\n":
                assert scope == "dut/" and not reset
                assert next(gate).strip() == "BUF_X4 dsce_root (.A(rst_n), .Z(dsce_rst_root));"
                changes["identity", "BUF_X4"] += copies
                for i in range(8):
                    assert next(gate).strip() == f"wire dsce_rst_{i};"
                    assert next(gate).strip() == f"BUF_X8 dsce_leaf_{i} (.A(dsce_rst_root), .Z(dsce_rst_{i}));"
                changes["identity", "BUF_X8"] += 8*copies
                assert next(gate) == a
                continue
            if ".rst_n(rst_n)" in a:
                assert scope == "dut/"
                idx = re.fullmatch(r"    \.rst_n\(dsce_rst_([0-7])\),?\n", b)[1]
                assert b.replace("dsce_rst_"+idx,"rst_n") == a
                reset[idx] += 1
                continue
            old, inst = re.fullmatch(r"  (\w+_X\d+) (_\d+_) \(\n", a).groups()
            if b.startswith("  wire dsce_iso"):
                assert b.strip() == "wire dsce_iso"+inst+";" and next(gate) == a
                net = None
                for line in gold:
                    mod = next(gate)
                    if line != mod:
                        netpin, wire = re.fullmatch(r"    \.(ZN|Q)\(([^)]+)\),?\n", line).groups()
                        assert net is None and mod == line.replace("("+wire+")","(dsce_iso"+inst+")")
                        net = wire
                    if line == "  );\n":
                        break
                assert net and next(gate).strip() == f"BUF_X2 iso{inst} (.A(dsce_iso{inst}), .Z({net}));"
                changes["identity", "BUF_X2"] += copies
            elif b.startswith("  wire dsce_nA"):
                assert old == "OAI33_X1" and b.strip() == "wire dsce_nA"+inst+";"
                ports = {}
                for line in gold:
                    if line == "  );\n":
                        break
                    pin, net = re.fullmatch(r"    \.(\w+)\(([^)]+)\),?\n",line).groups()
                    assert pin not in ports
                    ports[pin] = net
                assert len(ports) == 7
                for side in "AB":
                    if side == "B":
                        assert next(gate).strip() == "wire dsce_nB"+inst+";"
                    name = f"dsce_n{side}{inst}"
                    mod = next(gate).strip()
                    assert mod.startswith(f"NOR3_X1 split{side}{inst} (")
                    nets = re.findall(r"\.\w+\(([^)]+)\)",mod)
                    assert nets == [ports[side+"1"],ports[side+"2"],ports[side+"3"],name]
                    assert re.findall(r"\.(\w+)\(",mod) == ["A1","A2","A3","ZN"]
                assert next(gate).strip() == f"OR2_X2 merge{inst} (.A1(dsce_nA{inst}), .A2(dsce_nB{inst}), .ZN({ports['ZN']}));"
                changes[old,"decomp"] += copies
            else:
                new = b.split()[0]
                assert a.replace(old,new,1) == b
                assert old.split("_X")[0] == new.split("_X")[0]
                changes[old,new] += copies
        assert next(gate,None) is None and sum(reset.values()) == 167 and len(reset) == 8
    return changes


def prove(changes, out, lib):
    helpers = out/"replacements.v"
    helpers.write_text("""module identity(input A, output Z);
  assign Z = A;
endmodule
module decomp(input A1,A2,A3,B1,B2,B3, output ZN);
  wire u,v;
  NOR3_X1 lhs(.A1(A1),.A2(A2),.A3(A3),.ZN(u));
  NOR3_X1 rhs(.A1(B1),.A2(B2),.A3(B3),.ZN(v));
  OR2_X2 join_gate(.A1(u),.A2(v),.ZN(ZN));
endmodule
""")
    proof = [f"read_liberty -ignore_miss_func {lib}",f"read_verilog {helpers}"]
    for i, (a,b) in enumerate(sorted(changes)):
        seq = "-seq 2 -set-init-zero" if a.startswith("DFF") else ""
        proof += [f"miter -equiv -flatten {a} {b} m{i}",f"sat -verify -prove trigger 0 {seq} m{i}"]
    path = out/"proof.ys"
    path.write_text("\n".join(proof)+"\n")
    log = out/"proof.log"
    with log.open("w") as f:
        subprocess.run(["yosys","-Q","-s",str(path)],stdout=f,check=True)
    assert log.read_text().count("SAT proof finished - no model found: SUCCESS!") == len(changes)
    with (out/"proof.csv").open("w") as f:
        w = csv.writer(f,lineterminator="\n")
        w.writerow(["original","replacement","instances","proof"])
        for (a,b), n in sorted(changes.items()):
            w.writerow([a,b,n,"SAT-2-zero" if a.startswith("DFF") else "SAT"])


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("audit requires assertions")
    src, root = map(Path,sys.argv[1:3])
    prove(audit(src,root),root,sys.argv[3])
