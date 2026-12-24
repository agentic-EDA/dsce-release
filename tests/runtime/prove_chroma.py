"""Prove the group address, bit update and read lane in the actual packing logic."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parents[2] / "rtl/arch2code/user/line_store_rows.svh"
rtl = source.read_text()
body = rtl[rtl.index("wire [16:0] product"):rtl.index("always_ff", rtl.index("wire [5:0] high_next"))]
body = (body.replace("write.data.component", "channel").replace("write.data.sample[8]", "value")
        .replace("request.tag[0]", "previous").replace("logic [5:0] high_build;", "")
        .replace("logic [1:0] returned_lane;", "wire [1:0] returned_lane = lane;"))
read = next(line for line in rtl.splitlines() if line.startswith("wire [2:0] high_sample"))
design = """
module proof(input [8:0] high_col, input current_page, previous, store, value,
             input [1:0] channel, input [5:0] high_build, input [5:0] high_data,
             output mismatch);
""" + body + read + """
wire [6:0] group_ref = high_col / 3;
wire [1:0] lane_ref = high_col % 3;
wire [7:0] addr_ref = {store ? current_page : current_page ^ previous, group_ref};
wire [2:0] bit_ref = 2*lane_ref + channel - 1;
reg [5:0] next_ref;
always @* begin
    next_ref = high_build;
    next_ref[bit_ref] = value;
end
wire [2:0] read_ref = {high_data[2*lane_ref+1],high_data[2*lane_ref],1'b0};
assign mismatch = high_col < 320 && (
    high_addr != addr_ref || lane != lane_ref || high_sample != read_ref ||
    (store && channel == 0 && high_wr) ||
    (store && (channel == 1 || channel == 2) && (!high_wr || high_next != next_ref)));
endmodule
"""
with tempfile.TemporaryDirectory() as tmp:
    Path(tmp, "proof.sv").write_text(design)
    subprocess.run(["yosys", "-Q", "-p", "read_verilog -sv proof.sv; prep -top proof; "
                    "sat -verify -prove mismatch 0 -show-inputs"], check=True, cwd=tmp)
