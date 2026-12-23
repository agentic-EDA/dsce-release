// User-owned PQR implementation; included after arch2code generated declarations.
// PqrUnit configuration is constant for a synthesized instance.  The full
// design's testbench wrapper and the dedicated module test wrapper override
// this parameter from the frozen case configuration.
parameter logic PQR_NATIVE_420 = 1'b0;

`ifdef DSCE_VECTOR_PQR
`include "../user/pqr_group.svh"
`else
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
assign lane_request_vld = request.vld;
assign request.rdy = lane_request_rdy;
assign lane_request_data = request.data;
assign result.vld = lane_result_vld;
assign lane_result_rdy = result.rdy;
assign result.data = lane_result_data;
assign lane_pred_map_vld = pred_map.vld;
assign pred_map.rdy = lane_pred_map_rdy;
assign lane_pred_map_data = pred_map.data;
assign lane_left_recon_vld = left_recon.vld;
assign left_recon.rdy = lane_left_recon_rdy;
assign lane_left_recon_data = left_recon.data;
assign line_req.vld = lane_line_req_vld;
assign lane_line_req_rdy = line_req.rdy;
assign line_req.data = lane_line_req_data;
assign orig_req.vld = lane_orig_req_vld;
assign lane_orig_req_rdy = orig_req.rdy;
assign orig_req.data = lane_orig_req_data;
assign lane_line_resp_vld = line_resp.vld;
assign line_resp.rdy = lane_line_resp_rdy;
assign lane_line_resp_data = line_resp.data;
assign lane_orig_resp_vld = orig_resp.vld;
assign orig_resp.rdy = lane_orig_resp_rdy;
assign lane_orig_resp_data = orig_resp.data;
`endif
localparam logic [2:0] PQR_IDLE = 3'd0, PQR_PREV = 3'd1, PQR_CURR = 3'd2,
                       PQR_BLOCK = 3'd3, PQR_ORIG = 3'd4, PQR_CLAMP = 3'd5,
                       PQR_SEND = 3'd6;

pqr_request_st active_request;
logic [2:0] state, read_index;
logic [7:0] pred_type, current_qlevel, current_depth, current_component;
logic [15:0] h_offset, last_slice;
int signed block_index;
logic [31:0] original_value;
int signed midpoint_value;
int signed normal_residual_value, midpoint_residual_value;
int signed normal_recon_value, midpoint_recon_value;
// Every request collects exactly six previous-line taps and one or
// two current-line samples. Keep only this window until reconstruction.
logic [5:0][31:0] prev_taps;
`ifdef DSCE_PQR_TAPS
// The three samples address the same six raw taps per component.
// Retain the unfiltered values: prev_taps is filtered in place.
if (dsce_case_config_pkg::DSC_CONVERT_RGB != 1 || dsce_case_config_pkg::INPUT_BITS_PER_COMPONENT != 8 ||
    dsce_case_config_pkg::DSC_NATIVE_420 != 0 || dsce_case_config_pkg::DSC_NATIVE_422 != 0 || dsce_case_config_pkg::DSC_SIMPLE_422 != 0) begin : invalid_taps
    $error("PQR tap reuse requires RGB888");
end
`ifdef DSCE_VECTOR_PQR
// Each lane owns a single window. No component index mux is needed.
logic [5:0][8:0] raw_taps [0:0];
localparam int tap_rd = 0, tap_wr = 0;
`else
logic [5:0][8:0] raw_taps [0:2];
wire [1:0] tap_rd = lane_request_data.unit[1:0], tap_wr = current_component[1:0];
`endif
`endif
logic [31:0] curr_left, curr_block;
// Only samples zero and one feed the next prediction. Two unsigned
// 16-bit samples differ by at most 65535, including reversible chroma.
`ifdef DSCE_COMPACT_PQR
localparam int RES_BITS = 17;
`else
localparam int RES_BITS = 32;
`endif
logic [1:0][RES_BITS-1:0] residuals[0:3];
// In a configured frame the only writer is block_prediction, which emits
// floor(hpos / 3) for hpos < MODEL_INTERNAL_WIDTH. The standalone module
// and the dual-SRAM timing flow keep the full 2048-entry interface.
`ifdef DSCE_COMPACT_PQR
localparam int PQR_GROUPS = (dsce_case_config_pkg::MODEL_INTERNAL_WIDTH + 2) / 3;
logic [PQR_GROUPS-1:0][7:0] predictions;
`else
localparam int PQR_GROUPS = 2048;
logic [7:0] predictions[0:PQR_GROUPS-1];
`endif
localparam int PQR_GROUP_BITS = PQR_GROUPS > 1 ? $clog2(PQR_GROUPS) : 1;
// Validity bits stand in for the bulk zero-fill of the prediction cache.
// Reads of an invalid entry return zero, which is exactly the value the
// former 2048-element init loops wrote, so the cache never needs a bulk
// reset and can be inferred as a single-write-port RAM for G6.
logic [PQR_GROUPS-1:0] predictions_valid;
int signed left_recon_values[0:3];
logic [31:0] residual0_value, residual1_value;
logic awaiting_line, awaiting_orig;
`ifdef DSCE_PQR_CAPTURE
`ifndef DSCE_PQR_PREFETCH
initial $error("PQR capture requires original prefetch");
`endif
`endif
`ifdef DSCE_PQR_PREFETCH
logic orig_issued;
`endif
`ifdef DSCE_PQR_BURST
// Issue 0..5 for the previous row, 6 for current left. Responses
// remain ordered. Only the receive cursor modifies the tap banks.
logic [2:0] issue_index;
`endif
logic [31:0] prediction_comb, sample_predicted, midpoint_from_leaf;
logic [31:0] quant_normal, quant_midpoint, recon_normal, recon_midpoint;
logic [31:0] midpoint_size;
logic [7:0] max_residual_size;
logic [15:0] clamp_iterations;
integer init_index;

logic [15:0] request_group_index;
// One-cycle prediction-cache read pipeline.  predictions is a single-write,
// synchronous-read table so G6 can map it to a block RAM: the read address
// is presented on the request-accept edge and the captured data is used on
// the following edge. Even on a tap hit, the current-line response
// cannot arrive until after the prediction register has been updated.
logic [7:0] pred_rdata;
logic pred_rvalid;
logic pred_pending;
logic [15:0] pred_hpos;
logic [15:0] pred_vpos;
logic [7:0] pred_unit;
logic [7:0] pred_type_calc;
logic [31:0] pred_block_calc;
logic [7:0] prev_component_value;
logic [15:0] block_address;
always_comb begin
    pred_type_calc = (pred_vpos == 16'd0) ? 8'd1 :
                     (pred_rvalid ? pred_rdata : 8'd0);
    // load_model_config currently sets unit_ctype[i] = i.  Native 420
    // only changes chroma prediction and previous-line selection.
    if (PQR_NATIVE_420 && pred_unit == 8'd2)
        pred_type_calc = (pred_vpos <= 16'd1) ? 8'd1 : 8'd0;
    pred_block_calc = 32'(pred_hpos) + 4;
    if (pred_type_calc >= 8'd2)
        pred_block_calc = pred_block_calc - (32'(pred_type_calc) - 2);
end

always_comb begin
    request_group_index = lane_request_data.hpos / 16'd3;
end

always_comb begin
    prev_component_value = current_component;
    if (PQR_NATIVE_420 && current_component == 8'd2)
        prev_component_value = 8'd2 + {7'd0, active_request.vpos[0]};
    block_address = block_index < 0 ? 16'd0 : block_index[15:0];
    max_residual_size = current_depth - current_qlevel;
end

// Quantizer and normal-reconstruction results are sampled only when
// the original response fires. Keep the valid signal on the enables.
`ifdef DSCE_PQR_CAPTURE
wire [31:0] original_for_leaf = original_value;
`else
wire [31:0] original_for_leaf = lane_orig_resp_data.sample;
`endif

// The six previous-line reads are complete before the current-line
// response. Filter the four inner taps in place on that response edge.
// Keep signed 32-bit wrap and arithmetic shifts identical to the leaf.
function automatic int signed pqr_filter(input int signed a, b, c, input logic [7:0] q);
    int signed average, delta, low, high;
    begin
        // Prepare both clamp values alongside the filter sum. Decode
        // the negative power of two directly, avoiding a serial negate.
        high = q >= 1 && q <= 16 ? (32'sd1 <<< (q - 1)) : 0;
        low = q >= 1 && q <= 16 ? (-32'sd1 <<< (q - 1)) : 0;
        average = (a + 2*b + c + 2) >>> 2;
        delta = average - b;
        return delta < low ? b + low : delta > high ? b + high : average;
    end
endfunction

// Repository direct leaves are combinational; this unit owns all state.
dsce_sample_predict_direct #(.FILTERED(1'b1)) u_predict (
    .prev_m2(prev_taps[0]), .prev_m1(prev_taps[1]),
    .prev_0(prev_taps[2]), .prev_p1(prev_taps[3]),
    .prev_p2(prev_taps[4]), .prev_p3(prev_taps[5]),
    .curr_m1(curr_left), .curr_block(curr_block),
    .hpos(32'(active_request.hpos)), .pred_type(32'(pred_type)),
    .qlevel(32'(current_qlevel)), .cpnt_depth(32'(current_depth)),
    .residual0(residual0_value), .residual1(residual1_value), .out(prediction_comb));

// Keep the midpoint current during stalls. A simultaneous update to
// left_recon takes effect on the *next* cycle, just like the table write.
// lane_left_recon_rdy is exactly rst_n. Reset already clears midpoint_value
// with priority, so do not route rst_n through the remainder datapath.
wire [31:0] midpoint_left = lane_left_recon_vld &&
                            lane_left_recon_data.component == {6'd0, current_component[1:0]} ? lane_left_recon_data.sample :
                            left_recon_values[current_component[1:0]];
dsce_find_midpoint_direct u_midpoint (
    .cpnt_depth(32'(current_depth)),
    .left_recon(midpoint_left),
    .qlevel(32'(current_qlevel)), .out(midpoint_from_leaf));
// Fused normal quantize + reconstruct: compute e, e+offset and e-offset in
// parallel from original_for_leaf/sample_predicted instead of chaining three
// serial 32-bit carry-propagate adders.  All identities are bit-exact with
// dsce_quantize_residual_direct + dsce_pqr_reconstruct_direct for every
// 32-bit original/predicted and every 8-bit qlevel/depth (formally proven).
logic [31:0] norm_offset, norm_mask, norm_e, norm_e_pos, norm_e_neg, norm_e_sel, norm_e_cleared;
logic [15:0] norm_low_neg;
logic norm_is_pos, norm_nz, norm_round, norm_int_min;
logic signed [31:0] norm_shift_neg;
logic signed [33:0] norm_value;
logic [31:0] norm_max31;

always_comb begin
    if (current_qlevel >= 8'd2 && current_qlevel <= 8'd16)
        norm_offset = (32'd1 << (current_qlevel - 8'd1)) - 32'd1;
    else
        norm_offset = 32'd0;
    norm_mask = (current_qlevel <= 8'd16) ? ((32'd1 << current_qlevel[4:0]) - 32'd1) : 32'd0;
    norm_e = original_for_leaf - sample_predicted;
    norm_e_pos = original_for_leaf + norm_offset - sample_predicted;
    norm_e_neg = original_for_leaf - norm_offset - sample_predicted;
    norm_is_pos = $signed(norm_e) > 0;
    norm_e_sel = norm_is_pos ? norm_e_pos : norm_e_neg;
    norm_e_cleared = (current_qlevel <= 8'd16) ? (norm_e_sel & ~norm_mask) : 32'd0;
    norm_low_neg = norm_e_neg[15:0] & norm_mask[15:0];
    norm_nz = |norm_low_neg;
    norm_round = !norm_is_pos && norm_nz && (current_qlevel <= 8'd16);
    norm_int_min = (current_qlevel >= 8'd1 && current_qlevel <= 8'd16) && (norm_e_neg == 32'h8000_0000);
    norm_shift_neg = '0;
    if (current_qlevel > 8'd16)
        quant_normal = 32'd0;
    else if (norm_is_pos)
        quant_normal = $signed(norm_e_pos) >>> current_qlevel[4:0];
    else begin
        norm_shift_neg = $signed(norm_e_neg) >>> current_qlevel[4:0];
        quant_normal = norm_int_min ? (~norm_shift_neg + 32'd1)
                                    : (norm_shift_neg + {31'd0, norm_nz});
    end
    norm_value = 34'($signed(sample_predicted))
                 + 34'($signed(norm_e_cleared))
                 + (34'($signed({31'd0, norm_round})) <<< current_qlevel[4:0])
                 + {1'b0, (norm_int_min && !norm_is_pos), 32'd0};
    norm_max31 = (32'd1 << current_depth[4:0]) - 32'd1;
    if (norm_value < 0 || current_depth == 8'd0)
        recon_normal = 32'd0;
    else if (current_depth >= 8'd64)
        recon_normal = 32'hffff_ffff;
    else if (current_depth >= 8'd32)
        recon_normal = norm_value[31:0];
    else if (norm_value > 34'($signed(norm_max31)))
        recon_normal = norm_max31;
    else
        recon_normal = norm_value[31:0];
end

dsce_quantize_residual_direct u_quant_midpoint (
    .e(original_for_leaf-midpoint_value), .qlevel(32'(current_qlevel)), .out(quant_midpoint));
dsce_pqr_reconstruct_direct u_recon_midpoint (
    .predicted(midpoint_value), .residual(midpoint_residual_value),
    .qlevel(32'(current_qlevel)), .cpnt_depth(32'(current_depth)), .out(recon_midpoint));
dsce_find_residual_size_direct u_midpoint_size (.eq(midpoint_residual_value), .out(midpoint_size));

always_comb begin
    residual0_value = 32'($signed(residuals[active_request.unit[1:0]][0]));
    residual1_value = 32'($signed(residuals[active_request.unit[1:0]][1]));
    lane_request_rdy = rst_n && state == PQR_IDLE;
    lane_result_vld = rst_n && state == PQR_SEND;
    lane_line_req_vld = 1'b0;
    lane_orig_req_vld = 1'b0;
    lane_line_resp_rdy = rst_n && awaiting_line;
`ifdef DSCE_PQR_BURST
    if (state == PQR_PREV || state == PQR_CURR)
        lane_line_resp_rdy = rst_n;
`endif
`ifdef DSCE_PQR_CAPTURE
    lane_orig_resp_rdy = rst_n && state == PQR_ORIG && !awaiting_orig;
`else
    lane_orig_resp_rdy = rst_n && awaiting_orig;
`endif
    lane_pred_map_rdy = rst_n;
    lane_left_recon_rdy = rst_n;
    lane_line_req_data = '0;
    lane_orig_req_data = '0;
    lane_line_req_data.slice_id = active_request.slice;
    lane_orig_req_data.slice_id = active_request.slice;
    lane_line_req_data.tag = 8'd1;
    lane_orig_req_data.tag = 8'd0;
    lane_line_req_data.component = state == PQR_PREV ? prev_component_value : current_component;
    lane_orig_req_data.component = current_component;
    lane_line_req_data.address = 16'd0;
    lane_orig_req_data.address = active_request.hpos + 16'd5;
`ifdef DSCE_PQR_BURST
    // Reset suppresses transfers. Invalid payload need not be zero, so
    // keep reset out of the address and tag multiplexers.
    if (state == PQR_PREV || state == PQR_CURR) begin
        lane_line_req_vld = rst_n && issue_index < 7;
        if (issue_index == 6) begin
            lane_line_req_data.component = current_component;
            lane_line_req_data.tag = 0;
            lane_line_req_data.address = h_offset - 16'd1;
        end else begin
            lane_line_req_data.address = h_offset - 16'd2 + {13'd0, issue_index};
        end
`else
    if (rst_n && state == PQR_PREV && !awaiting_line) begin
        lane_line_req_vld = 1'b1;
        lane_line_req_data.address = h_offset - 16'd2 + {13'd0, read_index};
    end else if (rst_n && state == PQR_CURR && !awaiting_line) begin
        lane_line_req_vld = 1'b1;
        lane_line_req_data.tag = 8'd0;
        lane_line_req_data.address = h_offset - 16'd1;
`endif
    end else if (state == PQR_BLOCK && !awaiting_line) begin
        lane_line_req_vld = rst_n;
        lane_line_req_data.tag = 8'd0;
        lane_line_req_data.address = block_address;
`ifdef DSCE_PQR_PREFETCH
    end
    // The original port is independent. Hold the response in its FIFO
    // until the predictor and midpoint registers have both been loaded.
    if (rst_n && !orig_issued && (state == PQR_PREV || state == PQR_CURR ||
                                state == PQR_BLOCK || state == PQR_ORIG)) begin
`else
    end else if (rst_n && state == PQR_ORIG && !awaiting_orig) begin
`endif
        lane_orig_req_vld = 1'b1;
    end
    lane_result_data = '0;
    lane_result_data.slice = active_request.slice;
    lane_result_data.hpos = active_request.hpos;
    lane_result_data.vpos = active_request.vpos;
    lane_result_data.sample = active_request.sample;
    lane_result_data.unit = active_request.unit;
    lane_result_data.qp = active_request.qp;
    lane_result_data.normal_residual = normal_residual_value;
    lane_result_data.midpoint_residual = midpoint_residual_value;
    lane_result_data.normal_recon = normal_recon_value;
    lane_result_data.midpoint_recon = midpoint_recon_value;
    lane_result_data.original = original_value;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        state <= PQR_IDLE;
        active_request <= '0;
        read_index <= 3'd0;
        pred_type <= 8'd0;
        current_qlevel <= 8'd0;
        current_depth <= 8'd1;
        current_component <= 8'd0;
        h_offset <= 16'd5;
        block_index <= 0;
        last_slice <= 16'hffff;
        original_value <= 32'd0;
        sample_predicted <= 0;
        midpoint_value <= 0;
        normal_residual_value <= 0;
        midpoint_residual_value <= 0;
        normal_recon_value <= 0;
        midpoint_recon_value <= 0;
        clamp_iterations <= 16'd0;
        awaiting_line <= 1'b0;
        awaiting_orig <= 1'b0;
`ifdef DSCE_PQR_PREFETCH
        orig_issued <= 0;
`endif
`ifdef DSCE_PQR_BURST
        issue_index <= 0;
`endif
        pred_pending <= 1'b0;
        pred_rvalid <= 1'b0;
        pred_rdata <= 8'd0;
        predictions_valid <= '0;
        for (init_index = 0; init_index < 4; ++init_index) begin
            left_recon_values[init_index] <= 0;
            residuals[init_index] <= '0;
        end
    end else begin
        // Unconditional synchronous cache read keeps the RAM port free of a
        // read-enable signal (the data is only consumed under pred_pending).
        pred_rdata <= predictions[request_group_index[PQR_GROUP_BITS-1:0]];
        if (pred_pending) begin
            pred_type <= pred_type_calc;
            block_index <= $signed(pred_block_calc);
            pred_pending <= 1'b0;
        end
        if (lane_pred_map_vld && lane_pred_map_rdy && lane_pred_map_data.block_index < 16'(PQR_GROUPS)) begin
            predictions[lane_pred_map_data.block_index[PQR_GROUP_BITS-1:0]] <= lane_pred_map_data.pred_type;
            predictions_valid[lane_pred_map_data.block_index[PQR_GROUP_BITS-1:0]] <= 1'b1;
        end
        if (lane_left_recon_vld && lane_left_recon_rdy && lane_left_recon_data.component < 8'd4)
            left_recon_values[lane_left_recon_data.component[1:0]] <= lane_left_recon_data.sample;
`ifdef DSCE_PQR_PREFETCH
        if (lane_orig_req_vld && lane_orig_req_rdy) orig_issued <= 1;
`endif
`ifdef DSCE_PQR_BURST
        if ((state == PQR_PREV || state == PQR_CURR) && lane_line_req_vld && lane_line_req_rdy)
            issue_index <= issue_index + 1'b1;
`endif
        if (lane_request_vld && lane_request_rdy) begin
`ifdef DSCE_PQR_PREFETCH
            orig_issued <= 0;
`endif
`ifdef DSCE_PQR_BURST
            issue_index <= 0;
`ifdef DSCE_PQR_TAPS
            if (lane_request_data.sample != 0) issue_index <= 6;
            else if (lane_request_data.hpos >= 3) issue_index <= 3;
`endif
`endif
            active_request <= lane_request_data;
            current_qlevel <= lane_request_data.qlevel;
            current_depth <= lane_request_data.component_depth;
            current_component <= lane_request_data.unit;
            if (last_slice != lane_request_data.slice ||
`ifdef DSCE_VECTOR_PQR
                lane_request_data.sample == 0) begin
`else
                (lane_request_data.sample == 0 && lane_request_data.unit == 0)) begin
`endif
                for (init_index = 0; init_index < 4; ++init_index) begin
                    residuals[init_index] <= '0;
                end
            end
            if (last_slice != lane_request_data.slice) begin
                predictions_valid <= '0;
                for (init_index = 0; init_index < 4; ++init_index)
                    left_recon_values[init_index] <= 0;
            end
            last_slice <= lane_request_data.slice;
            h_offset <= (lane_request_data.hpos / 16'd3) * 16'd3 + 16'd5;
            pred_rvalid <= (last_slice == lane_request_data.slice) &&
                           (request_group_index < 16'(PQR_GROUPS)) &&
                           predictions_valid[request_group_index[PQR_GROUP_BITS-1:0]];
            pred_hpos <= lane_request_data.hpos;
            pred_vpos <= lane_request_data.vpos;
            pred_unit <= lane_request_data.unit;
            pred_pending <= 1'b1;
            curr_block <= 32'd1 << (lane_request_data.component_depth - 8'd1);
            original_value <= 32'd0;
            normal_residual_value <= 0;
            midpoint_residual_value <= 0;
            normal_recon_value <= 0;
            midpoint_recon_value <= 0;
            clamp_iterations <= 16'd0;
            read_index <= 3'd0;
            awaiting_line <= 1'b0;
            awaiting_orig <= 1'b0;
`ifdef DSCE_PQR_TAPS
            // SliceCtrl sends sample 0 for every component before samples
            // 1 and 2. A row always starts at hpos 0 with a full refill.
            if (lane_request_data.sample != 0) begin
                for (int i=0;i<6;++i)
                    prev_taps[i] <= 32'(raw_taps[tap_rd][i]);
                state <= PQR_CURR;
            end else begin
                if (lane_request_data.hpos >= 3) begin
                    for (int i=0;i<3;++i) begin
                        prev_taps[i] <= 32'(raw_taps[tap_rd][i+3]);
                        raw_taps[tap_rd][i] <= raw_taps[tap_rd][i+3];
                    end
                    read_index <= 3'd3;
                end
                state <= PQR_PREV;
            end
`else
            state <= PQR_PREV;
`endif
        end else if (state == PQR_PREV) begin
`ifndef DSCE_PQR_BURST
            if (lane_line_req_vld && lane_line_req_rdy) awaiting_line <= 1'b1;
`endif
            if (lane_line_resp_vld && lane_line_resp_rdy) begin
                prev_taps[read_index] <= lane_line_resp_data.sample;
`ifdef DSCE_PQR_TAPS
                raw_taps[tap_wr][read_index] <= lane_line_resp_data.sample[8:0];
`ifdef VERILATOR
                assert (lane_line_resp_data.sample[31:9] == 0);
`endif
`endif
                awaiting_line <= 1'b0;
                if (read_index == 3'd5) begin
                    read_index <= 3'd0;
                    state <= PQR_CURR;
                end else begin
                    read_index <= read_index + 3'd1;
                end
            end
        end else if (state == PQR_CURR) begin
`ifndef DSCE_PQR_BURST
            if (lane_line_req_vld && lane_line_req_rdy) awaiting_line <= 1'b1;
`endif
            if (lane_line_resp_vld && lane_line_resp_rdy) begin
                for (int tap = 1; tap <= 4; ++tap)
                    prev_taps[tap] <= pqr_filter($signed(prev_taps[tap-1]),
                                                 $signed(prev_taps[tap]),
                                                 $signed(prev_taps[tap+1]), current_qlevel);
                curr_left <= lane_line_resp_data.sample;
                if (block_address[5:0] == h_offset[5:0] - 6'd1)
                    curr_block <= lane_line_resp_data.sample;
                awaiting_line <= 1'b0;
                state <= pred_type >= 8'd2 ? PQR_BLOCK : PQR_ORIG;
            end
        end else if (state == PQR_BLOCK) begin
            if (lane_line_req_vld && lane_line_req_rdy) awaiting_line <= 1'b1;
            if (awaiting_line && lane_line_resp_vld && lane_line_resp_rdy) begin
                curr_block <= lane_line_resp_data.sample;
                // Preserve last-write priority when both addresses alias.
                if (block_address[5:0] == h_offset[5:0] - 6'd1)
                    curr_left <= lane_line_resp_data.sample;
                awaiting_line <= 1'b0;
                state <= PQR_ORIG;
            end
        end else if (state == PQR_ORIG) begin
            // All line reads have committed. Capture the prefetched original
            // alongside prediction, isolating the input from quantization.
`ifdef DSCE_PQR_CAPTURE
            if (!awaiting_orig) begin
                if (lane_orig_resp_vld && lane_orig_resp_rdy) begin
                    original_value <= lane_orig_resp_data.sample;
                    sample_predicted <= prediction_comb;
                    midpoint_value <= $signed(midpoint_from_leaf);
                    awaiting_orig <= 1'b1;
                end
            end else begin
`else
`ifdef DSCE_PQR_PREFETCH
            if (!awaiting_orig) begin
`else
            if (lane_orig_req_vld && lane_orig_req_rdy) begin
`endif
                sample_predicted <= prediction_comb;
                awaiting_orig <= 1'b1;
            end
            if (!(awaiting_orig && lane_orig_resp_vld && lane_orig_resp_rdy))
                midpoint_value <= $signed(midpoint_from_leaf);
            if (awaiting_orig && lane_orig_resp_vld && lane_orig_resp_rdy) begin
                original_value <= lane_orig_resp_data.sample;
`endif
                normal_residual_value <= $signed(quant_normal);
                midpoint_residual_value <= $signed(quant_midpoint);
                normal_recon_value <= $signed(recon_normal);
                if (active_request.sample < 2)
                    residuals[active_request.unit[1:0]][active_request.sample[0]] <= RES_BITS'(quant_normal);
                awaiting_orig <= 1'b0;
                state <= PQR_CLAMP;
            end
        end else if (state == PQR_CLAMP) begin
            if (midpoint_size <= {24'd0, max_residual_size}) begin
                midpoint_recon_value <= $signed(recon_midpoint);
                state <= PQR_SEND;
            end else begin
                midpoint_residual_value <= midpoint_residual_value > 0 ?
                                           midpoint_residual_value - 1 : midpoint_residual_value + 1;
                clamp_iterations <= clamp_iterations + 16'd1;
            end
        end else if (state == PQR_SEND && lane_result_rdy) begin
            state <= PQR_IDLE;
        end
    end
end
`ifdef DSCE_VECTOR_PQR
end : components
`endif
