"""Offline RTLScout experiment on the DSCE predictor with registered boundaries."""
import json
from pathlib import Path
import os
import subprocess
import sys

opt = Path.home()/".local/opt"
scout = Path(os.getenv("RTLSCOUT_ROOT", opt/"rtlscout_rebuild"))
ppa = Path(os.getenv("PPA_ROOT", opt/"eda-tools/ppa"))
sys.path.insert(0, str(scout))
from scout_rebuild.eda.metrics import path_info
from scout_rebuild.ranking import frontier

kit = ppa/"orfs/flow/platforms/nangate45"
lib = kit/"lib/NangateOpenCellLibrary_typical.lib"
root = Path(sys.argv[1]).resolve()
root.mkdir(parents=True, exist_ok=True)
name = "dsce_sample_predict_direct"
src = (Path(__file__).resolve().parents[1]/"rtl/direct_leaves.sv").read_text()
base = src[src.index("module "+name):].split("endmodule")[0]+"endmodule\n"
wrapper = """
module fixture(input clk, input [447:0] x, output reg [31:0] y);
reg [447:0] q;
wire [31:0] p;
always @(posedge clk) begin q <= x; y <= p; end
""" + name+" u("+",".join(f"q[{32*i}+:32]" for i in range(14))+",p);\nendmodule\n"


def run(folder, label, *cmd):
    with (folder/(label+".log")).open("w") as log:
        subprocess.run(cmd, cwd=folder, stdout=log, stderr=subprocess.STDOUT, check=True)


# Prove the modular product for all 32-bit operands and shift controls.
proof = """module proof(input [31:0] x, q, output bad);
wire [31:0] div = q <= 16 ? 32'd1 << q : 1;
wire [31:0] product = x * div;
wire [31:0] shifted = x << (q <= 16 ? q[4:0] : 5'd0);
assign bad = product != shifted;
endmodule
"""
(root/"proof.v").write_text(proof)
run(root,"proof","yosys","-p","read_verilog proof.v; prep -top proof; sat -verify -prove bad 0")
rows = []
for shift in (False,True):
    rtl = base
    if shift:
        for arg in ("s32(residual0)", "(s32(residual0)+s32(residual1))"):
            assert rtl.count(arg+"*div") == 2
            rtl = rtl.replace(arg+"*div", f"({arg} <<< (qlevel <= 32'd16 ? qlevel[4:0] : 5'd0))")
    for fast in (False,True):
        cid = ("shift" if shift else "base")+("_fast" if fast else "")
        work = root/cid
        work.mkdir(exist_ok=True)
        (work/"test.sv").write_text(rtl+wrapper)
        run(work,"map","yosys","-p",f"""read_verilog -sv test.sv
synth -flatten -noabc -top fixture
dfflibmap -liberty {lib}
abc {'-script +strash;balance;rewrite;balance;map' if fast else ''} -liberty {lib} -D 4000
clean
tee -o area.json stat -json -liberty {lib}
write_verilog -simple-lhs -noattr -noexpr -nodec mapped.v""")
        net = work/"mapped.v"
        net.write_text(net.read_text().replace("wire signed ", "wire "))
        area = json.loads((work/"area.json").read_text())["design"]["area"]
        (work/"sta.tcl").write_text(f"""read_lef {kit}/lef/NangateOpenCellLibrary.tech.lef
read_lef {kit}/lef/NangateOpenCellLibrary.macro.mod.lef
read_liberty {lib}
read_verilog mapped.v
link_design fixture
create_clock -name core -period 10 [get_ports clk]
set_input_delay 2 -clock core [get_ports x*]
set_output_delay 2 -clock core [all_outputs]
set_load 20 [all_outputs]
source {scout}/recipes/timing.tcl
""")
        run(work,"sta",ppa/"bin/openroad","-exit","sta.tcl")
        log = (work/"sta.log").read_text()
        if "COUNTS 449 32 1 480" not in log or "TIMING_COMPLETE" not in log or "Warning:" in log or (work/"coverage.rpt").read_text().strip():
            raise ValueError(f"Check STA log and constraints for {cid}")
        metrics = dict(area_um2=round(area,3),reg_budget_ns=round(10-path_info(work/"reg.rpt")["slack_ns"],6),
                       setup_wns_ns=path_info(work/"max.rpt")["slack_ns"],
                       hold_wns_ns=path_info(work/"min.rpt")["slack_ns"])
        rows.append(dict(candidate_id=cid,stage="S2",domain="dsce_predict_fixture",
                         status="admitted" if min(metrics["setup_wns_ns"],metrics["hold_wns_ns"]) >= 0 else "risk",metrics=metrics))
        print(cid,metrics,flush=True)
selected = [item["candidate_id"] for item in frontier(rows,baseline="base")]
(root/"results.json").write_text(json.dumps(dict(candidates=rows,frontier=selected),indent=2)+"\n")
print(selected)
