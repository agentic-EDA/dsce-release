import dsce_dsce_frame_package::*;
// MODULE_LEVEL wrapper: dsce_ich plus the same frozen elastic channel modules
// that dsce_dsce_frame instantiates on ich_c0_i0 (commit=channel_011 depth 4,
// line_req=channel_019, line_resp=channel_020, orig_req=channel_025,
// orig_resp=channel_026, cmd=channel_048, resp=channel_049, all depth 2).
// The TB drives the producer side of the four channels in front of the DUT and
// the consumer side of the three channels behind it; the pin_* ports observe the
// ICH side of the same channels.  No DUT logic is altered.
module ich_tb_wrapper(
    input logic clk, rst_n,
    // Producer side of the channels in front of the DUT.
    input logic commit_vld, output logic commit_rdy, input mode_commit_st commit_data,
    input logic line_resp_vld, output logic line_resp_rdy, input line_read_resp_st line_resp_data,
    input logic orig_resp_vld, output logic orig_resp_rdy, input line_read_resp_st orig_resp_data,
    input logic cmd_vld, output logic cmd_rdy, input module_command_st cmd_data,
    // Consumer side of the channels behind the DUT.
    output logic line_req_vld, input logic line_req_rdy, output line_read_req_st line_req_data,
    output logic orig_req_vld, input logic orig_req_rdy, output line_read_req_st orig_req_data,
    output logic resp_vld, input logic resp_rdy, output module_response_st resp_data,
    // ICH pin boundary (channel side); observation only.
    output logic pin_commit_vld, output logic pin_commit_rdy, output mode_commit_st pin_commit_data,
    output logic pin_line_req_vld, output logic pin_line_req_rdy, output line_read_req_st pin_line_req_data,
    output logic pin_line_resp_vld, output logic pin_line_resp_rdy, output line_read_resp_st pin_line_resp_data,
    output logic pin_orig_req_vld, output logic pin_orig_req_rdy, output line_read_req_st pin_orig_req_data,
    output logic pin_orig_resp_vld, output logic pin_orig_resp_rdy, output line_read_resp_st pin_orig_resp_data,
    output logic pin_cmd_vld, output logic pin_cmd_rdy, output module_command_st pin_cmd_data,
    output logic pin_resp_vld, output logic pin_resp_rdy, output module_response_st pin_resp_data,
    output logic [2:0] dbg_state,
    output logic [2:0] dbg_phase_saved,
    output logic [7:0] dbg_component,
    output logic [15:0] dbg_read_index,
    output logic dbg_awaiting,
    output logic dbg_resp_pending
);
    // *_ext is the TB-facing side of a channel, the plain name is the ICH side.
    rdy_vld_if #(.data_t(mode_commit_st)) commit_ext();
    rdy_vld_if #(.data_t(mode_commit_st)) commit();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_ext();
    rdy_vld_if #(.data_t(line_read_resp_st)) line_resp_ext();
    rdy_vld_if #(.data_t(line_read_resp_st)) line_resp();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_ext();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_ext();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp();
    rdy_vld_if #(.data_t(module_command_st)) cmd_ext();
    rdy_vld_if #(.data_t(module_command_st)) cmd();
    rdy_vld_if #(.data_t(module_response_st)) resp();
    rdy_vld_if #(.data_t(module_response_st)) resp_ext();

    always_comb begin
        commit_ext.vld = commit_vld;
        commit_ext.data = commit_data;
        commit_rdy = commit_ext.rdy;
        line_resp_ext.vld = line_resp_vld;
        line_resp_ext.data = line_resp_data;
        line_resp_rdy = line_resp_ext.rdy;
        orig_resp_ext.vld = orig_resp_vld;
        orig_resp_ext.data = orig_resp_data;
        orig_resp_rdy = orig_resp_ext.rdy;
        cmd_ext.vld = cmd_vld;
        cmd_ext.data = cmd_data;
        cmd_rdy = cmd_ext.rdy;
        dbg_state = dut.ich_state;
        dbg_phase_saved = dut.ich_phase_saved;
        dbg_component = dut.ich_component[7:0];
        dbg_read_index = dut.ich_read_index[15:0];
        dbg_awaiting = dut.ich_awaiting;
        dbg_resp_pending = dut.ich_response_pending;
    end

    // Frozen channel instances: identical module types and CHANNEL_DEPTH values
    // to dsce_dsce_frame (channel_011/019/020/025/026/048/049).
    dsce_delay_mode_commit #(.CHANNEL_DEPTH(4)) u_commit_ch (
        .in(commit_ext), .out(commit), .clk(clk), .rst_n(rst_n));
    dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) u_line_resp_ch (
        .in(line_resp_ext), .out(line_resp), .clk(clk), .rst_n(rst_n));
    dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) u_orig_resp_ch (
        .in(orig_resp_ext), .out(orig_resp), .clk(clk), .rst_n(rst_n));
    dsce_delay_module_command #(.CHANNEL_DEPTH(2)) u_cmd_ch (
        .in(cmd_ext), .out(cmd), .clk(clk), .rst_n(rst_n));

    dsce_ich dut(
        .commit(commit), .line_req(line_req), .line_resp(line_resp),
        .orig_req(orig_req), .orig_resp(orig_resp), .cmd(cmd), .resp(resp),
        .clk(clk), .rst_n(rst_n));

    dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) u_line_req_ch (
        .in(line_req), .out(line_req_ext), .clk(clk), .rst_n(rst_n));
    dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) u_orig_req_ch (
        .in(orig_req), .out(orig_req_ext), .clk(clk), .rst_n(rst_n));
    dsce_delay_module_response #(.CHANNEL_DEPTH(2)) u_resp_ch (
        .in(resp), .out(resp_ext), .clk(clk), .rst_n(rst_n));

    always_comb begin
        pin_commit_vld = commit.vld;
        pin_commit_rdy = commit.rdy;
        pin_commit_data = commit.data;
        pin_line_req_vld = line_req.vld;
        pin_line_req_rdy = line_req.rdy;
        pin_line_req_data = line_req.data;
        pin_line_resp_vld = line_resp.vld;
        pin_line_resp_rdy = line_resp.rdy;
        pin_line_resp_data = line_resp.data;
        pin_orig_req_vld = orig_req.vld;
        pin_orig_req_rdy = orig_req.rdy;
        pin_orig_req_data = orig_req.data;
        pin_orig_resp_vld = orig_resp.vld;
        pin_orig_resp_rdy = orig_resp.rdy;
        pin_orig_resp_data = orig_resp.data;
        pin_cmd_vld = cmd.vld;
        pin_cmd_rdy = cmd.rdy;
        pin_cmd_data = cmd.data;
        pin_resp_vld = resp.vld;
        pin_resp_rdy = resp.rdy;
        pin_resp_data = resp.data;
        line_req_vld = line_req_ext.vld;
        line_req_ext.rdy = line_req_rdy;
        line_req_data = line_req_ext.data;
        orig_req_vld = orig_req_ext.vld;
        orig_req_ext.rdy = orig_req_rdy;
        orig_req_data = orig_req_ext.data;
        resp_vld = resp_ext.vld;
        resp_ext.rdy = resp_rdy;
        resp_data = resp_ext.data;
    end
endmodule
