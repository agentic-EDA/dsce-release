module stream_delay_test_unit #(
    parameter int CHANNEL_DEPTH = 2
)(
    rdy_vld_if.dst in,
    rdy_vld_if.src out,
    input logic clk, rst_n
);
    `include "stream_delay_impl.svh"
endmodule

module stream_delay_test_wrapper #(
    parameter int CHANNEL_DEPTH = 2
)(
    input logic clk, rst_n,
    input logic in_vld, output logic in_rdy, input logic [31:0] in_data,
    output logic out_vld, input logic out_rdy, output logic [31:0] out_data
);
    rdy_vld_if #(.data_t(logic [31:0])) in();
    rdy_vld_if #(.data_t(logic [31:0])) out();
    assign in.vld = in_vld;
    assign in.data = in_data;
    assign in_rdy = in.rdy;
    assign out_vld = out.vld;
    assign out_data = out.data;
    assign out.rdy = out_rdy;
    stream_delay_test_unit #(.CHANNEL_DEPTH(CHANNEL_DEPTH)) dut(
        .in(in), .out(out), .clk(clk), .rst_n(rst_n));
endmodule
