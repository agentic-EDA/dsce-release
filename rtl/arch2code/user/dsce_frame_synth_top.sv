// Synthesis-only top.  Yosys/slang requires a top-level module without
// SystemVerilog interface ports, so this wrapper instantiates the six
// external rdy_vld interfaces and exposes them as plain logic ports.
// Simulation and differential checking keep using dsce_frame_tb_wrapper.sv;
// this file contains no behavior and is never part of the Verilator build.
import dsce_dsce_frame_package::*;

module dsce_frame_synth_top #(
    parameter int unsigned STALL_MODULUS = 32'h0000_0000,
    parameter int unsigned STALL_SEED = 32'h0000_0000
)(
    input  logic clk,
    input  logic rst_n,
    input  logic pixel_in_vld,
    input  logic [$bits(pixel_sample_st)-1:0] pixel_in_data,
    output logic pixel_in_rdy,
    input  logic config_write_vld,
    input  logic [$bits(config_word_st)-1:0] config_write_data,
    output logic config_write_rdy,
    output logic dsc_out_vld,
    output logic [$bits(chunk_st)-1:0] dsc_out_data,
    input  logic dsc_out_rdy,
    output logic frame_status_vld,
    output logic [$bits(status_st)-1:0] frame_status_data,
    input  logic frame_status_rdy,
    output logic slice_status_c0_vld,
    output logic [$bits(status_st)-1:0] slice_status_c0_data,
    input  logic slice_status_c0_rdy,
    output logic slice_status_c1_vld,
    output logic [$bits(status_st)-1:0] slice_status_c1_data,
    input  logic slice_status_c1_rdy
);

rdy_vld_if #(.data_t(pixel_sample_st)) pixel_in();
rdy_vld_if #(.data_t(config_word_st)) config_write();
rdy_vld_if #(.data_t(chunk_st)) dsc_out();
rdy_vld_if #(.data_t(status_st)) frame_status();
rdy_vld_if #(.data_t(status_st)) slice_status_c0();
rdy_vld_if #(.data_t(status_st)) slice_status_c1();

assign pixel_in.vld = pixel_in_vld;
assign pixel_in.data = pixel_in_data;
assign pixel_in_rdy = pixel_in.rdy;
assign config_write.vld = config_write_vld;
assign config_write.data = config_write_data;
assign config_write_rdy = config_write.rdy;
assign dsc_out_vld = dsc_out.vld;
assign dsc_out_data = dsc_out.data;
assign dsc_out.rdy = dsc_out_rdy;
assign frame_status_vld = frame_status.vld;
assign frame_status_data = frame_status.data;
assign frame_status.rdy = frame_status_rdy;
assign slice_status_c0_vld = slice_status_c0.vld;
assign slice_status_c0_data = slice_status_c0.data;
assign slice_status_c0.rdy = slice_status_c0_rdy;
assign slice_status_c1_vld = slice_status_c1.vld;
assign slice_status_c1_data = slice_status_c1.data;
assign slice_status_c1.rdy = slice_status_c1_rdy;

dsce_dsce_frame #(.STALL_MODULUS(STALL_MODULUS), .STALL_SEED(STALL_SEED)) dut(
    .pixel_in(pixel_in), .config_write(config_write), .dsc_out(dsc_out),
    .frame_status(frame_status), .slice_status_c0(slice_status_c0),
    .slice_status_c1(slice_status_c1), .clk(clk), .rst_n(rst_n));

endmodule
