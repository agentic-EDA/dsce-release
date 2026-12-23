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
    rdy_vld_if #(.data_t(pqr_request_st)) request();
    rdy_vld_if #(.data_t(pqr_result_st)) result();
    rdy_vld_if #(.data_t(pred_map_st)) pred_map();
    rdy_vld_if #(.data_t(left_recon_st)) left_recon();
    rdy_vld_if #(.data_t(line_read_req_st)) line_req(), orig_req();
    rdy_vld_if #(.data_t(line_read_resp_st)) line_resp(), orig_resp();

    assign request.vld = start_pixel;
    assign ready_inputs[lane] = request.rdy;
    always_comb begin
        request.data = group_req;
        request.data.hpos = pixel_x;
        request.data.sample = 8'(pixel);
        request.data.unit = 8'(lane);
        request.data.component_depth = 8'(MODEL_CPNT_DEPTH[lane]);
        if (lane != 0) request.data.qlevel = 8'(MODEL_QUANT_CHROMA[group_req.qp[3:0]]);
        line_resp.data = line_word;
        line_resp.data.sample = 32'(line_word.sample[lane*9+:9]);
        orig_resp.data = orig_word;
        orig_resp.data.sample = 32'(orig_word.sample[lane*9+:9]);
    end
    assign pred_map.vld = map_valid;
    assign pred_map.data = map_update;
    assign left_recon.vld = left_valid;
    assign left_recon.data = left_update;
    assign line_valid[lane] = line_req.vld;
    assign line_cmd[lane] = line_req.data;
    assign line_req.rdy = line_accept;
    assign line_resp.vld = line_return;
    assign line_ready[lane] = line_resp.rdy;
    assign orig_valid[lane] = orig_req.vld;
    assign orig_cmd[lane] = orig_req.data;
    assign orig_req.rdy = orig_accept;
    assign orig_resp.vld = orig_return;
    assign orig_ready[lane] = orig_resp.rdy;
    assign valid_results[lane] = result.vld;
    assign results[lane] = result.data;
    // Hold every lane until the complete vector transfers in ABI order.
    assign result.rdy = advance;
`ifdef VERILATOR
    always_ff @(posedge clk) if (rst_n) begin
        assert (line_req.vld == line_valid[0] && line_resp.rdy == line_ready[0]);
        assert (orig_req.vld == orig_valid[0] && orig_resp.rdy == orig_ready[0]);
        if (line_req.vld) assert (line_req.data.address == line_cmd[0].address &&
                                  line_req.data.tag == line_cmd[0].tag);
        if (orig_req.vld) assert (orig_req.data.address == orig_cmd[0].address);
    end
`endif
