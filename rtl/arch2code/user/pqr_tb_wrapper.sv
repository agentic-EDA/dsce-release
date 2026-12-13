import dsce_dsce_frame_package::*;
module pqr_tb_wrapper #(
    parameter logic NATIVE_420 = 1'b0
)(
    input logic clk, rst_n,
    input logic req_vld, output logic req_rdy,
    input logic [15:0] req_slice, input logic [15:0] req_hpos, req_vpos,
    input logic [7:0] req_sample, req_unit, req_qp, req_qlevel, req_depth,
    output logic rsp_vld, input logic rsp_rdy,
    output logic [15:0] rsp_slice, rsp_hpos, rsp_vpos,
    output logic [7:0] rsp_sample, rsp_unit, rsp_qp,
    output logic [31:0] rsp_normal_residual, rsp_midpoint_residual,
    output logic [31:0] rsp_normal_recon, rsp_midpoint_recon, rsp_original,
    input logic pred_vld, output logic pred_rdy,
    input logic [15:0] pred_block, input logic [7:0] pred_type,
    input logic left_vld, output logic left_rdy,
    input logic [7:0] left_component, input logic [31:0] left_sample,
    input logic line_resp_vld, input logic [31:0] line_resp_sample,
    output logic line_resp_rdy,
    input logic orig_resp_vld, input logic [31:0] orig_resp_sample,
    output logic orig_resp_rdy,
    output logic line_req_vld, input logic line_req_rdy,
    output logic [15:0] line_req_slice, output logic [7:0] line_req_component,
    output logic [15:0] line_req_address, output logic [7:0] line_req_tag,
    output logic orig_req_vld, input logic orig_req_rdy,
    output logic [15:0] orig_req_slice, output logic [7:0] orig_req_component,
    output logic [15:0] orig_req_address, output logic [7:0] orig_req_tag,
    output logic [31:0] debug_predicted, debug_residual0, debug_pred_type,
    output logic [15:0] debug_clamp_iterations
);
    rdy_vld_if #(.data_t(pqr_request_st)) request();
    rdy_vld_if #(.data_t(pqr_result_st)) result();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon();
    rdy_vld_if #(.data_t(pred_map_st)) pred_map();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req();
    rdy_vld_if #(.data_t(line_read_resp_st)) line_resp();
    rdy_vld_if #(.data_t(line_read_req_st)) orig_req();
    rdy_vld_if #(.data_t(line_read_resp_st)) orig_resp();

    always_comb begin
        request.vld = req_vld;
        request.data = '0;
        request.data.slice = req_slice;
        request.data.hpos = req_hpos;
        request.data.vpos = req_vpos;
        request.data.sample = req_sample;
        request.data.unit = req_unit;
        request.data.qp = req_qp;
        request.data.qlevel = req_qlevel;
        request.data.component_depth = req_depth;
        req_rdy = request.rdy;
        rsp_vld = result.vld;
        result.rdy = rsp_rdy;
        rsp_slice = result.data.slice;
        rsp_hpos = result.data.hpos;
        rsp_vpos = result.data.vpos;
        rsp_sample = result.data.sample;
        rsp_unit = result.data.unit;
        rsp_qp = result.data.qp;
        rsp_normal_residual = result.data.normal_residual;
        rsp_midpoint_residual = result.data.midpoint_residual;
        rsp_normal_recon = result.data.normal_recon;
        rsp_midpoint_recon = result.data.midpoint_recon;
        rsp_original = result.data.original;
        pred_map.vld = pred_vld;
        pred_rdy = pred_map.rdy;
        pred_map.data = '0;
        pred_map.data.block_index = pred_block;
        pred_map.data.pred_type = pred_type;
        left_recon.vld = left_vld;
        left_rdy = left_recon.rdy;
        left_recon.data = '0;
        left_recon.data.component = left_component;
        left_recon.data.sample = left_sample;
        line_resp.vld = line_resp_vld;
        line_resp.data = '0;
        line_resp.data.sample = line_resp_sample;
        line_resp_rdy = line_resp.rdy;
        orig_resp.vld = orig_resp_vld;
        orig_resp.data = '0;
        orig_resp.data.sample = orig_resp_sample;
        orig_resp_rdy = orig_resp.rdy;
        line_req_vld = line_req.vld;
        line_req.rdy = line_req_rdy;
        line_req_slice = line_req.data.slice_id;
        line_req_component = line_req.data.component;
        line_req_address = line_req.data.address;
        line_req_tag = line_req.data.tag;
        orig_req_vld = orig_req.vld;
        orig_req.rdy = orig_req_rdy;
        orig_req_slice = orig_req.data.slice_id;
        orig_req_component = orig_req.data.component;
        orig_req_address = orig_req.data.address;
        orig_req_tag = orig_req.data.tag;
        debug_predicted = dut.sample_predicted;
        debug_residual0 = dut.residual0_value;
        debug_pred_type = 32'(dut.pred_type);
        debug_clamp_iterations = dut.clamp_iterations;
    end

    dsce_pqr dut(.request(request), .result(result), .left_recon(left_recon),
                 .pred_map(pred_map), .line_req(line_req), .line_resp(line_resp),
                 .orig_req(orig_req), .orig_resp(orig_resp), .clk(clk), .rst_n(rst_n));
    defparam dut.PQR_NATIVE_420 = NATIVE_420;
endmodule
