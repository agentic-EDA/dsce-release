"""Inject deterministic stalls before selected command, result and response FIFOs."""
from pathlib import Path
import sys

src = Path(sys.argv[1]).read_text()
for core in range(2):
    ports = [(f"cmd_{name}_{core}", "module_command_st", core*5+lane)
             for lane, name in enumerate(("flatness", "mode_commit", "entropy0", "entropy1", "entropy2"))]
    if "--results" in sys.argv[3:]:
        ports.append((f"result_{core}", "pqr_result_st", 10+core))
    if "--feedback" in sys.argv[3:]:
        ports.extend((f"cmd_{name}_{core}", "module_command_st", 12+2*core+lane)
                     for lane, name in enumerate(("ich", "rate_control")))
        ports.extend((f"resp_{4+13*core+lane}__channel", "module_response_st", 7-3*core-lane)
                     for lane in range(3))
    for port, payload, bit in ports:
        gate = port + "_gate"
        before = f".in ({port}),"
        assert src.count(before) == 1
        src = src.replace(before, f".in ({gate}),")
        decl = f"rdy_vld_if #(.data_t({payload})) {port}();"
        assert src.count(decl) == 1
        src = src.replace(decl, decl + f"""
    rdy_vld_if #(.data_t({payload})) {gate}();
    logic hold_{port};
    wire allow_{port} = hold_{port} || stall_bits[{bit}];
    assign {gate}.vld = {port}.vld && allow_{port};
    assign {port}.rdy = {gate}.rdy && allow_{port};
    assign {gate}.data = {port}.data;
    always_ff @(posedge clk)
        hold_{port} <= rst_n && {gate}.vld && !{gate}.rdy;
    assert property (@(posedge clk) disable iff (!rst_n)
        {port}.vld && !{port}.rdy |=> {port}.vld && $stable({port}.data));
""")
src = src.replace("    // Interface Instances,", """
    logic [15:0] stall_bits;
    always_ff @(posedge clk)
        if (!rst_n) stall_bits <= 16'h27b5;
        else stall_bits <= {stall_bits[14:0], ^(stall_bits & 16'hb400)};
    // Interface Instances,""", 1)
Path(sys.argv[2]).write_text(src)
