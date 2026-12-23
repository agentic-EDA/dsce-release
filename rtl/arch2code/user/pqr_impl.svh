// User-owned PQR implementation; included after arch2code generated declarations.
// PqrUnit configuration is constant for a synthesized instance.  The full
// design's testbench wrapper and the dedicated module test wrapper override
// this parameter from the frozen case configuration.
parameter logic PQR_NATIVE_420 = 1'b0;

`ifdef DSCE_VECTOR_PQR
`include "../user/pqr_group.svh"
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
wire [1:0] tap_rd = request.data.unit[1:0], tap_wr = current_component[1:0];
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
    request_group_index = request.data.hpos / 16'd3;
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
wire [31:0] original_for_leaf = orig_resp.data.sample;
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
// left_recon.rdy is exactly rst_n. Reset already clears midpoint_value
// with priority, so do not route rst_n through the remainder datapath.
wire [31:0] midpoint_left = left_recon.vld &&
                            left_recon.data.component == {6'd0, current_component[1:0]} ? left_recon.data.sample :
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
    request.rdy = rst_n && state == PQR_IDLE;
    result.vld = rst_n && state == PQR_SEND;
    line_req.vld = 1'b0;
    orig_req.vld = 1'b0;
    line_resp.rdy = rst_n && awaiting_line;
`ifdef DSCE_PQR_BURST
    if (state == PQR_PREV || state == PQR_CURR)
        line_resp.rdy = rst_n;
`endif
`ifdef DSCE_PQR_CAPTURE
    orig_resp.rdy = rst_n && state == PQR_ORIG && !awaiting_orig;
`else
    orig_resp.rdy = rst_n && awaiting_orig;
`endif
    pred_map.rdy = rst_n;
    left_recon.rdy = rst_n;
    line_req.data = '0;
    orig_req.data = '0;
    line_req.data.slice_id = active_request.slice;
    orig_req.data.slice_id = active_request.slice;
    line_req.data.tag = 8'd1;
    orig_req.data.tag = 8'd0;
    line_req.data.component = state == PQR_PREV ? prev_component_value : current_component;
    orig_req.data.component = current_component;
    line_req.data.address = 16'd0;
    orig_req.data.address = active_request.hpos + 16'd5;
`ifdef DSCE_PQR_BURST
    // Reset suppresses transfers. Invalid payload need not be zero, so
    // keep reset out of the address and tag multiplexers.
    if (state == PQR_PREV || state == PQR_CURR) begin
        line_req.vld = rst_n && issue_index < 7;
        if (issue_index == 6) begin
            line_req.data.component = current_component;
            line_req.data.tag = 0;
            line_req.data.address = h_offset - 16'd1;
        end else begin
            line_req.data.address = h_offset - 16'd2 + {13'd0, issue_index};
        end
`else
    if (rst_n && state == PQR_PREV && !awaiting_line) begin
        line_req.vld = 1'b1;
        line_req.data.address = h_offset - 16'd2 + {13'd0, read_index};
    end else if (rst_n && state == PQR_CURR && !awaiting_line) begin
        line_req.vld = 1'b1;
        line_req.data.tag = 8'd0;
        line_req.data.address = h_offset - 16'd1;
`endif
    end else if (state == PQR_BLOCK && !awaiting_line) begin
        line_req.vld = rst_n;
        line_req.data.tag = 8'd0;
        line_req.data.address = block_address;
`ifdef DSCE_PQR_PREFETCH
    end
    // The original port is independent. Hold the response in its FIFO
    // until the predictor and midpoint registers have both been loaded.
    if (rst_n && !orig_issued && (state == PQR_PREV || state == PQR_CURR ||
                                state == PQR_BLOCK || state == PQR_ORIG)) begin
`else
    end else if (rst_n && state == PQR_ORIG && !awaiting_orig) begin
`endif
        orig_req.vld = 1'b1;
    end
    result.data = '0;
    result.data.slice = active_request.slice;
    result.data.hpos = active_request.hpos;
    result.data.vpos = active_request.vpos;
    result.data.sample = active_request.sample;
    result.data.unit = active_request.unit;
    result.data.qp = active_request.qp;
    result.data.normal_residual = normal_residual_value;
    result.data.midpoint_residual = midpoint_residual_value;
    result.data.normal_recon = normal_recon_value;
    result.data.midpoint_recon = midpoint_recon_value;
    result.data.original = original_value;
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
        if (pred_map.vld && pred_map.rdy && pred_map.data.block_index < 16'(PQR_GROUPS)) begin
            predictions[pred_map.data.block_index[PQR_GROUP_BITS-1:0]] <= pred_map.data.pred_type;
            predictions_valid[pred_map.data.block_index[PQR_GROUP_BITS-1:0]] <= 1'b1;
        end
        if (left_recon.vld && left_recon.rdy && left_recon.data.component < 8'd4)
            left_recon_values[left_recon.data.component[1:0]] <= left_recon.data.sample;
`ifdef DSCE_PQR_PREFETCH
        if (orig_req.vld && orig_req.rdy) orig_issued <= 1;
`endif
`ifdef DSCE_PQR_BURST
        if ((state == PQR_PREV || state == PQR_CURR) && line_req.vld && line_req.rdy)
            issue_index <= issue_index + 1'b1;
`endif
        if (request.vld && request.rdy) begin
`ifdef DSCE_PQR_PREFETCH
            orig_issued <= 0;
`endif
`ifdef DSCE_PQR_BURST
            issue_index <= 0;
`ifdef DSCE_PQR_TAPS
            if (request.data.sample != 0) issue_index <= 6;
            else if (request.data.hpos >= 3) issue_index <= 3;
`endif
`endif
            active_request <= request.data;
            current_qlevel <= request.data.qlevel;
            current_depth <= request.data.component_depth;
            current_component <= request.data.unit;
            if (last_slice != request.data.slice ||
`ifdef DSCE_VECTOR_PQR
                request.data.sample == 0) begin
`else
                (request.data.sample == 0 && request.data.unit == 0)) begin
`endif
                for (init_index = 0; init_index < 4; ++init_index) begin
                    residuals[init_index] <= '0;
                end
            end
            if (last_slice != request.data.slice) begin
                predictions_valid <= '0;
                for (init_index = 0; init_index < 4; ++init_index)
                    left_recon_values[init_index] <= 0;
            end
            last_slice <= request.data.slice;
            h_offset <= (request.data.hpos / 16'd3) * 16'd3 + 16'd5;
            pred_rvalid <= (last_slice == request.data.slice) &&
                           (request_group_index < 16'(PQR_GROUPS)) &&
                           predictions_valid[request_group_index[PQR_GROUP_BITS-1:0]];
            pred_hpos <= request.data.hpos;
            pred_vpos <= request.data.vpos;
            pred_unit <= request.data.unit;
            pred_pending <= 1'b1;
            curr_block <= 32'd1 << (request.data.component_depth - 8'd1);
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
            if (request.data.sample != 0) begin
                for (int i=0;i<6;++i)
                    prev_taps[i] <= 32'(raw_taps[tap_rd][i]);
                state <= PQR_CURR;
            end else begin
                if (request.data.hpos >= 3) begin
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
            if (line_req.vld && line_req.rdy) awaiting_line <= 1'b1;
`endif
            if (line_resp.vld && line_resp.rdy) begin
                prev_taps[read_index] <= line_resp.data.sample;
`ifdef DSCE_PQR_TAPS
                raw_taps[tap_wr][read_index] <= line_resp.data.sample[8:0];
`ifdef VERILATOR
                assert (line_resp.data.sample[31:9] == 0);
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
            if (line_req.vld && line_req.rdy) awaiting_line <= 1'b1;
`endif
            if (line_resp.vld && line_resp.rdy) begin
                for (int tap = 1; tap <= 4; ++tap)
                    prev_taps[tap] <= pqr_filter($signed(prev_taps[tap-1]),
                                                 $signed(prev_taps[tap]),
                                                 $signed(prev_taps[tap+1]), current_qlevel);
                curr_left <= line_resp.data.sample;
                if (block_address[5:0] == h_offset[5:0] - 6'd1)
                    curr_block <= line_resp.data.sample;
                awaiting_line <= 1'b0;
                state <= pred_type >= 8'd2 ? PQR_BLOCK : PQR_ORIG;
            end
        end else if (state == PQR_BLOCK) begin
            if (line_req.vld && line_req.rdy) awaiting_line <= 1'b1;
            if (awaiting_line && line_resp.vld && line_resp.rdy) begin
                curr_block <= line_resp.data.sample;
                // Preserve last-write priority when both addresses alias.
                if (block_address[5:0] == h_offset[5:0] - 6'd1)
                    curr_left <= line_resp.data.sample;
                awaiting_line <= 1'b0;
                state <= PQR_ORIG;
            end
        end else if (state == PQR_ORIG) begin
            // All line reads have committed. Capture the prefetched original
            // alongside prediction, isolating the input from quantization.
`ifdef DSCE_PQR_CAPTURE
            if (!awaiting_orig) begin
                if (orig_resp.vld && orig_resp.rdy) begin
                    original_value <= orig_resp.data.sample;
                    sample_predicted <= prediction_comb;
                    midpoint_value <= $signed(midpoint_from_leaf);
                    awaiting_orig <= 1'b1;
                end
            end else begin
`else
`ifdef DSCE_PQR_PREFETCH
            if (!awaiting_orig) begin
`else
            if (orig_req.vld && orig_req.rdy) begin
`endif
                sample_predicted <= prediction_comb;
                awaiting_orig <= 1'b1;
            end
            if (!(awaiting_orig && orig_resp.vld && orig_resp.rdy))
                midpoint_value <= $signed(midpoint_from_leaf);
            if (awaiting_orig && orig_resp.vld && orig_resp.rdy) begin
                original_value <= orig_resp.data.sample;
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
        end else if (state == PQR_SEND && result.rdy) begin
            state <= PQR_IDLE;
        end
    end
end
`ifdef DSCE_VECTOR_PQR
end : components
`endif
