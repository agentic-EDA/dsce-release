import dsce_dsce_frame_package::*;
// MODULE_LEVEL wrapper: dsce_mode_commit plus the same frozen elastic channel
// modules that dsce_dsce_frame instantiates on every mode_commit output
// (resp=2, line_write=4, left_recon=2, recon=16, commit=4).  The consumer-side
// ports are the channel outputs; the pin_* ports observe the mode_commit side
// of the same channels.  No DUT logic is altered.
module mode_commit_tb_wrapper(
    input logic clk, rst_n,
    input logic pqr_vld, output logic pqr_rdy, input pqr_result_st pqr_data,
    input logic cmd_vld, output logic cmd_rdy, input module_command_st cmd_data,
    // Consumer side of the elastic channels (TB drives *_rdy, reads *_vld/*_data).
    output logic commit_vld, input logic commit_rdy, output mode_commit_st commit_data,
    output logic recon_vld, input logic recon_rdy, output recon_sample_st recon_data,
    output logic line_write_vld, input logic line_write_rdy, output line_write_st line_write_data,
    output logic left_recon_vld, input logic left_recon_rdy, output left_recon_st left_recon_data,
    output logic resp_vld, input logic resp_rdy, output module_response_st resp_data,
    // mode_commit pin boundary (channel input side); observation only.
    output logic pin_commit_vld, output logic pin_commit_rdy, output mode_commit_st pin_commit_data,
    output logic pin_recon_vld, output logic pin_recon_rdy, output recon_sample_st pin_recon_data,
    output logic pin_line_write_vld, output logic pin_line_write_rdy, output line_write_st pin_line_write_data,
    output logic pin_left_recon_vld, output logic pin_left_recon_rdy, output left_recon_st pin_left_recon_data,
    output logic pin_resp_vld, output logic pin_resp_rdy, output module_response_st pin_resp_data,
    output logic [3:0] dbg_state,
    output logic dbg_resp_pending
);
    rdy_vld_if #(.data_t(pqr_result_st)) pqr_result();
    rdy_vld_if #(.data_t(module_command_st)) cmd();
    rdy_vld_if #(.data_t(mode_commit_st)) commit();
    rdy_vld_if #(.data_t(recon_sample_st)) recon();
    rdy_vld_if #(.data_t(line_write_st)) line_write();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon();
    rdy_vld_if #(.data_t(module_response_st)) resp();
    rdy_vld_if #(.data_t(mode_commit_st)) commit_ch();
    rdy_vld_if #(.data_t(recon_sample_st)) recon_ch();
    rdy_vld_if #(.data_t(line_write_st)) line_write_ch();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon_ch();
    rdy_vld_if #(.data_t(module_response_st)) resp_ch();

    always_comb begin
        pqr_result.vld = pqr_vld;
        pqr_result.data = pqr_data;
        pqr_rdy = pqr_result.rdy;
        cmd.vld = cmd_vld;
        cmd.data = cmd_data;
        cmd_rdy = cmd.rdy;
        dbg_state = dut.mc_state;
        dbg_resp_pending = dut.mc_response_pending;
    end

    dsce_mode_commit dut(
        .pqr_result(pqr_result), .commit(commit), .recon(recon),
        .line_write(line_write), .left_recon(left_recon), .cmd(cmd), .resp(resp),
        .clk(clk), .rst_n(rst_n));

    // Frozen channel instances: identical module types and CHANNEL_DEPTH values
    // to dsce_dsce_frame (resp_5 / channel_011..014 and the c1_i0 copies).
    dsce_delay_mode_commit #(.CHANNEL_DEPTH(4)) u_commit_ch (
        .in(commit), .out(commit_ch), .clk(clk), .rst_n(rst_n));
    dsce_delay_recon_sample #(.CHANNEL_DEPTH(16)) u_recon_ch (
        .in(recon), .out(recon_ch), .clk(clk), .rst_n(rst_n));
    dsce_delay_line_write #(.CHANNEL_DEPTH(4)) u_line_write_ch (
        .in(line_write), .out(line_write_ch), .clk(clk), .rst_n(rst_n));
    dsce_delay_left_recon #(.CHANNEL_DEPTH(2)) u_left_recon_ch (
        .in(left_recon), .out(left_recon_ch), .clk(clk), .rst_n(rst_n));
    dsce_delay_module_response #(.CHANNEL_DEPTH(2)) u_resp_ch (
        .in(resp), .out(resp_ch), .clk(clk), .rst_n(rst_n));

    always_comb begin
        pin_commit_vld = commit.vld;
        pin_commit_rdy = commit.rdy;
        pin_commit_data = commit.data;
        pin_recon_vld = recon.vld;
        pin_recon_rdy = recon.rdy;
        pin_recon_data = recon.data;
        pin_line_write_vld = line_write.vld;
        pin_line_write_rdy = line_write.rdy;
        pin_line_write_data = line_write.data;
        pin_left_recon_vld = left_recon.vld;
        pin_left_recon_rdy = left_recon.rdy;
        pin_left_recon_data = left_recon.data;
        pin_resp_vld = resp.vld;
        pin_resp_rdy = resp.rdy;
        pin_resp_data = resp.data;
        commit_vld = commit_ch.vld;
        commit_ch.rdy = commit_rdy;
        commit_data = commit_ch.data;
        recon_vld = recon_ch.vld;
        recon_ch.rdy = recon_rdy;
        recon_data = recon_ch.data;
        line_write_vld = line_write_ch.vld;
        line_write_ch.rdy = line_write_rdy;
        line_write_data = line_write_ch.data;
        left_recon_vld = left_recon_ch.vld;
        left_recon_ch.rdy = left_recon_rdy;
        left_recon_data = left_recon_ch.data;
        resp_vld = resp_ch.vld;
        resp_ch.rdy = resp_rdy;
        resp_data = resp_ch.data;
    end
endmodule
