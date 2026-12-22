"""Extract mode configuration writes and prove the final register values."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2] / "rtl/arch2code/user"
ctrl = (root / "slice_ctrl_impl.svh").read_text()
mode = (root / "mode_commit_impl.svh").read_text()
calls = re.findall(r"issue_command\(SC_TARGET_MODE, (10|11|5), SC_MODE_\w+, (.*?)\);", ctrl)
assert [op for op, _ in calls] == ["10", "10", "11", "5"]


def writes(op, args, pack):
    text = mode.split("case (cmd.data.opcode)")[-1].split("8'd"+op+": begin")[1]
    text = text.split("mc_response_pending")[0]
    if not pack:
        text = text.split("`ifdef DSCE_MODE_PACK")[0]
    text = text.replace("`ifdef DSCE_MODE_PACK", "").replace("`endif", "")
    for i, value in enumerate(args.split(", ")):
        text = text.replace("cmd.data.arg"+str(i), value)
    return text.replace("<=", "=")


def block(name, commands, pack):
    body = "".join(writes(op, args, pack) for op, args in commands)
    return f"""
always @* begin : {name}_config
    integer mc_i, mc_vpos, mc_group_orig_is_flat;
    integer mc_group_predicted [0:3];
    {body}
    {name} = {{mc_vpos, mc_group_orig_is_flat, mc_group_predicted[3],
               mc_group_predicted[2], mc_group_predicted[1], mc_group_predicted[0]}};
end
"""


sv = """module check(input [31:0] very_flat, vpos, packed_predicted, output mismatch);
reg [191:0] old_regs, new_regs;
""" + block("old_regs", calls[1:], False) + block("new_regs", calls[:1], True) + """
assign mismatch = old_regs != new_regs;
endmodule
"""
with tempfile.TemporaryDirectory() as tmp:
    Path(tmp, "check.sv").write_text(sv)
    subprocess.run(["yosys", "-q", "-p",
                    "read_verilog -sv check.sv; prep -top check; sat -verify -prove mismatch 0"],
                   cwd=tmp, check=True)
print("PASS packed mode writes for every 96-bit input")
