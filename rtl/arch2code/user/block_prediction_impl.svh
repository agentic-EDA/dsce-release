// User-owned BlockPrediction implementation; included after generated declarations.
// Algorithm source: chronon/full/include/core_units.hpp BlockPredictionUnit and
// subc/block_prediction.c. The streaming mode processes returned samples
// while issuing subsequent requests. A pending map stalls arithmetic.
import dsce_case_config_pkg::*;

// The controller reads precisely one padded line before processing it.
localparam int unsigned BP_CAPACITY = MODEL_INTERNAL_WIDTH + 15;
localparam int unsigned BP_RANGE = 13;
localparam int unsigned BP_SIZE = 3;
localparam int unsigned BP_PRED_BLK_SIZE = 3;
localparam int unsigned BP_PADDING_LEFT = 5;
localparam int unsigned BP_NUM_COMPONENTS = MODEL_NUM_COMPONENTS;
localparam logic [2:0] BP_NUM_COMPONENTS_3 = 3'(MODEL_NUM_COMPONENTS);
localparam logic [12:0] BP_LINE_SIZE_13 = 13'(BP_CAPACITY);
localparam logic [12:0] BP_WIDTH_13 = 13'(MODEL_INTERNAL_WIDTH);
localparam logic [1:0] BP_LAST_CPNT = 2'(MODEL_NUM_COMPONENTS - 1);
localparam logic [1:0] BP_MAX_CPNT = DSC_NATIVE_420 != 0 ? 2'd1 : 2'(MODEL_NUM_COMPONENTS - 1);

logic active, awaiting, response_pending, pred_pending;
logic [2:0] cpnt_read;
logic [1:0] cpnt_proc;
logic [12:0] read_index, hpos;
logic [15:0] slice_id;
// Process only visible columns. One scalar read advances a per-component
// shift register; hpos gates stale taps at the beginning of each line.
localparam int BP_PLANES = DSC_NATIVE_420 != 0 ? 2 : BP_NUM_COMPONENTS;
// Matches line_store's previous-line clamp and restoration shift.
// Keep full-width samples for standalone response injection.
`ifdef DSCE_COMPACT_LINE_STORE
function automatic int bp_prev_bits();
    int bits;
    bits = DSC_LINEBUF_DEPTH;
    for (int c = 0; c < MODEL_NUM_COMPONENTS; ++c)
        if (MODEL_CPNT_DEPTH[c] > bits) bits = MODEL_CPNT_DEPTH[c];
    return bits;
endfunction
localparam int BP_PREV_BITS = bp_prev_bits();
`else
localparam int BP_PREV_BITS = 32;
`endif
`ifdef DSCE_BP_PIPE
// Stream visible columns in consumption order, independent of the
// response cursor. The ordered FIFOs can hold requests across map stalls.
if (BP_PLANES != 3 || MODEL_NUM_COMPONENTS != 3) begin : invalid_bp_stream
    $error("BP pipeline requires three active planes");
end
`else
logic [BP_PREV_BITS-1:0] lines [0:BP_PLANES*MODEL_INTERNAL_WIDTH-1];
`endif
logic [BP_RANGE-1:0][BP_PREV_BITS-1:0] history [0:BP_PLANES-1];
module_response_st command_response;
module_response_st init_response;
pred_map_st prediction;

// The SAD uses all 13 candidates for all components in parallel.
// Clear the packed state together; update one candidate vector per tick.
typedef logic [BP_RANGE-1:0][7:0] bp_errors_t;
bp_errors_t [BP_NUM_COMPONENTS-1:0] pred_err;
bp_errors_t [BP_NUM_COMPONENTS-1:0][BP_SIZE-1:0] last_err;
bp_errors_t bp_next_vector;
integer bp_count, last_edge_count;
logic edge_detected;

integer pred_err_next [0:BP_RANGE-1];
integer bp_sads [0:BP_RANGE-1];
integer recon_value, previous_value, pred_value, diff_value;
integer modified_abs_diff;
integer cursamp, pixel_mod_cnt;
integer sad3x1, min_pred;
integer bp_count_next, last_edge_next;
logic edge_next;
logic [7:0] selected_pred;
logic process_commit;


`ifdef DSCE_BP_TUPLE
// Only edge detection reduces across components within a pixel. Each
// candidate error and each horizontal history has a single plane owner.
if (BP_PREV_BITS != 9 || BP_PLANES != 3 || DSC_BITS_PER_COMPONENT != 8 ||
    DSC_CONVERT_RGB != 1 || DSC_NATIVE_420 != 0 || DSC_NATIVE_422 != 0)
    $error("Packed prediction requires three RGB888 lifting components");
bp_errors_t plane_sum [0:2];
wire [2:0] edge_hit;
// Advance only on returned columns. A stalled map or line response must
// freeze both counters. Keep division off the history-write path.
localparam int BP_INDEX_BITS = $clog2(MODEL_INTERNAL_WIDTH/3+1);
logic [1:0] bp_phase;
logic [BP_INDEX_BITS-1:0] bp_index;
always_ff @(posedge clk) begin
    if (!rst_n || (cmd.vld && cmd.rdy && cmd.data.opcode == 2)) begin
        bp_phase <= 0;
        bp_index <= 0;
    end else if (line_resp.vld && line_resp.rdy) begin
        bp_phase <= bp_phase == 2 ? 0 : bp_phase + 1'b1;
        if (bp_phase == 2) bp_index <= bp_index + 1'b1;
`ifdef VERILATOR
        assert (int'(bp_phase) == int'(hpos) % BP_PRED_BLK_SIZE);
        assert (int'(bp_index) == int'(hpos) / BP_PRED_BLK_SIZE);
`endif
    end
end
for (genvar c=0; c<3; ++c) begin : lanes
    localparam int SHIFT = MODEL_CPNT_DEPTH[c] - 7;
    localparam logic [8:0] MID = 9'd1 << (MODEL_CPNT_DEPTH[c] - 1);
    wire [8:0] reconstructed = line_resp.data.sample[c*9+:9];
    for (genvar k=0; k<BP_RANGE; ++k) begin : candidates
        wire [8:0] predicted = hpos > k ? history[c][k] : MID;
        wire [8:0] magnitude = reconstructed >= predicted ?
                reconstructed - predicted : predicted - reconstructed;
        wire [8:0] scaled = magnitude >> SHIFT;
        wire [5:0] clipped = scaled > 63 ? 6'd63 : scaled[5:0];
        // Each three-pixel group fits in eight bits (3 * 63).
        assign plane_sum[c][k] = (bp_phase == 0 ? 8'd0 : pred_err[c][k]) +
                                 {2'b0,clipped};
        if (k == 0) assign edge_hit[c] = magnitude > 32;
    end
end
always_comb begin
    edge_next = |edge_hit;
    last_edge_next = edge_next ? 0 : (hpos == 0 ? 11 : last_edge_count + 1);
    process_commit = bp_phase == 2;
end
`else
always_comb begin : bp_arithmetic_comb
    integer cv;
`ifdef DSCE_BP_PIPE
    recon_value = int'(BP_PREV_BITS'(line_resp.data.sample));
`else
    recon_value = int'(lines[int'(cpnt_proc) * MODEL_INTERNAL_WIDTH + int'(hpos)]);
`endif
    previous_value = 32'd1 << (MODEL_CPNT_DEPTH[cpnt_proc] - 1);
    if (hpos > 0)
        previous_value = int'(history[$clog2(BP_PLANES)'(cpnt_proc)][0]);

    diff_value = recon_value - previous_value;
    if (diff_value < 0)
        diff_value = -diff_value;
    edge_next = cpnt_proc == 0 ? 1'b0 : edge_detected;
    if (diff_value > (32 << (DSC_BITS_PER_COMPONENT - 8)))
        edge_next = 1'b1;

    last_edge_next = hpos == 0 ? 10 : last_edge_count;
    if (cpnt_proc == BP_MAX_CPNT)
        last_edge_next = edge_next ? 0 : last_edge_next + 1;

    cursamp = (int'(hpos) / BP_PRED_BLK_SIZE) % BP_SIZE;
    pixel_mod_cnt = int'(hpos) % BP_PRED_BLK_SIZE;
    for (cv = 0; cv < BP_RANGE; ++cv) begin
        pred_value = 32'd1 << (MODEL_CPNT_DEPTH[cpnt_proc] - 1);
        if (int'(hpos) > cv)
            pred_value = int'(history[$clog2(BP_PLANES)'(cpnt_proc)][cv]);
        diff_value = recon_value - pred_value;
        if (diff_value < 0)
            diff_value = -diff_value;
        modified_abs_diff = diff_value >> (MODEL_CPNT_DEPTH[cpnt_proc] - 7);
        if (modified_abs_diff > 63)
            modified_abs_diff = 63;
        pred_err_next[cv] = (pixel_mod_cnt == 0 ? 0 : int'(pred_err[cpnt_proc][cv])) +
                            modified_abs_diff;
        bp_next_vector[cv] = pred_err_next[cv][7:0];
    end

    process_commit = pixel_mod_cnt == BP_PRED_BLK_SIZE - 1 &&
                     cpnt_proc == BP_MAX_CPNT &&
                     (DSC_NATIVE_420 == 0 || cpnt_proc <= 1);
end

`endif
// last_err now includes the just-completed block. Score it on the
// existing pred_map drain cycle. No inputs change until the handshake.
always_comb begin : bp_score
    integer cv, block_pos, component_pos;
    for (cv = 0; cv < BP_RANGE; ++cv) begin
        bp_sads[cv] = 0;
        for (block_pos = 0; block_pos < BP_SIZE; ++block_pos) begin
            sad3x1 = 0;
            for (component_pos = 0; component_pos < BP_NUM_COMPONENTS; ++component_pos)
                sad3x1 += int'(last_err[component_pos][block_pos][cv]);
            bp_sads[cv] += sad3x1 > 511 ? 511 : sad3x1;
        end
        bp_sads[cv] = bp_sads[cv] >> 3;
    end

    // Compare all challengers in parallel. A lower index wins ties,
    // including candidate 0 (the default). Candidate 1 is not scored.
    min_pred = 0;
    for (cv = 2; cv <= 9; ++cv) begin
        automatic logic wins;
        wins = bp_sads[cv] < bp_sads[0];
        for (int other = 2; other <= 9; ++other)
            if ((other < cv && bp_sads[other] <= bp_sads[cv]) ||
                (other > cv && bp_sads[other] < bp_sads[cv]))
                wins = 0;
        if (wins) min_pred |= cv + 2;
    end
    bp_count_next = bp_count;
    if (DSC_BLOCK_PRED_ENABLE != 0 && prediction.block_index >= 3)
        bp_count_next = min_pred > 2 ? bp_count + 1 : 0;
    selected_pred = 8'd0;
    if (bp_count_next >= 3 && last_edge_count < 3)
        selected_pred = min_pred[7:0];
end

always_comb begin
    pred_map.vld = pred_pending;
    pred_map.data = prediction;
    pred_map.data.pred_type = selected_pred;
    resp.vld = (!active && response_pending && !pred_pending) ||
               (cmd.vld && cmd.rdy && cmd.data.opcode == 8'd1);
    init_response = '0;
    init_response.slice_id = cmd.data.slice_id;
    init_response.group_id = cmd.data.group_id;
    init_response.opcode = cmd.data.opcode;
    resp.data = response_pending ? command_response : init_response;
    cmd.rdy = !active && !response_pending && !pred_pending;

`ifdef DSCE_BP_PIPE
    line_req.vld = active && read_index < BP_WIDTH_13;
`else
    line_req.vld = active && !awaiting && !pred_pending &&
                   cpnt_read < BP_NUM_COMPONENTS_3 && read_index < BP_LINE_SIZE_13;
`endif
    line_req.data = '0;
    line_req.data.slice_id = slice_id;
    line_req.data.component = {5'd0, cpnt_read};
`ifdef DSCE_BP_PIPE
    line_req.data.address = 16'(read_index) + 16'(BP_PADDING_LEFT);
`else
    line_req.data.address = {3'd0, read_index};
`endif
    line_req.data.tag = 8'd1;
`ifdef DSCE_BP_PIPE
    line_resp.rdy = active && hpos < BP_WIDTH_13 && !pred_pending;
`else
    line_resp.rdy = active && awaiting && !pred_pending;
`endif
end

always_ff @(posedge clk) begin : bp_sequential
    if (!rst_n) begin
        active <= 1'b0;
        awaiting <= 1'b0;
        response_pending <= 1'b0;
        pred_pending <= 1'b0;
        cpnt_read <= '0;
        cpnt_proc <= '0;
        read_index <= '0;
        hpos <= '0;
        slice_id <= '0;
        command_response <= '0;
        prediction <= '0;
        bp_count <= 0;
        last_edge_count <= 0;
        edge_detected <= 1'b0;
        pred_err <= '0;
        last_err <= '0;
    end else begin
`ifdef DSCE_BP_PIPE
        if (line_req.vld && line_req.rdy) begin
`ifdef DSCE_BP_TUPLE
            read_index <= read_index + 1'b1;
`else
            if (cpnt_read == BP_NUM_COMPONENTS_3 - 1'b1) begin
                cpnt_read <= 0;
                read_index <= read_index + 1'b1;
            end else cpnt_read <= cpnt_read + 1'b1;
`endif
        end
`endif
        // 1. A queued prediction drains before any other unit activity.
        if (pred_pending) begin
            if (pred_map.rdy) begin
                bp_count <= bp_count_next;
                pred_pending <= 1'b0;
            end
        end else if (!active) begin
            // 2. Idle command/response handling.  A response send and a new
            // command accept are deliberately not combined in one tick.
            if (response_pending) begin
                if (resp.rdy)
                    response_pending <= 1'b0;
            end else if (cmd.vld && cmd.rdy) begin
                command_response <= '0;
                command_response.slice_id <= cmd.data.slice_id;
                command_response.group_id <= cmd.data.group_id;
                command_response.opcode <= cmd.data.opcode;
                if (cmd.data.opcode == 2) begin
                    slice_id <= cmd.data.slice_id;
                    cpnt_read <= '0;
                    cpnt_proc <= '0;
                    hpos <= '0;
                    read_index <= '0;
                    awaiting <= 1'b0;
                    active <= 1'b1;
                    // C++ fills lines with midpoints here.  Every element later
                    // consumed by processing is overwritten by the full bounded
                    // line-read phase, so resetting the data RAM is unnecessary.
                end else begin
                    response_pending <= !resp.rdy;
                    if (cmd.data.opcode == 1) begin
                        cpnt_read <= '0;
                        cpnt_proc <= '0;
                        hpos <= '0;
                        read_index <= '0;
                        awaiting <= 1'b0;
                        bp_count <= 0;
                        last_edge_count <= 0;
                        edge_detected <= 1'b0;
                        pred_err <= '0;
                        last_err <= '0;
                    end else begin
                        command_response.status <= 8'd2;
                    end
                end
            end
`ifndef DSCE_BP_PIPE
        end else if (awaiting) begin
            // 3. A request is outstanding: only its response can advance state.
            if (line_resp.vld && line_resp.rdy) begin
                if (int'(cpnt_read) < BP_PLANES && int'(read_index) >= BP_PADDING_LEFT &&
                    int'(read_index) < BP_PADDING_LEFT + MODEL_INTERNAL_WIDTH)
                    lines[int'(cpnt_read)*MODEL_INTERNAL_WIDTH + int'(read_index) - BP_PADDING_LEFT]
                        <= BP_PREV_BITS'(line_resp.data.sample);
                read_index <= read_index + 1'b1;
                awaiting <= 1'b0;
            end
        end else if (cpnt_read < BP_NUM_COMPONENTS_3) begin
            // 4. Component-major, address-minor previous-line reads.
            if (read_index < BP_LINE_SIZE_13) begin
                if (line_req.vld && line_req.rdy)
                    awaiting <= 1'b1;
            end else begin
                cpnt_read <= cpnt_read + 1'b1;
                read_index <= '0;
            end
`else
        end else if (hpos < BP_WIDTH_13 && !line_resp.vld) begin
            // No accepted response: preserve the recurrence and cursor.
`endif
        end else if (hpos < BP_WIDTH_13) begin
            // 5. Reference processing order is hpos outer, component inner.
            if (DSC_NATIVE_420 == 0 || cpnt_proc <= 1) begin
                if (hpos == 0) begin
                    bp_count <= 0;
                    last_err <= '0;
                end
`ifdef DSCE_BP_TUPLE
                for (int c=0; c<3; ++c) begin
                    history[c] <= {history[c][BP_RANGE-2:0],line_resp.data.sample[c*9+:9]};
                    pred_err[c] <= plane_sum[c];
                    // The score sums three independently clipped blocks.
                    // Shift all planes together so the oldest drops out
                    // without an indexed write or a modulo-three decoder.
                    if (process_commit) last_err[c] <= {last_err[c][BP_SIZE-2:0],plane_sum[c]};
                end
                last_edge_count <= last_edge_next;
`else
                // Shift one component as a single word, newest sample at index zero.
                history[$clog2(BP_PLANES)'(cpnt_proc)] <=
                    {history[$clog2(BP_PLANES)'(cpnt_proc)][BP_RANGE-2:0],
                     BP_PREV_BITS'(recon_value)};
                edge_detected <= edge_next;
                last_edge_count <= last_edge_next;
                pred_err[cpnt_proc] <= bp_next_vector;
                if (pixel_mod_cnt == BP_PRED_BLK_SIZE - 1)
                    last_err[cpnt_proc][cursamp] <= bp_next_vector;
`endif
                if (process_commit) begin
                    prediction <= '0;
                    prediction.slice_id <= slice_id;
`ifdef DSCE_BP_TUPLE
                    prediction.block_index <= 16'(bp_index);
`else
                    prediction.block_index <= 16'(int'(hpos) / BP_PRED_BLK_SIZE);
`endif
                    pred_pending <= 1'b1;
                end
            end
`ifdef DSCE_BP_TUPLE
            hpos <= hpos + 1'b1;
`else
            if (cpnt_proc == BP_LAST_CPNT) begin
                cpnt_proc <= '0;
                hpos <= hpos + 1'b1;
            end else begin
                cpnt_proc <= cpnt_proc + 1'b1;
            end
`endif
        end else begin
            // Completion follows the last pred_map drain, never precedes it.
            active <= 1'b0;
            response_pending <= 1'b1;
        end
    end
end
