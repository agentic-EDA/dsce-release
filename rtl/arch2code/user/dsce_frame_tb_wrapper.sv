/* verilator lint_off IMPORTSTAR */
// Testbench-only unit-scope imports of the frozen packages.
import dsce_dsce_frame_package::*;
import dsce_case_config_pkg::*;
/* verilator lint_on IMPORTSTAR */

/* verilator lint_off UNUSEDSIGNAL */
// The debug_* observability ports are consumed by the C++ harness, which the
// lint-only elaboration cannot see.

module dsce_frame_tb_wrapper #(
    parameter int STALL_MODULUS = 0,
    parameter int STALL_SEED = 0
)(
    input logic clk, rst_n,
    input logic pixel_vld, output logic pixel_rdy,
    input logic [15:0] pixel_slice, pixel_x, pixel_y,
    input logic [7:0] pixel_component, input logic [15:0] pixel_sample,
    input logic config_vld, output logic config_rdy,
    input logic [7:0] config_id, config_field, input logic [31:0] config_data,
    output logic dsc_vld, input logic dsc_rdy,
    output logic [15:0] dsc_slice, dsc_band, dsc_x, dsc_y,
    output logic [63:0] dsc_data, output logic [7:0] dsc_byte_enable, dsc_last,
    output logic status_vld, input logic status_rdy,
    output logic [15:0] status_slice, output logic [7:0] status_done, status_error,
    output logic [31:0] status_post_mux_bits,
    input logic trace_core, input logic [3:0] trace_target,
    output logic trace_cmd_vld, trace_cmd_rdy,
    output logic [15:0] trace_cmd_slice, trace_cmd_group,
    output logic [7:0] trace_cmd_opcode, output logic [31:0] trace_cmd_arg0,
    output logic [31:0] trace_cmd_arg1, trace_cmd_arg2, trace_cmd_arg3,
    output logic trace_resp_vld, trace_resp_rdy,
    output logic [15:0] trace_resp_slice, trace_resp_group,
    output logic [7:0] trace_resp_opcode, trace_resp_status,
    output logic [31:0] trace_resp_value0, trace_resp_value1, trace_resp_value2,
    output logic trace_pqr_req_vld, trace_pqr_req_rdy,
    output logic [15:0] trace_pqr_req_slice, trace_pqr_req_hpos, trace_pqr_req_vpos,
    output logic [7:0] trace_pqr_req_sample, trace_pqr_req_unit, trace_pqr_req_qp,
    output logic [7:0] trace_pqr_req_qlevel, trace_pqr_req_depth,
    output logic trace_pqr_result_vld, trace_pqr_result_rdy,
    output logic [15:0] trace_pqr_result_slice, trace_pqr_result_hpos, trace_pqr_result_vpos,
    output logic [7:0] trace_pqr_result_sample, trace_pqr_result_unit, trace_pqr_result_qp,
    output logic [31:0] trace_pqr_result_normal_residual, trace_pqr_result_midpoint_residual,
    output logic [31:0] trace_pqr_result_normal_recon, trace_pqr_result_midpoint_recon,
    output logic [31:0] trace_pqr_result_original,
    output logic trace_recon_vld, trace_recon_rdy,
    output logic [15:0] trace_recon_slice, trace_recon_x, trace_recon_y,
    output logic [7:0] trace_recon_component, output logic [31:0] trace_recon_sample,
    output logic [31:0] debug_sc_stage, debug_sc_target, debug_sc_entropy_index,
    output logic [31:0] debug_sc_sample_index, debug_sc_command_pending,
    output logic [31:0] debug_sc_waiting, debug_sc_done,
    output logic [31:0] debug_ent_result_count, debug_ent_done_sent,
    output logic [31:0] debug_ent_response_pending, debug_ent_event_count,
    output logic [31:0] debug_ent_event_index, debug_flat_active,
    output logic [31:0] debug_flat_read_index, debug_flat_cpnt, debug_flat_awaiting,
    output logic [31:0] debug_mc_result_count, debug_mc_state,
    output logic [31:0] debug_mc_pqr_valid, debug_mc_pqr_ready,
    output logic [31:0] debug_fanout_input_valid, debug_fanout_input_ready,
    output logic [4:0] debug_fanout_output_ready, debug_fanout_output_valid,
    output logic [31:0] debug_ent1_result_count, debug_ent2_result_count,
    output logic [31:0] debug_ent3_result_count,
    output logic [31:0] debug_ich_active, debug_ich_phase, debug_ich_cpnt,
    output logic [31:0] debug_ich_read_index, debug_ich_awaiting,
    output logic [31:0] debug_ich_orig_req_valid, debug_ich_orig_req_ready,
    output logic [31:0] debug_ich_orig_resp_valid, debug_ich_response_pending,
    output logic [31:0] debug_ich_line_req_valid, debug_ich_line_req_ready,
    output logic [31:0] debug_ich_line_resp_valid, debug_ls_ich_pending,
    output logic [31:0] debug_ich_history0_c0, debug_ich_history1_c0,
    output logic [31:0] debug_ich_history2_c0, debug_ich_orig_c0_at8,
    output logic [31:0] debug_ich_curr_c0_at8, debug_ls_curr_c0_at5,
    output logic [31:0] debug_ls_curr_c0_at6, debug_ls_curr_c0_at7,
    output logic [31:0] debug_mc_base_index, debug_lw_valid, debug_lw_ready,
    output logic [15:0] debug_lw_address, output logic [31:0] debug_lw_sample,
    output logic [7:0] debug_lw_component,
    output logic [31:0] debug_mc_group_mid0, debug_mc_group_mid1,
    output logic [31:0] debug_mc_group_mid2, debug_mc_result_ich,
    output logic [31:0] debug_mc_result_midpoint0, debug_mc_result_write_count,
    output logic [31:0] debug_mc_committed_mid0, debug_mc_committed_mid1,
    output logic [31:0] debug_mc_committed_mid2,
    output logic [31:0] debug_mc_build_index, debug_mc_build_unit,
    output logic [31:0] debug_mc_build_sample,
    input logic [1:0] trace_ssp,
    output logic trace_syntax_vld, trace_syntax_rdy,
    output logic [15:0] trace_syntax_slice, trace_syntax_group,
    output logic [7:0] trace_syntax_ssp, trace_syntax_nbits,
    output logic [31:0] trace_syntax_data,
    input logic debug_recon_core,
    input logic [1:0] debug_recon_component,
    input logic [15:0] debug_recon_x, debug_recon_y,
    output logic [31:0] debug_recon_data, debug_recon_xstart, debug_recon_ystart,
    output logic trace_slice_status_vld, trace_slice_status_rdy,
    output logic [15:0] trace_slice_status_slice,
    output logic [7:0] trace_slice_status_error,
    output logic [31:0] debug_pf_received, debug_pf_is_prepared,
    output logic [31:0] debug_pf_orig_at29,
    output logic [31:0] debug_pf_raw_r_at24, debug_pf_raw_g_at24,
    output logic [31:0] debug_pf_raw_b_at24
);

    // Debug-only reconstruction addresses: the store dimensions are fixed by
    // the frozen case configuration.
    localparam int DBG_RECON_Y_BITS = $clog2(MODEL_SLICE_HEIGHT);
    localparam int DBG_RECON_X_BITS = $clog2((DSC_NATIVE_422 != 0) ? 2*MODEL_INTERNAL_WIDTH : MODEL_INTERNAL_WIDTH);

    rdy_vld_if #(.data_t(pixel_sample_st)) pixel_in();
    rdy_vld_if #(.data_t(config_word_st)) config_write();
    rdy_vld_if #(.data_t(chunk_st)) dsc_out();
    rdy_vld_if #(.data_t(status_st)) frame_status();
    // Per-core slice_ctrl status streams are frozen external outputs.  The
    // testbench environment is always ready; this matches the previous
    // user-RTL behavior (status consumed in the cycle it is produced) while
    // the generated depth-2 channel owns the actual handshake.
    rdy_vld_if #(.data_t(status_st)) slice_status_c0();
    rdy_vld_if #(.data_t(status_st)) slice_status_c1();
    module_command_st cmd_data;
    module_response_st resp_data;
    pqr_request_st pqr_req_data;
    pqr_result_st pqr_result_data;
    recon_sample_st recon_data;
    syntax_element_st syntax_data;

    dsce_dsce_frame #(.STALL_MODULUS(STALL_MODULUS), .STALL_SEED(STALL_SEED)) dut(
        .pixel_in(pixel_in), .config_write(config_write), .dsc_out(dsc_out),
        .frame_status(frame_status), .slice_status_c0(slice_status_c0),
        .slice_status_c1(slice_status_c1), .clk(clk), .rst_n(rst_n));

    assign slice_status_c0.rdy = 1'b1;
    assign slice_status_c1.rdy = 1'b1;

    /* verilator lint_off DEFPARAM */
    // Testbench-only format specialization; the generated module signature has
    // no case-config parameter, so the frozen case constant is applied here.
    defparam dut.pqr_c0_i0.PQR_NATIVE_420 = (DSC_NATIVE_420 != 0);
    defparam dut.pqr_c1_i0.PQR_NATIVE_420 = (DSC_NATIVE_420 != 0);
    /* verilator lint_on DEFPARAM */

    always_comb begin
        pixel_in.vld = pixel_vld;
        pixel_in.data = '0;
        pixel_in.data.slice_id = pixel_slice;
        pixel_in.data.x = pixel_x;
        pixel_in.data.y = pixel_y;
        pixel_in.data.component = pixel_component;
        pixel_in.data.sample = pixel_sample;
        pixel_rdy = pixel_in.rdy;
        config_write.vld = config_vld;
        config_write.data = '0;
        config_write.data.config_id = config_id;
        config_write.data.field_index = config_field;
        config_write.data.data = config_data;
        config_rdy = config_write.rdy;
        dsc_vld = dsc_out.vld;
        dsc_out.rdy = dsc_rdy;
        dsc_slice = dsc_out.data.slice_id;
        dsc_band = dsc_out.data.band;
        dsc_x = dsc_out.data.x;
        dsc_y = dsc_out.data.y;
        dsc_data = dsc_out.data.data;
        dsc_byte_enable = dsc_out.data.byte_enable;
        dsc_last = dsc_out.data.last;
        status_vld = frame_status.vld;
        frame_status.rdy = status_rdy;
        status_slice = frame_status.data.slice_id;
        status_done = frame_status.data.done;
        status_error = frame_status.data.error;
        status_post_mux_bits = frame_status.data.post_mux_bits;
    end

    always_comb begin
        trace_cmd_vld = 0;
        trace_cmd_rdy = 0;
        cmd_data = '0;
        case ({trace_core, trace_target})
          5'h00: begin trace_cmd_vld=dut.cmd_pixel_frontend_0.vld; trace_cmd_rdy=dut.cmd_pixel_frontend_0.rdy; cmd_data=dut.cmd_pixel_frontend_0.data; end
          5'h01: begin trace_cmd_vld=dut.cmd_line_store_0.vld; trace_cmd_rdy=dut.cmd_line_store_0.rdy; cmd_data=dut.cmd_line_store_0.data; end
          5'h02: begin trace_cmd_vld=dut.cmd_block_prediction_0.vld; trace_cmd_rdy=dut.cmd_block_prediction_0.rdy; cmd_data=dut.cmd_block_prediction_0.data; end
          5'h03: begin trace_cmd_vld=dut.cmd_flatness_0.vld; trace_cmd_rdy=dut.cmd_flatness_0.rdy; cmd_data=dut.cmd_flatness_0.data; end
          5'h04: begin trace_cmd_vld=dut.cmd_ich_0.vld; trace_cmd_rdy=dut.cmd_ich_0.rdy; cmd_data=dut.cmd_ich_0.data; end
          5'h05: begin trace_cmd_vld=dut.cmd_mode_commit_0.vld; trace_cmd_rdy=dut.cmd_mode_commit_0.rdy; cmd_data=dut.cmd_mode_commit_0.data; end
          5'h06: begin trace_cmd_vld=dut.cmd_rate_control_0.vld; trace_cmd_rdy=dut.cmd_rate_control_0.rdy; cmd_data=dut.cmd_rate_control_0.data; end
          5'h07: begin trace_cmd_vld=dut.cmd_substream_mux_0.vld; trace_cmd_rdy=dut.cmd_substream_mux_0.rdy; cmd_data=dut.cmd_substream_mux_0.data; end
          5'h08: begin trace_cmd_vld=dut.cmd_slice_output_0.vld; trace_cmd_rdy=dut.cmd_slice_output_0.rdy; cmd_data=dut.cmd_slice_output_0.data; end
          5'h09: begin trace_cmd_vld=dut.cmd_entropy0_0.vld; trace_cmd_rdy=dut.cmd_entropy0_0.rdy; cmd_data=dut.cmd_entropy0_0.data; end
          5'h0a: begin trace_cmd_vld=dut.cmd_entropy1_0.vld; trace_cmd_rdy=dut.cmd_entropy1_0.rdy; cmd_data=dut.cmd_entropy1_0.data; end
          5'h0b: begin trace_cmd_vld=dut.cmd_entropy2_0.vld; trace_cmd_rdy=dut.cmd_entropy2_0.rdy; cmd_data=dut.cmd_entropy2_0.data; end
          5'h0c: begin trace_cmd_vld=dut.cmd_entropy3_0.vld; trace_cmd_rdy=dut.cmd_entropy3_0.rdy; cmd_data=dut.cmd_entropy3_0.data; end
          5'h10: begin trace_cmd_vld=dut.cmd_pixel_frontend_1.vld; trace_cmd_rdy=dut.cmd_pixel_frontend_1.rdy; cmd_data=dut.cmd_pixel_frontend_1.data; end
          5'h11: begin trace_cmd_vld=dut.cmd_line_store_1.vld; trace_cmd_rdy=dut.cmd_line_store_1.rdy; cmd_data=dut.cmd_line_store_1.data; end
          5'h12: begin trace_cmd_vld=dut.cmd_block_prediction_1.vld; trace_cmd_rdy=dut.cmd_block_prediction_1.rdy; cmd_data=dut.cmd_block_prediction_1.data; end
          5'h13: begin trace_cmd_vld=dut.cmd_flatness_1.vld; trace_cmd_rdy=dut.cmd_flatness_1.rdy; cmd_data=dut.cmd_flatness_1.data; end
          5'h14: begin trace_cmd_vld=dut.cmd_ich_1.vld; trace_cmd_rdy=dut.cmd_ich_1.rdy; cmd_data=dut.cmd_ich_1.data; end
          5'h15: begin trace_cmd_vld=dut.cmd_mode_commit_1.vld; trace_cmd_rdy=dut.cmd_mode_commit_1.rdy; cmd_data=dut.cmd_mode_commit_1.data; end
          5'h16: begin trace_cmd_vld=dut.cmd_rate_control_1.vld; trace_cmd_rdy=dut.cmd_rate_control_1.rdy; cmd_data=dut.cmd_rate_control_1.data; end
          5'h17: begin trace_cmd_vld=dut.cmd_substream_mux_1.vld; trace_cmd_rdy=dut.cmd_substream_mux_1.rdy; cmd_data=dut.cmd_substream_mux_1.data; end
          5'h18: begin trace_cmd_vld=dut.cmd_slice_output_1.vld; trace_cmd_rdy=dut.cmd_slice_output_1.rdy; cmd_data=dut.cmd_slice_output_1.data; end
          5'h19: begin trace_cmd_vld=dut.cmd_entropy0_1.vld; trace_cmd_rdy=dut.cmd_entropy0_1.rdy; cmd_data=dut.cmd_entropy0_1.data; end
          5'h1a: begin trace_cmd_vld=dut.cmd_entropy1_1.vld; trace_cmd_rdy=dut.cmd_entropy1_1.rdy; cmd_data=dut.cmd_entropy1_1.data; end
          5'h1b: begin trace_cmd_vld=dut.cmd_entropy2_1.vld; trace_cmd_rdy=dut.cmd_entropy2_1.rdy; cmd_data=dut.cmd_entropy2_1.data; end
          5'h1c: begin trace_cmd_vld=dut.cmd_entropy3_1.vld; trace_cmd_rdy=dut.cmd_entropy3_1.rdy; cmd_data=dut.cmd_entropy3_1.data; end
          default: begin trace_cmd_vld=0; trace_cmd_rdy=0; cmd_data='0; end
        endcase
        trace_cmd_slice = cmd_data.slice_id;
        trace_cmd_group = cmd_data.group_id;
        trace_cmd_opcode = cmd_data.opcode;
        trace_cmd_arg0 = cmd_data.arg0;
        trace_cmd_arg1 = cmd_data.arg1;
        trace_cmd_arg2 = cmd_data.arg2;
        trace_cmd_arg3 = cmd_data.arg3;
    end

    always_comb begin
        trace_resp_vld = 0;
        trace_resp_rdy = 0;
        resp_data = '0;
        case ({trace_core, trace_target})
          5'h00: begin trace_resp_vld=dut.resp_0.vld; trace_resp_rdy=dut.resp_0.rdy; resp_data=dut.resp_0.data; end
          5'h01: begin trace_resp_vld=dut.resp_1.vld; trace_resp_rdy=dut.resp_1.rdy; resp_data=dut.resp_1.data; end
          5'h02: begin trace_resp_vld=dut.resp_2.vld; trace_resp_rdy=dut.resp_2.rdy; resp_data=dut.resp_2.data; end
          5'h03: begin trace_resp_vld=dut.resp_3.vld; trace_resp_rdy=dut.resp_3.rdy; resp_data=dut.resp_3.data; end
          5'h04: begin trace_resp_vld=dut.resp_4.vld; trace_resp_rdy=dut.resp_4.rdy; resp_data=dut.resp_4.data; end
          5'h05: begin trace_resp_vld=dut.resp_5.vld; trace_resp_rdy=dut.resp_5.rdy; resp_data=dut.resp_5.data; end
          5'h06: begin trace_resp_vld=dut.resp_6.vld; trace_resp_rdy=dut.resp_6.rdy; resp_data=dut.resp_6.data; end
          5'h07: begin trace_resp_vld=dut.resp_7.vld; trace_resp_rdy=dut.resp_7.rdy; resp_data=dut.resp_7.data; end
          5'h08: begin trace_resp_vld=dut.resp_8.vld; trace_resp_rdy=dut.resp_8.rdy; resp_data=dut.resp_8.data; end
          5'h09: begin trace_resp_vld=dut.resp_9.vld; trace_resp_rdy=dut.resp_9.rdy; resp_data=dut.resp_9.data; end
          5'h0a: begin trace_resp_vld=dut.resp_10.vld; trace_resp_rdy=dut.resp_10.rdy; resp_data=dut.resp_10.data; end
          5'h0b: begin trace_resp_vld=dut.resp_11.vld; trace_resp_rdy=dut.resp_11.rdy; resp_data=dut.resp_11.data; end
          5'h0c: begin trace_resp_vld=dut.resp_12.vld; trace_resp_rdy=dut.resp_12.rdy; resp_data=dut.resp_12.data; end
          5'h10: begin trace_resp_vld=dut.resp_13.vld; trace_resp_rdy=dut.resp_13.rdy; resp_data=dut.resp_13.data; end
          5'h11: begin trace_resp_vld=dut.resp_14.vld; trace_resp_rdy=dut.resp_14.rdy; resp_data=dut.resp_14.data; end
          5'h12: begin trace_resp_vld=dut.resp_15.vld; trace_resp_rdy=dut.resp_15.rdy; resp_data=dut.resp_15.data; end
          5'h13: begin trace_resp_vld=dut.resp_16.vld; trace_resp_rdy=dut.resp_16.rdy; resp_data=dut.resp_16.data; end
          5'h14: begin trace_resp_vld=dut.resp_17.vld; trace_resp_rdy=dut.resp_17.rdy; resp_data=dut.resp_17.data; end
          5'h15: begin trace_resp_vld=dut.resp_18.vld; trace_resp_rdy=dut.resp_18.rdy; resp_data=dut.resp_18.data; end
          5'h16: begin trace_resp_vld=dut.resp_19.vld; trace_resp_rdy=dut.resp_19.rdy; resp_data=dut.resp_19.data; end
          5'h17: begin trace_resp_vld=dut.resp_20.vld; trace_resp_rdy=dut.resp_20.rdy; resp_data=dut.resp_20.data; end
          5'h18: begin trace_resp_vld=dut.resp_21.vld; trace_resp_rdy=dut.resp_21.rdy; resp_data=dut.resp_21.data; end
          5'h19: begin trace_resp_vld=dut.resp_22.vld; trace_resp_rdy=dut.resp_22.rdy; resp_data=dut.resp_22.data; end
          5'h1a: begin trace_resp_vld=dut.resp_23.vld; trace_resp_rdy=dut.resp_23.rdy; resp_data=dut.resp_23.data; end
          5'h1b: begin trace_resp_vld=dut.resp_24.vld; trace_resp_rdy=dut.resp_24.rdy; resp_data=dut.resp_24.data; end
          5'h1c: begin trace_resp_vld=dut.resp_25.vld; trace_resp_rdy=dut.resp_25.rdy; resp_data=dut.resp_25.data; end
          default: begin trace_resp_vld=0; trace_resp_rdy=0; resp_data='0; end
        endcase
        trace_resp_slice = resp_data.slice_id;
        trace_resp_group = resp_data.group_id;
        trace_resp_opcode = resp_data.opcode;
        trace_resp_status = resp_data.status;
        trace_resp_value0 = resp_data.value0;
        trace_resp_value1 = resp_data.value1;
        trace_resp_value2 = resp_data.value2;
    end

    always_comb begin
        if (trace_core) begin
            trace_pqr_req_vld = dut.pqr_request_1.vld;
            trace_pqr_req_rdy = dut.pqr_request_1.rdy;
            pqr_req_data = dut.pqr_request_1.data;
            trace_pqr_result_vld = dut.result_1.vld;
            trace_pqr_result_rdy = dut.result_1.rdy;
            pqr_result_data = dut.result_1.data;
            trace_recon_vld = dut.recon_1.vld;
            trace_recon_rdy = dut.recon_1.rdy;
            recon_data = dut.recon_1.data;
            debug_recon_data = dut.slice_output_c1_i0.slice_recon_store[debug_recon_component]
                               [DBG_RECON_Y_BITS'(debug_recon_y)][DBG_RECON_X_BITS'(debug_recon_x)];
            debug_recon_xstart = 32'(dut.slice_output_c1_i0.slice_xstart);
            debug_recon_ystart = 32'(dut.slice_output_c1_i0.slice_ystart);
            trace_slice_status_vld = dut.status_1.vld;
            trace_slice_status_rdy = dut.status_1.rdy;
            trace_slice_status_slice = dut.status_1.data.slice_id;
            trace_slice_status_error = dut.status_1.data.error;
        end else begin
            trace_pqr_req_vld = dut.pqr_request_0.vld;
            trace_pqr_req_rdy = dut.pqr_request_0.rdy;
            pqr_req_data = dut.pqr_request_0.data;
            trace_pqr_result_vld = dut.result_0.vld;
            trace_pqr_result_rdy = dut.result_0.rdy;
            pqr_result_data = dut.result_0.data;
            trace_recon_vld = dut.recon_0.vld;
            trace_recon_rdy = dut.recon_0.rdy;
            recon_data = dut.recon_0.data;
            debug_recon_data = dut.slice_output_c0_i0.slice_recon_store[debug_recon_component]
                               [DBG_RECON_Y_BITS'(debug_recon_y)][DBG_RECON_X_BITS'(debug_recon_x)];
            debug_recon_xstart = 32'(dut.slice_output_c0_i0.slice_xstart);
            debug_recon_ystart = 32'(dut.slice_output_c0_i0.slice_ystart);
            trace_slice_status_vld = dut.status_0.vld;
            trace_slice_status_rdy = dut.status_0.rdy;
            trace_slice_status_slice = dut.status_0.data.slice_id;
            trace_slice_status_error = dut.status_0.data.error;
        end
        trace_pqr_req_slice = pqr_req_data.slice;
        trace_pqr_req_hpos = pqr_req_data.hpos;
        trace_pqr_req_vpos = pqr_req_data.vpos;
        trace_pqr_req_sample = pqr_req_data.sample;
        trace_pqr_req_unit = pqr_req_data.unit;
        trace_pqr_req_qp = pqr_req_data.qp;
        trace_pqr_req_qlevel = pqr_req_data.qlevel;
        trace_pqr_req_depth = pqr_req_data.component_depth;
        trace_pqr_result_slice = pqr_result_data.slice;
        trace_pqr_result_hpos = pqr_result_data.hpos;
        trace_pqr_result_vpos = pqr_result_data.vpos;
        trace_pqr_result_sample = pqr_result_data.sample;
        trace_pqr_result_unit = pqr_result_data.unit;
        trace_pqr_result_qp = pqr_result_data.qp;
        trace_pqr_result_normal_residual = pqr_result_data.normal_residual;
        trace_pqr_result_midpoint_residual = pqr_result_data.midpoint_residual;
        trace_pqr_result_normal_recon = pqr_result_data.normal_recon;
        trace_pqr_result_midpoint_recon = pqr_result_data.midpoint_recon;
        trace_pqr_result_original = pqr_result_data.original;
        trace_recon_slice = recon_data.slice_id;
        trace_recon_x = recon_data.x;
        trace_recon_y = recon_data.y;
        trace_recon_component = recon_data.component;
        trace_recon_sample = recon_data.sample;
    end
    always_comb begin
        trace_syntax_vld = 0;
        trace_syntax_rdy = 0;
        syntax_data = '0;
        case ({trace_core, trace_ssp})
          3'd0: begin trace_syntax_vld=dut.syntax_0.vld; trace_syntax_rdy=dut.syntax_0.rdy; syntax_data=dut.syntax_0.data; end
          3'd1: begin trace_syntax_vld=dut.syntax_1.vld; trace_syntax_rdy=dut.syntax_1.rdy; syntax_data=dut.syntax_1.data; end
          3'd2: begin trace_syntax_vld=dut.syntax_2.vld; trace_syntax_rdy=dut.syntax_2.rdy; syntax_data=dut.syntax_2.data; end
          3'd3: begin trace_syntax_vld=dut.syntax_3.vld; trace_syntax_rdy=dut.syntax_3.rdy; syntax_data=dut.syntax_3.data; end
          3'd4: begin trace_syntax_vld=dut.syntax_4.vld; trace_syntax_rdy=dut.syntax_4.rdy; syntax_data=dut.syntax_4.data; end
          3'd5: begin trace_syntax_vld=dut.syntax_5.vld; trace_syntax_rdy=dut.syntax_5.rdy; syntax_data=dut.syntax_5.data; end
          3'd6: begin trace_syntax_vld=dut.syntax_6.vld; trace_syntax_rdy=dut.syntax_6.rdy; syntax_data=dut.syntax_6.data; end
          default: begin trace_syntax_vld=dut.syntax_7.vld; trace_syntax_rdy=dut.syntax_7.rdy; syntax_data=dut.syntax_7.data; end
        endcase
        trace_syntax_slice = syntax_data.slice_id;
        trace_syntax_group = syntax_data.group_id;
        trace_syntax_ssp = syntax_data.ssp;
        trace_syntax_nbits = syntax_data.nbits;
        trace_syntax_data = syntax_data.data;
    end

    always_comb begin
        debug_sc_stage = 32'(dut.slice_ctrl_c0_i0.stage);
        debug_sc_target = 32'(dut.slice_ctrl_c0_i0.target);
        debug_sc_entropy_index = 32'(dut.slice_ctrl_c0_i0.entropy_index);
        debug_sc_sample_index = 32'(dut.slice_ctrl_c0_i0.sample_index);
        debug_sc_command_pending = 32'(dut.slice_ctrl_c0_i0.command_pending);
        debug_sc_waiting = 32'(dut.slice_ctrl_c0_i0.waiting);
        debug_sc_done = 32'(dut.slice_ctrl_c0_i0.done);
        debug_ent_result_count = 32'(dut.entropy_c0_i0.ent_result_count);
        debug_ent_done_sent = 32'(dut.entropy_c0_i0.ent_done_sent);
        debug_ent_response_pending = 32'(dut.entropy_c0_i0.ent_response_pending);
        debug_ent_event_count = 32'(dut.entropy_c0_i0.ent_event_count);
        debug_ent_event_index = 32'(dut.entropy_c0_i0.ent_event_index);
        debug_flat_active = 32'(dut.flatness_c0_i0.flat_active);
        debug_flat_read_index = 32'(dut.flatness_c0_i0.flat_read_index);
        debug_flat_cpnt = 32'(dut.flatness_c0_i0.flat_cpnt);
        debug_flat_awaiting = 32'(dut.flatness_c0_i0.flat_awaiting);
        debug_mc_result_count = 32'(dut.mode_commit_c0_i0.mc_result_count);
        debug_mc_state = 32'(dut.mode_commit_c0_i0.mc_state);
        debug_mc_pqr_valid = 32'(dut.out_0_pqr_result_if_0.vld);
        debug_mc_pqr_ready = 32'(dut.out_0_pqr_result_if_0.rdy);
        debug_fanout_input_valid = 32'(dut.result_0.vld);
        debug_fanout_input_ready = 32'(dut.result_0.rdy);
        debug_fanout_output_ready = {dut.out_4_pqr_result_if_0.rdy, dut.out_3_pqr_result_if_0.rdy,
                                     dut.out_2_pqr_result_if_0.rdy, dut.out_1_pqr_result_if_0.rdy,
                                     dut.out_0_pqr_result_if_0.rdy};
        debug_fanout_output_valid = {dut.out_4_pqr_result_if_0.vld, dut.out_3_pqr_result_if_0.vld,
                                     dut.out_2_pqr_result_if_0.vld, dut.out_1_pqr_result_if_0.vld,
                                     dut.out_0_pqr_result_if_0.vld};
        debug_ent1_result_count = 32'(dut.entropy_c0_i1.ent_result_count);
        debug_ent2_result_count = 32'(dut.entropy_c0_i2.ent_result_count);
        debug_ent3_result_count = 32'(dut.entropy_c0_i3.ent_result_count);
        debug_ich_active = 32'(dut.ich_c0_i0.ich_state != 0);
        debug_ich_phase = 32'(dut.ich_c0_i0.ich_state);
        debug_ich_cpnt = 32'(dut.ich_c0_i0.ich_component);
        debug_ich_read_index = 32'(dut.ich_c0_i0.ich_read_index);
        debug_ich_awaiting = 32'(dut.ich_c0_i0.ich_awaiting);
        debug_ich_orig_req_valid = 32'(dut.orig_req_1.vld);
        debug_ich_orig_req_ready = 32'(dut.orig_req_1.rdy);
        debug_ich_orig_resp_valid = 32'(dut.orig_resp_ich_0__channel.vld);
        debug_ich_response_pending = 32'(dut.ich_c0_i0.ich_response_pending);
        debug_pf_received = 32'(dut.pixel_frontend_c0_i0.pf_received);
        debug_pf_is_prepared = 32'(dut.pixel_frontend_c0_i0.pf_is_prepared);
        debug_pf_orig_at29 = 32'(dut.pixel_frontend_c0_i0.pf_orig[0][29]);
        debug_ich_line_req_valid = 32'(dut.line_req_1.vld);
        debug_ich_line_req_ready = 32'(dut.line_req_1.rdy);
        debug_ich_line_resp_valid = 32'(dut.resp_ich_0__channel.vld);
        debug_ls_ich_pending = 32'(dut.line_store_c0_i0.ich_pending);
        debug_ich_history0_c0 = 32'(dut.ich_c0_i0.ich_history[0][0]);
        debug_ich_history1_c0 = 32'(dut.ich_c0_i0.ich_history[0][1]);
        debug_ich_history2_c0 = 32'(dut.ich_c0_i0.ich_history[0][2]);
        debug_ls_curr_c0_at5 = 32'(dut.line_store_c0_i0.curr_mem[5]);
        debug_ls_curr_c0_at6 = 32'(dut.line_store_c0_i0.curr_mem[6]);
        debug_ls_curr_c0_at7 = 32'(dut.line_store_c0_i0.curr_mem[7]);
        debug_mc_base_index = 32'(dut.mode_commit_c0_i0.mc_base_index);
        debug_lw_valid = 32'(dut.line_write_0.vld);
        debug_lw_ready = 32'(dut.line_write_0.rdy);
        debug_lw_address = 16'(dut.line_write_0.data.address);
        debug_lw_sample = 32'(dut.line_write_0.data.sample);
        debug_lw_component = 8'(dut.line_write_0.data.component);
        debug_mc_group_mid0 = 32'(dut.mode_commit_c0_i0.mc_group_midpoint[0][0]);
        debug_mc_group_mid1 = 32'(dut.mode_commit_c0_i0.mc_group_midpoint[0][1]);
        debug_mc_group_mid2 = 32'(dut.mode_commit_c0_i0.mc_group_midpoint[0][2]);
        debug_mc_result_ich = 32'(dut.mode_commit_c0_i0.mc_result_ich);
        debug_mc_result_midpoint0 = 32'(dut.mode_commit_c0_i0.mc_result_midpoint[0]);
        debug_mc_result_write_count = 32'(dut.mode_commit_c0_i0.mc_result_write_count);
        debug_mc_committed_mid0 = 32'(dut.mode_commit_c0_i0.mc_committed[0].midpoint_recon);
        debug_mc_committed_mid1 = 32'(dut.mode_commit_c0_i0.mc_committed[1].midpoint_recon);
        debug_mc_committed_mid2 = 32'(dut.mode_commit_c0_i0.mc_committed[2].midpoint_recon);
        debug_mc_build_index = 32'(dut.mode_commit_c0_i0.mc_build_index);
        debug_mc_build_unit = 32'(dut.mode_commit_c0_i0.mc_build_unit);
        debug_mc_build_sample = 32'(dut.mode_commit_c0_i0.mc_build_sample);
    end
// Sample the original debug coordinates on the accepted inputs; the
// optimized memories no longer retain arbitrary addresses for probing.
always_ff @(posedge clk) begin
    if (!rst_n) begin
        debug_pf_raw_r_at24 <= 0;
        debug_pf_raw_g_at24 <= 0;
        debug_pf_raw_b_at24 <= 0;
    end else if (dut.pixel_frontend_c0_i0.pf_pixel_write &&
                 dut.out_0_pixel_sample_if__channel.data.x == 24 &&
                 dut.out_0_pixel_sample_if__channel.data.y == 0) begin
        case (dut.out_0_pixel_sample_if__channel.data.component)
            0: debug_pf_raw_r_at24 <= 32'(dut.out_0_pixel_sample_if__channel.data.sample);
            1: debug_pf_raw_g_at24 <= 32'(dut.out_0_pixel_sample_if__channel.data.sample);
            2: debug_pf_raw_b_at24 <= 32'(dut.out_0_pixel_sample_if__channel.data.sample);
            default: ;
        endcase
    end
    if (!rst_n || dut.ich_c0_i0.ich_soft_reset ||
        (dut.cmd_ich_0__channel.vld && dut.cmd_ich_0__channel.rdy &&
         dut.cmd_ich_0__channel.data.opcode inside {2,3})) begin
        debug_ich_orig_c0_at8 <= DERIVED_COMPONENT_INIT_VALUE[0];
        debug_ich_curr_c0_at8 <= DERIVED_COMPONENT_INIT_VALUE[0];
    end else if (dut.ich_c0_i0.ich_component == 0 && dut.ich_c0_i0.ich_read_index == 8) begin
        if (dut.orig_resp_ich_0__channel.vld && dut.orig_resp_ich_0__channel.rdy)
            debug_ich_orig_c0_at8 <= dut.orig_resp_ich_0__channel.data.sample;
        if (dut.resp_ich_0__channel.vld && dut.resp_ich_0__channel.rdy &&
            dut.line_req_1.data.tag == 0)
            debug_ich_curr_c0_at8 <= dut.resp_ich_0__channel.data.sample;
    end
end
endmodule
/* verilator lint_on UNUSEDSIGNAL */
