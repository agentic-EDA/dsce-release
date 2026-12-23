// One aligned request per RGB888 group. All components share the prediction
// map and tap addresses. Only the residual chain between pixels is serial.
import dsce_case_config_pkg::*;
if (PQR_NATIVE_420 || MODEL_UNITS_PER_GROUP != 3 || MODEL_CPNT_DEPTH[0] != 8 ||
    MODEL_CPNT_DEPTH[1] != 9 || MODEL_CPNT_DEPTH[2] != 9) begin : bad_vector
    $error("Vector PQR requires RGB888 converted to YCoCg");
end
pqr_request_st group_req;
logic busy;
logic [1:0] pixel, retire;
wire [2:0] valid_results, ready_inputs;
wire pqr_result_st results [0:2];
wire line_read_req_st line_cmd [0:2], orig_cmd [0:2];
wire [2:0] line_valid, orig_valid, line_ready, orig_ready;
wire start_pixel = busy && &ready_inputs;
wire advance = result.vld && result.rdy && retire == 2;
wire [15:0] pixel_x = group_req.hpos + 16'(pixel);
assign request.rdy = rst_n && !busy;
assign result.vld = &valid_results;
assign result.data = results[retire];
always_ff @(posedge clk) begin
    if (!rst_n) begin
        busy <= 0;
        pixel <= 0;
        retire <= 0;
    end else if (request.vld && request.rdy) begin
        group_req <= request.data;
        busy <= 1;
        pixel <= 0;
    end else if (advance) begin
        retire <= 0;
        if (pixel == 2 || pixel_x == 16'(MODEL_INTERNAL_WIDTH-1)) busy <= 0;
        else pixel <= pixel + 1'b1;
    end else if (result.vld && result.rdy) retire <= retire + 1'b1;
end

// Broadcast sideband updates and a single response containing three 9-bit
// samples. Lanes may take different numbers of clamp cycles after the reads.
assign pred_map.rdy = rst_n;
assign left_recon.rdy = rst_n;
wire map_valid = pred_map.vld, left_valid = left_recon.vld;
wire pred_map_st map_update = pred_map.data;
wire left_recon_st left_update = left_recon.data;
assign line_req.vld = line_valid[0];
assign line_req.data = line_cmd[0];
assign orig_req.vld = orig_valid[0];
assign orig_req.data = orig_cmd[0];
assign line_resp.rdy = line_ready[0];
assign orig_resp.rdy = orig_ready[0];
wire line_accept = line_req.rdy, orig_accept = orig_req.rdy;
wire line_return = line_resp.vld, orig_return = orig_resp.vld;
wire line_read_resp_st line_word = line_resp.data, orig_word = orig_resp.data;

for (genvar lane=0; lane<3; ++lane) begin : components
logic lane_request_vld, lane_request_rdy;
pqr_request_st lane_request_data;
logic lane_result_vld, lane_result_rdy;
pqr_result_st lane_result_data;
logic lane_pred_map_vld, lane_pred_map_rdy;
pred_map_st lane_pred_map_data;
logic lane_left_recon_vld, lane_left_recon_rdy;
left_recon_st lane_left_recon_data;
logic lane_line_req_vld, lane_line_req_rdy;
line_read_req_st lane_line_req_data;
logic lane_orig_req_vld, lane_orig_req_rdy;
line_read_req_st lane_orig_req_data;
logic lane_line_resp_vld, lane_line_resp_rdy;
line_read_resp_st lane_line_resp_data;
logic lane_orig_resp_vld, lane_orig_resp_rdy;
line_read_resp_st lane_orig_resp_data;

    assign lane_request_vld = start_pixel;
    assign ready_inputs[lane] = lane_request_rdy;
    always_comb begin
        lane_request_data = group_req;
        lane_request_data.hpos = pixel_x;
        lane_request_data.sample = 8'(pixel);
        lane_request_data.unit = 8'(lane);
        lane_request_data.component_depth = 8'(MODEL_CPNT_DEPTH[lane]);
        if (lane != 0) lane_request_data.qlevel = 8'(MODEL_QUANT_CHROMA[group_req.qp[3:0]]);
        lane_line_resp_data = line_word;
        lane_line_resp_data.sample = 32'(line_word.sample[lane*9+:9]);
        lane_orig_resp_data = orig_word;
        lane_orig_resp_data.sample = 32'(orig_word.sample[lane*9+:9]);
    end
    assign lane_pred_map_vld = map_valid;
    assign lane_pred_map_data = map_update;
    assign lane_left_recon_vld = left_valid;
    assign lane_left_recon_data = left_update;
    assign line_valid[lane] = lane_line_req_vld;
    assign line_cmd[lane] = lane_line_req_data;
    assign lane_line_req_rdy = line_accept;
    assign lane_line_resp_vld = line_return;
    assign line_ready[lane] = lane_line_resp_rdy;
    assign orig_valid[lane] = lane_orig_req_vld;
    assign orig_cmd[lane] = lane_orig_req_data;
    assign lane_orig_req_rdy = orig_accept;
    assign lane_orig_resp_vld = orig_return;
    assign orig_ready[lane] = lane_orig_resp_rdy;
    assign valid_results[lane] = lane_result_vld;
    assign results[lane] = lane_result_data;
    // Hold every lane until the complete vector transfers in ABI order.
    assign lane_result_rdy = advance;
`ifdef VERILATOR
    always_ff @(posedge clk) if (rst_n) begin
        assert (lane_line_req_vld == line_valid[0] && lane_line_resp_rdy == line_ready[0]);
        assert (lane_orig_req_vld == orig_valid[0] && lane_orig_resp_rdy == orig_ready[0]);
        if (lane_line_req_vld) assert (lane_line_req_data.address == line_cmd[0].address &&
                                  lane_line_req_data.tag == line_cmd[0].tag);
        if (lane_orig_req_vld) assert (lane_orig_req_data.address == orig_cmd[0].address);
    end
`endif
