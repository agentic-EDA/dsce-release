"""Prove the packed RGB lifting step from the implementation for all RGB888 words."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "rtl/arch2code/user/pixel_frontend_impl.svh").read_text()
body = source.split("function automatic logic [31:0] pf_flat_word", 1)[1].split("endfunction", 1)[0]
arithmetic = body[body.index("    rb ="):].replace("return ", "got = ")
design = """
module proof(input [23:0] pixel, output mismatch);
wire [7:0] r=pixel[7:0], g=pixel[15:8], b=pixel[23:16];
wire signed [31:0] co_ref = $signed({1'b0,r}) - $signed({1'b0,b});
wire signed [31:0] temp = $signed({1'b0,b}) + (co_ref >>> 1);
wire signed [31:0] cg_ref = $signed({1'b0,g}) - temp;
wire signed [31:0] y_ref = temp + (cg_ref >>> 1);
wire [31:0] co_bias=co_ref+256, cg_bias=cg_ref+256;
wire [2:0][7:0] rgb=pixel;
logic [8:0] rb,gy,co,cg;
logic [31:0] got;
always_comb begin
""" + arithmetic + """
end
assign mismatch = got != {5'b0,cg_bias[8:0],co_bias[8:0],y_ref[8:0]};
endmodule
"""
with tempfile.TemporaryDirectory() as tmp:
    Path(tmp, "proof.sv").write_text(design)
    subprocess.run(["yosys", "-Q", "-p", "read_verilog -sv proof.sv; prep -top proof; "
                    "sat -verify -prove mismatch 0"], check=True, cwd=tmp)
