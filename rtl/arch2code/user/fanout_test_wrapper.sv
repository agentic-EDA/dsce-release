import dsce_dsce_frame_package::*;
module fanout_test_wrapper(
    input logic clk, rst_n,
    input logic in_vld, output logic in_rdy, input logic [31:0] in_original,
    input logic [4:0] out_rdy, output logic [4:0] out_vld,
    output logic [4:0][31:0] out_original
);
    rdy_vld_if #(.data_t(pqr_result_st)) in();
    rdy_vld_if #(.data_t(pqr_result_st)) out0(), out1(), out2(), out3(), out4();
    assign in.vld = in_vld;
    assign in.data = '0;
    assign in.data.original = in_original;
    assign in_rdy = in.rdy;
    assign out0.rdy = out_rdy[0];
    assign out1.rdy = out_rdy[1];
    assign out2.rdy = out_rdy[2];
    assign out3.rdy = out_rdy[3];
    assign out4.rdy = out_rdy[4];
    assign out_vld = {out4.vld, out3.vld, out2.vld, out1.vld, out0.vld};
    assign out_original[0] = out0.data.original;
    assign out_original[1] = out1.data.original;
    assign out_original[2] = out2.data.original;
    assign out_original[3] = out3.data.original;
    assign out_original[4] = out4.data.original;
    dsce_pqr_c0_i0__fanout_result dut(
        .in(in), .out_0_pqr_result_if(out0), .out_1_pqr_result_if(out1),
        .out_2_pqr_result_if(out2), .out_3_pqr_result_if(out3),
        .out_4_pqr_result_if(out4), .clk(clk), .rst_n(rst_n));
endmodule
