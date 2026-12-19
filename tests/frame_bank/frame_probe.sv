import dsce_dsce_frame_package::*;
module frame_probe(
    input logic clk, rst_n, ready,
    input logic [1:0] push, meta, done,
    input chunk_st a, b,
    input chunk_metadata_st ma, mb,
    input status_st sa, sb,
    output chunk_st result,
    output logic valid, finished, chunks_ready,
    output logic [7:0] error
);
    rdy_vld_if #(chunk_st) ca(), cb(), dout();
    rdy_vld_if #(chunk_metadata_st) m0(), m1();
    rdy_vld_if #(status_st) s0(), s1(), status();
    rdy_vld_if #(config_word_st) cfg();
    assign cfg.vld = 0;
    assign cfg.data = '0;
    assign ca.data = a;
    assign cb.data = b;
    assign m0.data = ma;
    assign m1.data = mb;
    assign s0.data = sa;
    assign s1.data = sb;
    assign chunks_ready = ca.rdy && cb.rdy;
    assign ca.vld = push[0];
    assign cb.vld = push[1];
    assign m0.vld = meta[0];
    assign m1.vld = meta[1];
    assign s0.vld = done[0];
    assign s1.vld = done[1];
    assign dout.rdy = ready;
    assign result = dout.data;
    assign valid = dout.vld;
    assign status.rdy = 1;
    assign finished = status.vld;
    assign error = status.data.error;
    dsce_frame_output dut(.clk, .rst_n, .chunk_c0(ca), .chunk_c1(cb),
        .metadata_c0(m0), .metadata_c1(m1), .status_c0(s0), .status_c1(s1),
        .task_port(cfg), .dsc_out(dout), .status);
endmodule
