//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=dsce_frame
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_dsce_frame
module dsce_dsce_frame
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
#(
    parameter int unsigned STALL_MODULUS = 32'h0000_0000,
    parameter int unsigned STALL_SEED = 32'h0000_0000
)
(
    rdy_vld_if.dst pixel_in,
    rdy_vld_if.dst config_write,
    rdy_vld_if.src dsc_out,
    rdy_vld_if.src frame_status,
    rdy_vld_if.src slice_status_c0,
    rdy_vld_if.src slice_status_c1,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module
    rdy_vld_if #(.data_t(config_word_st)) config_read_response();
    rdy_vld_if #(.data_t(config_word_st)) out_0_config_word_if();
    rdy_vld_if #(.data_t(config_word_st)) out_0_config_word_if__channel();
    rdy_vld_if #(.data_t(pixel_sample_st)) pixel();
    rdy_vld_if #(.data_t(pixel_sample_st)) out_0_pixel_sample_if();
    rdy_vld_if #(.data_t(pixel_sample_st)) out_0_pixel_sample_if__channel();
    rdy_vld_if #(.data_t(pqr_request_st)) pqr_request_0();
    rdy_vld_if #(.data_t(pqr_request_st)) pqr_request_0__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) result_0();
    rdy_vld_if #(.data_t(pqr_result_st)) out_0_pqr_result_if_0();
    rdy_vld_if #(.data_t(pqr_result_st)) out_0_pqr_result_if_0__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_1_pqr_result_if_0();
    rdy_vld_if #(.data_t(pqr_result_st)) out_1_pqr_result_if_0__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_2_pqr_result_if_0();
    rdy_vld_if #(.data_t(pqr_result_st)) out_2_pqr_result_if_0__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_3_pqr_result_if_0();
    rdy_vld_if #(.data_t(pqr_result_st)) out_3_pqr_result_if_0__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_4_pqr_result_if_0();
    rdy_vld_if #(.data_t(pqr_result_st)) out_4_pqr_result_if_0__channel();
    rdy_vld_if #(.data_t(mode_commit_st)) commit_0();
    rdy_vld_if #(.data_t(mode_commit_st)) commit_0__channel();
    rdy_vld_if #(.data_t(recon_sample_st)) recon_0();
    rdy_vld_if #(.data_t(recon_sample_st)) recon_0__channel();
    rdy_vld_if #(.data_t(line_write_st)) line_write_0();
    rdy_vld_if #(.data_t(line_write_st)) line_write_0__channel();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon_0();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon_0__channel();
    rdy_vld_if #(.data_t(pred_map_st)) pred_map_0();
    rdy_vld_if #(.data_t(pred_map_st)) pred_map_0__channel();
    rdy_vld_if #(.data_t(qp_broadcast_st)) qp_0();
    rdy_vld_if #(.data_t(qp_broadcast_st)) qp_0__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_0();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_0__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_pqr_0();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_pqr_0__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_1();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_1__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_ich_0();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_ich_0__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_2();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_2__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_bp_0();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_bp_0__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_0();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_0__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_pqr_0();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_pqr_0__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_1();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_1__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_ich_0();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_ich_0__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_2();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_2__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_flat_0();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_flat_0__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_0();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_0__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_1();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_1__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_2();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_2__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_3();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_3__channel();
    rdy_vld_if #(.data_t(chunk_st)) chunk_0();
    rdy_vld_if #(.data_t(chunk_st)) out_0_chunk_if_0();
    rdy_vld_if #(.data_t(chunk_st)) out_0_chunk_if_0__channel();
    rdy_vld_if #(.data_t(chunk_st)) out_1_chunk_if_0();
    rdy_vld_if #(.data_t(chunk_st)) out_1_chunk_if_0__channel();
    rdy_vld_if #(.data_t(chunk_metadata_st)) metadata_0();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_0_chunk_metadata_if_0();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_0_chunk_metadata_if_0__channel();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_1_chunk_metadata_if_0();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_1_chunk_metadata_if_0__channel();
    rdy_vld_if #(.data_t(status_st)) status_0();
    rdy_vld_if #(.data_t(status_st)) status_0__channel();
    rdy_vld_if #(.data_t(module_command_st)) cmd_pixel_frontend_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_pixel_frontend_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_line_store_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_line_store_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_block_prediction_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_block_prediction_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_2__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_2();
    rdy_vld_if #(.data_t(module_command_st)) cmd_flatness_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_flatness_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_3__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_3();
    rdy_vld_if #(.data_t(module_command_st)) cmd_ich_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_ich_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_4__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_4();
    rdy_vld_if #(.data_t(module_command_st)) cmd_mode_commit_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_mode_commit_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_5__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_5();
    rdy_vld_if #(.data_t(module_command_st)) cmd_rate_control_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_rate_control_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_6__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_6();
    rdy_vld_if #(.data_t(module_command_st)) cmd_substream_mux_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_substream_mux_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_7__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_7();
    rdy_vld_if #(.data_t(module_command_st)) cmd_slice_output_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_slice_output_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_8__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_8();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy0_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy0_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_9__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_9();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy1_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy1_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_10__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_10();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy2_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy2_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_11__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_11();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy3_0();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy3_0__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_12__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_12();
    rdy_vld_if #(.data_t(config_word_st)) out_1_config_word_if();
    rdy_vld_if #(.data_t(config_word_st)) out_1_config_word_if__channel();
    rdy_vld_if #(.data_t(pixel_sample_st)) out_1_pixel_sample_if();
    rdy_vld_if #(.data_t(pixel_sample_st)) out_1_pixel_sample_if__channel();
    rdy_vld_if #(.data_t(pqr_request_st)) pqr_request_1();
    rdy_vld_if #(.data_t(pqr_request_st)) pqr_request_1__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) result_1();
    rdy_vld_if #(.data_t(pqr_result_st)) out_0_pqr_result_if_1();
    rdy_vld_if #(.data_t(pqr_result_st)) out_0_pqr_result_if_1__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_1_pqr_result_if_1();
    rdy_vld_if #(.data_t(pqr_result_st)) out_1_pqr_result_if_1__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_2_pqr_result_if_1();
    rdy_vld_if #(.data_t(pqr_result_st)) out_2_pqr_result_if_1__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_3_pqr_result_if_1();
    rdy_vld_if #(.data_t(pqr_result_st)) out_3_pqr_result_if_1__channel();
    rdy_vld_if #(.data_t(pqr_result_st)) out_4_pqr_result_if_1();
    rdy_vld_if #(.data_t(pqr_result_st)) out_4_pqr_result_if_1__channel();
    rdy_vld_if #(.data_t(mode_commit_st)) commit_1();
    rdy_vld_if #(.data_t(mode_commit_st)) commit_1__channel();
    rdy_vld_if #(.data_t(recon_sample_st)) recon_1();
    rdy_vld_if #(.data_t(recon_sample_st)) recon_1__channel();
    rdy_vld_if #(.data_t(line_write_st)) line_write_1();
    rdy_vld_if #(.data_t(line_write_st)) line_write_1__channel();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon_1();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon_1__channel();
    rdy_vld_if #(.data_t(pred_map_st)) pred_map_1();
    rdy_vld_if #(.data_t(pred_map_st)) pred_map_1__channel();
    rdy_vld_if #(.data_t(qp_broadcast_st)) qp_1();
    rdy_vld_if #(.data_t(qp_broadcast_st)) qp_1__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_3();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_3__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_pqr_1();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_pqr_1__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_4();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_4__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_ich_1();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_ich_1__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_5();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req_5__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_bp_1();
    rdy_vld_if #(.data_t(line_read_resp_st)) resp_bp_1__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_3();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_3__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_pqr_1();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_pqr_1__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_4();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_4__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_ich_1();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_ich_1__channel();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_5();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req_5__channel();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_flat_1();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp_flat_1__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_4();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_4__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_5();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_5__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_6();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_6__channel();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_7();
    rdy_vld_if #(.data_t(syntax_element_st)) syntax_7__channel();
    rdy_vld_if #(.data_t(chunk_st)) chunk_1();
    rdy_vld_if #(.data_t(chunk_st)) out_0_chunk_if_1();
    rdy_vld_if #(.data_t(chunk_st)) out_0_chunk_if_1__channel();
    rdy_vld_if #(.data_t(chunk_st)) out_1_chunk_if_1();
    rdy_vld_if #(.data_t(chunk_st)) out_1_chunk_if_1__channel();
    rdy_vld_if #(.data_t(chunk_metadata_st)) metadata_1();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_0_chunk_metadata_if_1();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_0_chunk_metadata_if_1__channel();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_1_chunk_metadata_if_1();
    rdy_vld_if #(.data_t(chunk_metadata_st)) out_1_chunk_metadata_if_1__channel();
    rdy_vld_if #(.data_t(status_st)) status_1();
    rdy_vld_if #(.data_t(status_st)) status_1__channel();
    rdy_vld_if #(.data_t(module_command_st)) cmd_pixel_frontend_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_pixel_frontend_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_13__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_13();
    rdy_vld_if #(.data_t(module_command_st)) cmd_line_store_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_line_store_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_14__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_14();
    rdy_vld_if #(.data_t(module_command_st)) cmd_block_prediction_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_block_prediction_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_15__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_15();
    rdy_vld_if #(.data_t(module_command_st)) cmd_flatness_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_flatness_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_16__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_16();
    rdy_vld_if #(.data_t(module_command_st)) cmd_ich_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_ich_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_17__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_17();
    rdy_vld_if #(.data_t(module_command_st)) cmd_mode_commit_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_mode_commit_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_18__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_18();
    rdy_vld_if #(.data_t(module_command_st)) cmd_rate_control_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_rate_control_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_19__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_19();
    rdy_vld_if #(.data_t(module_command_st)) cmd_substream_mux_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_substream_mux_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_20__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_20();
    rdy_vld_if #(.data_t(module_command_st)) cmd_slice_output_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_slice_output_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_21__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_21();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy0_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy0_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_22__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_22();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy1_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy1_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_23__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_23();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy2_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy2_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_24__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_24();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy3_1();
    rdy_vld_if #(.data_t(module_command_st)) cmd_entropy3_1__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_25__channel();
    rdy_vld_if #(.data_t(module_response_st)) resp_25();
    rdy_vld_if #(.data_t(config_word_st)) out_2_config_word_if();
    rdy_vld_if #(.data_t(config_word_st)) out_2_config_word_if__channel();
    rdy_vld_if #(.data_t(config_word_st)) out_3_config_word_if();
    rdy_vld_if #(.data_t(config_word_st)) out_3_config_word_if__channel();
    rdy_vld_if #(.data_t(status_st)) slice_status_c0__src();
    rdy_vld_if #(.data_t(status_st)) slice_status_c1__src();

// Instances
dsce_config config_i (
    .config_write (config_write),
    .config_read_response (config_read_response),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_frame_input frame_input (
    .pixel_in (pixel_in),
    .pixel (pixel),
    .task_port (out_2_config_word_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_frame_output #(.STALL_MODULUS(STALL_MODULUS), .STALL_SEED(STALL_SEED)) frame_output (
    .dsc_out (dsc_out),
    .status (frame_status),
    .chunk_c0 (out_1_chunk_if_0__channel),
    .metadata_c0 (out_1_chunk_metadata_if_0__channel),
    .status_c0 (status_0__channel),
    .chunk_c1 (out_1_chunk_if_1__channel),
    .metadata_c1 (out_1_chunk_metadata_if_1__channel),
    .status_c1 (status_1__channel),
    .task_port (out_3_config_word_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_slice_ctrl #(.CORE_ID(0)) slice_ctrl_c0_i0 (
    .task_port (out_0_config_word_if__channel),
    .pqr_request (pqr_request_0),
    .cmd_pixel_frontend (cmd_pixel_frontend_0),
    .resp_pixel_frontend (resp_0),
    .cmd_line_store (cmd_line_store_0),
    .resp_line_store (resp_1),
    .cmd_block_prediction (cmd_block_prediction_0),
    .resp_block_prediction (resp_2),
    .cmd_flatness (cmd_flatness_0),
    .resp_flatness (resp_3),
    .cmd_ich (cmd_ich_0),
    .resp_ich (resp_4),
    .cmd_mode_commit (cmd_mode_commit_0),
    .resp_mode_commit (resp_5),
    .cmd_rate_control (cmd_rate_control_0),
    .resp_rate_control (resp_6),
    .cmd_substream_mux (cmd_substream_mux_0),
    .resp_substream_mux (resp_7),
    .cmd_slice_output (cmd_slice_output_0),
    .resp_slice_output (resp_8),
    .cmd_entropy0 (cmd_entropy0_0),
    .resp_entropy0 (resp_9),
    .cmd_entropy1 (cmd_entropy1_0),
    .resp_entropy1 (resp_10),
    .cmd_entropy2 (cmd_entropy2_0),
    .resp_entropy2 (resp_11),
    .cmd_entropy3 (cmd_entropy3_0),
    .resp_entropy3 (resp_12),
    .status (slice_status_c0__src),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_slice_ctrl #(.CORE_ID(1)) slice_ctrl_c1_i0 (
    .task_port (out_1_config_word_if__channel),
    .pqr_request (pqr_request_1),
    .cmd_pixel_frontend (cmd_pixel_frontend_1),
    .resp_pixel_frontend (resp_13),
    .cmd_line_store (cmd_line_store_1),
    .resp_line_store (resp_14),
    .cmd_block_prediction (cmd_block_prediction_1),
    .resp_block_prediction (resp_15),
    .cmd_flatness (cmd_flatness_1),
    .resp_flatness (resp_16),
    .cmd_ich (cmd_ich_1),
    .resp_ich (resp_17),
    .cmd_mode_commit (cmd_mode_commit_1),
    .resp_mode_commit (resp_18),
    .cmd_rate_control (cmd_rate_control_1),
    .resp_rate_control (resp_19),
    .cmd_substream_mux (cmd_substream_mux_1),
    .resp_substream_mux (resp_20),
    .cmd_slice_output (cmd_slice_output_1),
    .resp_slice_output (resp_21),
    .cmd_entropy0 (cmd_entropy0_1),
    .resp_entropy0 (resp_22),
    .cmd_entropy1 (cmd_entropy1_1),
    .resp_entropy1 (resp_23),
    .cmd_entropy2 (cmd_entropy2_1),
    .resp_entropy2 (resp_24),
    .cmd_entropy3 (cmd_entropy3_1),
    .resp_entropy3 (resp_25),
    .status (slice_status_c1__src),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_pixel_frontend #(.CORE_ID(0)) pixel_frontend_c0_i0 (
    .pixel (out_0_pixel_sample_if__channel),
    .orig_req_pqr (orig_req_0__channel),
    .orig_resp_pqr (orig_resp_pqr_0),
    .orig_req_ich (orig_req_1__channel),
    .orig_resp_ich (orig_resp_ich_0),
    .orig_req_flat (orig_req_2__channel),
    .orig_resp_flat (orig_resp_flat_0),
    .cmd (cmd_pixel_frontend_0__channel),
    .resp (resp_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_pixel_frontend #(.CORE_ID(1)) pixel_frontend_c1_i0 (
    .pixel (out_1_pixel_sample_if__channel),
    .orig_req_pqr (orig_req_3__channel),
    .orig_resp_pqr (orig_resp_pqr_1),
    .orig_req_ich (orig_req_4__channel),
    .orig_resp_ich (orig_resp_ich_1),
    .orig_req_flat (orig_req_5__channel),
    .orig_resp_flat (orig_resp_flat_1),
    .cmd (cmd_pixel_frontend_1__channel),
    .resp (resp_13__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_line_store line_store_c0_i0 (
    .write (line_write_0__channel),
    .req_pqr (line_req_0__channel),
    .resp_pqr (resp_pqr_0),
    .req_ich (line_req_1__channel),
    .resp_ich (resp_ich_0),
    .req_bp (line_req_2__channel),
    .resp_bp (resp_bp_0),
    .cmd (cmd_line_store_0__channel),
    .resp (resp_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_line_store line_store_c1_i0 (
    .write (line_write_1__channel),
    .req_pqr (line_req_3__channel),
    .resp_pqr (resp_pqr_1),
    .req_ich (line_req_4__channel),
    .resp_ich (resp_ich_1),
    .req_bp (line_req_5__channel),
    .resp_bp (resp_bp_1),
    .cmd (cmd_line_store_1__channel),
    .resp (resp_14__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_block_prediction block_prediction_c0_i0 (
    .pred_map (pred_map_0),
    .line_req (line_req_2),
    .line_resp (resp_bp_0__channel),
    .cmd (cmd_block_prediction_0__channel),
    .resp (resp_2__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_block_prediction block_prediction_c1_i0 (
    .pred_map (pred_map_1),
    .line_req (line_req_5),
    .line_resp (resp_bp_1__channel),
    .cmd (cmd_block_prediction_1__channel),
    .resp (resp_15__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_pqr pqr_c0_i0 (
    .request (pqr_request_0__channel),
    .result (result_0),
    .left_recon (left_recon_0__channel),
    .pred_map (pred_map_0__channel),
    .line_req (line_req_0),
    .line_resp (resp_pqr_0__channel),
    .orig_req (orig_req_0),
    .orig_resp (orig_resp_pqr_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_pqr pqr_c1_i0 (
    .request (pqr_request_1__channel),
    .result (result_1),
    .left_recon (left_recon_1__channel),
    .pred_map (pred_map_1__channel),
    .line_req (line_req_3),
    .line_resp (resp_pqr_1__channel),
    .orig_req (orig_req_3),
    .orig_resp (orig_resp_pqr_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_flatness flatness_c0_i0 (
    .qp (qp_0__channel),
    .orig_req (orig_req_2),
    .orig_resp (orig_resp_flat_0__channel),
    .cmd (cmd_flatness_0__channel),
    .resp (resp_3__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_flatness flatness_c1_i0 (
    .qp (qp_1__channel),
    .orig_req (orig_req_5),
    .orig_resp (orig_resp_flat_1__channel),
    .cmd (cmd_flatness_1__channel),
    .resp (resp_16__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_ich ich_c0_i0 (
    .commit (commit_0__channel),
    .line_req (line_req_1),
    .line_resp (resp_ich_0__channel),
    .orig_req (orig_req_1),
    .orig_resp (orig_resp_ich_0__channel),
    .cmd (cmd_ich_0__channel),
    .resp (resp_4__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_ich ich_c1_i0 (
    .commit (commit_1__channel),
    .line_req (line_req_4),
    .line_resp (resp_ich_1__channel),
    .orig_req (orig_req_4),
    .orig_resp (orig_resp_ich_1__channel),
    .cmd (cmd_ich_1__channel),
    .resp (resp_17__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_mode_commit mode_commit_c0_i0 (
    .pqr_result (out_0_pqr_result_if_0__channel),
    .commit (commit_0),
    .recon (recon_0),
    .line_write (line_write_0),
    .left_recon (left_recon_0),
    .cmd (cmd_mode_commit_0__channel),
    .resp (resp_5__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_mode_commit mode_commit_c1_i0 (
    .pqr_result (out_0_pqr_result_if_1__channel),
    .commit (commit_1),
    .recon (recon_1),
    .line_write (line_write_1),
    .left_recon (left_recon_1),
    .cmd (cmd_mode_commit_1__channel),
    .resp (resp_18__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(0)) entropy_c0_i0 (
    .pqr_result (out_1_pqr_result_if_0__channel),
    .syntax (syntax_0),
    .cmd (cmd_entropy0_0__channel),
    .resp (resp_9__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(1)) entropy_c0_i1 (
    .pqr_result (out_2_pqr_result_if_0__channel),
    .syntax (syntax_1),
    .cmd (cmd_entropy1_0__channel),
    .resp (resp_10__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(2)) entropy_c0_i2 (
    .pqr_result (out_3_pqr_result_if_0__channel),
    .syntax (syntax_2),
    .cmd (cmd_entropy2_0__channel),
    .resp (resp_11__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(3)) entropy_c0_i3 (
    .pqr_result (out_4_pqr_result_if_0__channel),
    .syntax (syntax_3),
    .cmd (cmd_entropy3_0__channel),
    .resp (resp_12__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(0)) entropy_c1_i0 (
    .pqr_result (out_1_pqr_result_if_1__channel),
    .syntax (syntax_4),
    .cmd (cmd_entropy0_1__channel),
    .resp (resp_22__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(1)) entropy_c1_i1 (
    .pqr_result (out_2_pqr_result_if_1__channel),
    .syntax (syntax_5),
    .cmd (cmd_entropy1_1__channel),
    .resp (resp_23__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(2)) entropy_c1_i2 (
    .pqr_result (out_3_pqr_result_if_1__channel),
    .syntax (syntax_6),
    .cmd (cmd_entropy2_1__channel),
    .resp (resp_24__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_entropy #(.SSP_ID(3)) entropy_c1_i3 (
    .pqr_result (out_4_pqr_result_if_1__channel),
    .syntax (syntax_7),
    .cmd (cmd_entropy3_1__channel),
    .resp (resp_25__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_rate_control rate_control_c0_i0 (
    .qp (qp_0),
    .cmd (cmd_rate_control_0__channel),
    .resp (resp_6__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_rate_control rate_control_c1_i0 (
    .qp (qp_1),
    .cmd (cmd_rate_control_1__channel),
    .resp (resp_19__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_substream_mux substream_mux_c0_i0 (
    .syntax0 (syntax_0__channel),
    .syntax1 (syntax_1__channel),
    .syntax2 (syntax_2__channel),
    .syntax3 (syntax_3__channel),
    .chunk (chunk_0),
    .metadata (metadata_0),
    .cmd (cmd_substream_mux_0__channel),
    .resp (resp_7__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_substream_mux substream_mux_c1_i0 (
    .syntax0 (syntax_4__channel),
    .syntax1 (syntax_5__channel),
    .syntax2 (syntax_6__channel),
    .syntax3 (syntax_7__channel),
    .chunk (chunk_1),
    .metadata (metadata_1),
    .cmd (cmd_substream_mux_1__channel),
    .resp (resp_20__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_slice_output slice_output_c0_i0 (
    .recon (recon_0__channel),
    .chunk (out_0_chunk_if_0__channel),
    .metadata (out_0_chunk_metadata_if_0__channel),
    .status (status_0),
    .cmd (cmd_slice_output_0__channel),
    .resp (resp_8__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_slice_output slice_output_c1_i0 (
    .recon (recon_1__channel),
    .chunk (out_0_chunk_if_1__channel),
    .metadata (out_0_chunk_metadata_if_1__channel),
    .status (status_1),
    .cmd (cmd_slice_output_1__channel),
    .resp (resp_21__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_config__fanout_config_read_response config__fanout_config_read_response (
    .in (config_read_response),
    .out_0_config_word_if (out_0_config_word_if),
    .out_1_config_word_if (out_1_config_word_if),
    .out_2_config_word_if (out_2_config_word_if),
    .out_3_config_word_if (out_3_config_word_if),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_frame_input__fanout_pixel frame_input__fanout_pixel (
    .in (pixel),
    .out_0_pixel_sample_if (out_0_pixel_sample_if),
    .out_1_pixel_sample_if (out_1_pixel_sample_if),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_pqr_c0_i0__fanout_result pqr_c0_i0__fanout_result (
    .in (result_0),
    .out_0_pqr_result_if (out_0_pqr_result_if_0),
    .out_1_pqr_result_if (out_1_pqr_result_if_0),
    .out_2_pqr_result_if (out_2_pqr_result_if_0),
    .out_3_pqr_result_if (out_3_pqr_result_if_0),
    .out_4_pqr_result_if (out_4_pqr_result_if_0),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_substream_mux_c0_i0__fanout_chunk substream_mux_c0_i0__fanout_chunk (
    .in (chunk_0),
    .out_0_chunk_if (out_0_chunk_if_0),
    .out_1_chunk_if (out_1_chunk_if_0),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_substream_mux_c0_i0__fanout_metadata substream_mux_c0_i0__fanout_metadata (
    .in (metadata_0),
    .out_0_chunk_metadata_if (out_0_chunk_metadata_if_0),
    .out_1_chunk_metadata_if (out_1_chunk_metadata_if_0),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_pqr_c1_i0__fanout_result pqr_c1_i0__fanout_result (
    .in (result_1),
    .out_0_pqr_result_if (out_0_pqr_result_if_1),
    .out_1_pqr_result_if (out_1_pqr_result_if_1),
    .out_2_pqr_result_if (out_2_pqr_result_if_1),
    .out_3_pqr_result_if (out_3_pqr_result_if_1),
    .out_4_pqr_result_if (out_4_pqr_result_if_1),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_substream_mux_c1_i0__fanout_chunk substream_mux_c1_i0__fanout_chunk (
    .in (chunk_1),
    .out_0_chunk_if (out_0_chunk_if_1),
    .out_1_chunk_if (out_1_chunk_if_1),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_substream_mux_c1_i0__fanout_metadata substream_mux_c1_i0__fanout_metadata (
    .in (metadata_1),
    .out_0_chunk_metadata_if (out_0_chunk_metadata_if_1),
    .out_1_chunk_metadata_if (out_1_chunk_metadata_if_1),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_config_word #(.CHANNEL_DEPTH(2)) channel_001 (
    .in (out_0_config_word_if),
    .out (out_0_config_word_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pixel_sample #(.CHANNEL_DEPTH(4)) channel_003 (
    .in (out_0_pixel_sample_if),
    .out (out_0_pixel_sample_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_request #(.CHANNEL_DEPTH(2)) channel_004 (
    .in (pqr_request_0),
    .out (pqr_request_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_006 (
    .in (out_0_pqr_result_if_0),
    .out (out_0_pqr_result_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_007 (
    .in (out_1_pqr_result_if_0),
    .out (out_1_pqr_result_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_008 (
    .in (out_2_pqr_result_if_0),
    .out (out_2_pqr_result_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_009 (
    .in (out_3_pqr_result_if_0),
    .out (out_3_pqr_result_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_010 (
    .in (out_4_pqr_result_if_0),
    .out (out_4_pqr_result_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_mode_commit #(.CHANNEL_DEPTH(4)) channel_011 (
    .in (commit_0),
    .out (commit_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_recon_sample #(.CHANNEL_DEPTH(16)) channel_012 (
    .in (recon_0),
    .out (recon_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_write #(.CHANNEL_DEPTH(4)) channel_013 (
    .in (line_write_0),
    .out (line_write_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_left_recon #(.CHANNEL_DEPTH(2)) channel_014 (
    .in (left_recon_0),
    .out (left_recon_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pred_map #(.CHANNEL_DEPTH(2)) channel_015 (
    .in (pred_map_0),
    .out (pred_map_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_qp_broadcast #(.CHANNEL_DEPTH(2)) channel_016 (
    .in (qp_0),
    .out (qp_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_017 (
    .in (line_req_0),
    .out (line_req_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_018 (
    .in (resp_pqr_0),
    .out (resp_pqr_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_019 (
    .in (line_req_1),
    .out (line_req_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_020 (
    .in (resp_ich_0),
    .out (resp_ich_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_021 (
    .in (line_req_2),
    .out (line_req_2__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_022 (
    .in (resp_bp_0),
    .out (resp_bp_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_023 (
    .in (orig_req_0),
    .out (orig_req_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_024 (
    .in (orig_resp_pqr_0),
    .out (orig_resp_pqr_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_025 (
    .in (orig_req_1),
    .out (orig_req_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_026 (
    .in (orig_resp_ich_0),
    .out (orig_resp_ich_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_027 (
    .in (orig_req_2),
    .out (orig_req_2__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_028 (
    .in (orig_resp_flat_0),
    .out (orig_resp_flat_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_029 (
    .in (syntax_0),
    .out (syntax_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_030 (
    .in (syntax_1),
    .out (syntax_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_031 (
    .in (syntax_2),
    .out (syntax_2__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_032 (
    .in (syntax_3),
    .out (syntax_3__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk #(.CHANNEL_DEPTH(4)) channel_034 (
    .in (out_0_chunk_if_0),
    .out (out_0_chunk_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk #(.CHANNEL_DEPTH(16)) channel_035 (
    .in (out_1_chunk_if_0),
    .out (out_1_chunk_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk_metadata #(.CHANNEL_DEPTH(2)) channel_037 (
    .in (out_0_chunk_metadata_if_0),
    .out (out_0_chunk_metadata_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk_metadata #(.CHANNEL_DEPTH(4)) channel_038 (
    .in (out_1_chunk_metadata_if_0),
    .out (out_1_chunk_metadata_if_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_status #(.CHANNEL_DEPTH(2)) channel_039 (
    .in (status_0),
    .out (status_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_040 (
    .in (cmd_pixel_frontend_0),
    .out (cmd_pixel_frontend_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_041 (
    .in (resp_0__channel),
    .out (resp_0),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_042 (
    .in (cmd_line_store_0),
    .out (cmd_line_store_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_043 (
    .in (resp_1__channel),
    .out (resp_1),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_044 (
    .in (cmd_block_prediction_0),
    .out (cmd_block_prediction_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_045 (
    .in (resp_2__channel),
    .out (resp_2),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_046 (
    .in (cmd_flatness_0),
    .out (cmd_flatness_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_047 (
    .in (resp_3__channel),
    .out (resp_3),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_048 (
    .in (cmd_ich_0),
    .out (cmd_ich_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_049 (
    .in (resp_4__channel),
    .out (resp_4),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_050 (
    .in (cmd_mode_commit_0),
    .out (cmd_mode_commit_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_051 (
    .in (resp_5__channel),
    .out (resp_5),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_052 (
    .in (cmd_rate_control_0),
    .out (cmd_rate_control_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_053 (
    .in (resp_6__channel),
    .out (resp_6),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_054 (
    .in (cmd_substream_mux_0),
    .out (cmd_substream_mux_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_055 (
    .in (resp_7__channel),
    .out (resp_7),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_056 (
    .in (cmd_slice_output_0),
    .out (cmd_slice_output_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_057 (
    .in (resp_8__channel),
    .out (resp_8),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_058 (
    .in (cmd_entropy0_0),
    .out (cmd_entropy0_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_059 (
    .in (resp_9__channel),
    .out (resp_9),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_060 (
    .in (cmd_entropy1_0),
    .out (cmd_entropy1_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_061 (
    .in (resp_10__channel),
    .out (resp_10),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_062 (
    .in (cmd_entropy2_0),
    .out (cmd_entropy2_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_063 (
    .in (resp_11__channel),
    .out (resp_11),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_064 (
    .in (cmd_entropy3_0),
    .out (cmd_entropy3_0__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_065 (
    .in (resp_12__channel),
    .out (resp_12),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_config_word #(.CHANNEL_DEPTH(2)) channel_066 (
    .in (out_1_config_word_if),
    .out (out_1_config_word_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pixel_sample #(.CHANNEL_DEPTH(4)) channel_067 (
    .in (out_1_pixel_sample_if),
    .out (out_1_pixel_sample_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_request #(.CHANNEL_DEPTH(2)) channel_068 (
    .in (pqr_request_1),
    .out (pqr_request_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_070 (
    .in (out_0_pqr_result_if_1),
    .out (out_0_pqr_result_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_071 (
    .in (out_1_pqr_result_if_1),
    .out (out_1_pqr_result_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_072 (
    .in (out_2_pqr_result_if_1),
    .out (out_2_pqr_result_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_073 (
    .in (out_3_pqr_result_if_1),
    .out (out_3_pqr_result_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pqr_result #(.CHANNEL_DEPTH(2)) channel_074 (
    .in (out_4_pqr_result_if_1),
    .out (out_4_pqr_result_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_mode_commit #(.CHANNEL_DEPTH(4)) channel_075 (
    .in (commit_1),
    .out (commit_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_recon_sample #(.CHANNEL_DEPTH(16)) channel_076 (
    .in (recon_1),
    .out (recon_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_write #(.CHANNEL_DEPTH(4)) channel_077 (
    .in (line_write_1),
    .out (line_write_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_left_recon #(.CHANNEL_DEPTH(2)) channel_078 (
    .in (left_recon_1),
    .out (left_recon_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_pred_map #(.CHANNEL_DEPTH(2)) channel_079 (
    .in (pred_map_1),
    .out (pred_map_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_qp_broadcast #(.CHANNEL_DEPTH(2)) channel_080 (
    .in (qp_1),
    .out (qp_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_081 (
    .in (line_req_3),
    .out (line_req_3__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_082 (
    .in (resp_pqr_1),
    .out (resp_pqr_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_083 (
    .in (line_req_4),
    .out (line_req_4__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_084 (
    .in (resp_ich_1),
    .out (resp_ich_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_085 (
    .in (line_req_5),
    .out (line_req_5__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_086 (
    .in (resp_bp_1),
    .out (resp_bp_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_087 (
    .in (orig_req_3),
    .out (orig_req_3__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_088 (
    .in (orig_resp_pqr_1),
    .out (orig_resp_pqr_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_089 (
    .in (orig_req_4),
    .out (orig_req_4__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_090 (
    .in (orig_resp_ich_1),
    .out (orig_resp_ich_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_req #(.CHANNEL_DEPTH(2)) channel_091 (
    .in (orig_req_5),
    .out (orig_req_5__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_line_read_resp #(.CHANNEL_DEPTH(2)) channel_092 (
    .in (orig_resp_flat_1),
    .out (orig_resp_flat_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_093 (
    .in (syntax_4),
    .out (syntax_4__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_094 (
    .in (syntax_5),
    .out (syntax_5__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_095 (
    .in (syntax_6),
    .out (syntax_6__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_syntax_element #(.CHANNEL_DEPTH(4)) channel_096 (
    .in (syntax_7),
    .out (syntax_7__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk #(.CHANNEL_DEPTH(4)) channel_098 (
    .in (out_0_chunk_if_1),
    .out (out_0_chunk_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk #(.CHANNEL_DEPTH(16)) channel_099 (
    .in (out_1_chunk_if_1),
    .out (out_1_chunk_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk_metadata #(.CHANNEL_DEPTH(2)) channel_101 (
    .in (out_0_chunk_metadata_if_1),
    .out (out_0_chunk_metadata_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_chunk_metadata #(.CHANNEL_DEPTH(4)) channel_102 (
    .in (out_1_chunk_metadata_if_1),
    .out (out_1_chunk_metadata_if_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_status #(.CHANNEL_DEPTH(2)) channel_103 (
    .in (status_1),
    .out (status_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_104 (
    .in (cmd_pixel_frontend_1),
    .out (cmd_pixel_frontend_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_105 (
    .in (resp_13__channel),
    .out (resp_13),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_106 (
    .in (cmd_line_store_1),
    .out (cmd_line_store_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_107 (
    .in (resp_14__channel),
    .out (resp_14),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_108 (
    .in (cmd_block_prediction_1),
    .out (cmd_block_prediction_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_109 (
    .in (resp_15__channel),
    .out (resp_15),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_110 (
    .in (cmd_flatness_1),
    .out (cmd_flatness_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_111 (
    .in (resp_16__channel),
    .out (resp_16),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_112 (
    .in (cmd_ich_1),
    .out (cmd_ich_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_113 (
    .in (resp_17__channel),
    .out (resp_17),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_114 (
    .in (cmd_mode_commit_1),
    .out (cmd_mode_commit_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_115 (
    .in (resp_18__channel),
    .out (resp_18),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_116 (
    .in (cmd_rate_control_1),
    .out (cmd_rate_control_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_117 (
    .in (resp_19__channel),
    .out (resp_19),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_118 (
    .in (cmd_substream_mux_1),
    .out (cmd_substream_mux_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_119 (
    .in (resp_20__channel),
    .out (resp_20),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_120 (
    .in (cmd_slice_output_1),
    .out (cmd_slice_output_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_121 (
    .in (resp_21__channel),
    .out (resp_21),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_122 (
    .in (cmd_entropy0_1),
    .out (cmd_entropy0_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_123 (
    .in (resp_22__channel),
    .out (resp_22),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_124 (
    .in (cmd_entropy1_1),
    .out (cmd_entropy1_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_125 (
    .in (resp_23__channel),
    .out (resp_23),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_126 (
    .in (cmd_entropy2_1),
    .out (cmd_entropy2_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_127 (
    .in (resp_24__channel),
    .out (resp_24),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_command #(.CHANNEL_DEPTH(2)) channel_128 (
    .in (cmd_entropy3_1),
    .out (cmd_entropy3_1__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_module_response #(.CHANNEL_DEPTH(2)) channel_129 (
    .in (resp_25__channel),
    .out (resp_25),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_config_word #(.CHANNEL_DEPTH(2)) channel_130 (
    .in (out_2_config_word_if),
    .out (out_2_config_word_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_config_word #(.CHANNEL_DEPTH(2)) channel_131 (
    .in (out_3_config_word_if),
    .out (out_3_config_word_if__channel),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_status #(.CHANNEL_DEPTH(2)) channel_slice_status_c0 (
    .out (slice_status_c0),
    .in (slice_status_c0__src),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_delay_status #(.CHANNEL_DEPTH(2)) channel_slice_status_c1 (
    .out (slice_status_c1),
    .in (slice_status_c1__src),
    .clk (clk),
    .rst_n (rst_n)
);

// GENERATED_CODE_END

endmodule: dsce_dsce_frame
