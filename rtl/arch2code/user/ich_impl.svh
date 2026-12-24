// User-owned ICH implementation.  Algorithms mirror subc/ich.c; line reads
// and transaction ordering mirror the current Chronon IchUnit.
import dsce_case_config_pkg::*;

// The ICH update/lookup tasks are invoked only from the single always_ff in
// this module; Verilator reports their nonblocking assignments as a second
// writer.  Width conversions below are between the frozen 32-bit command ABI
// and the compact ICH tables; the dynamic differential enforces the ranges.
/* verilator lint_off MULTIDRIVEN */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off WIDTHTRUNC */
/* verilator lint_off WIDTHEXPAND */

localparam int ICH_SIZE = 32;
localparam int ICH_RESERVED = 25;
`ifdef DSCE_GROUP_ICH
if (DSC_CONVERT_RGB != 1 || INPUT_BITS_PER_COMPONENT != 8 || ICH_NUM_COMPONENTS != 3 ||
    DSC_NATIVE_422 != 0 || DSC_NATIVE_420 != 0 || DSC_SIMPLE_422 != 0) begin : invalid_rgb_group
    $error("grouped ICH requires RGB888");
end
`endif


typedef enum logic [2:0] {
    ICH_IDLE, ICH_PREV, ICH_CURR, ICH_ORIG, ICH_UPDATE, ICH_LOOKUP,
    ICH_ADVANCE, ICH_ADVANCE_PHASE
} ich_state_e;
ich_state_e ich_state;
ich_state_e ich_phase_saved;

logic [31:0] ich_valid;
logic [31:0] ich_history [0:3][0:ICH_SIZE-1];
// Preserve the complete read protocol, but only capture the taps
// selected by the request. PREV covers center+2 through center+8 in
// padded coordinates, CURR covers three updates, ORIG one lookup.
// Matches line_store's previous-line clamp and restoration shift.
// Keep full-width samples for standalone response injection.
`ifdef DSCE_COMPACT_LINE_STORE
function automatic int ich_prev_bits();
    int bits;
    bits = DSC_LINEBUF_DEPTH;
    for (int c = 0; c < MODEL_NUM_COMPONENTS; ++c)
        if (MODEL_CPNT_DEPTH[c] > bits) bits = MODEL_CPNT_DEPTH[c];
    return bits;
endfunction
localparam int ICH_PREV_BITS = ich_prev_bits();
`else
localparam int ICH_PREV_BITS = 32;
`endif
logic [ICH_PREV_BITS-1:0] ich_prev [0:3][0:6];
logic [31:0] ich_curr [0:3][0:2];
logic [31:0] ich_orig [0:3];
logic [31:0] ich_pixels [0:3];
logic [6:0]  ich_lookup_index;

module_command_st ich_request;
logic ich_is_first;
module_response_st ich_response;
module_response_st ich_init_response;
logic ich_response_pending;
integer ich_component;
integer ich_read_index;
logic ich_awaiting;

integer ich_i, ich_j;

function automatic integer ich_abs(input integer value);
    ich_abs = value < 0 ? -value : value;
endfunction

// Compact frame samples and reconstructed history are unsigned, at
// most 16 bits, including reversible chroma. The standalone ABI retains
// its original signed 32-bit distance for arbitrary injected samples.
function automatic integer ich_distance(input integer a, b);
`ifdef DSCE_COMPACT_LINE_STORE
    logic [15:0] x, y;
    begin
`ifdef VERILATOR
        if (|a[31:16] || |b[31:16])
            $fatal(1, "ICH distance requires compact unsigned samples");
`endif
        x = 16'(a);
        y = 16'(b);
        return x < y ? int'(y) - int'(x) : int'(x) - int'(y);
    end
`else
    return ich_abs(a - b);
`endif
endfunction

function automatic logic ich_first_line(input integer vpos);
    ich_first_line = (vpos == 0) ||
                     ((ICH_NATIVE_420 != 0) && (vpos == 1));
endfunction

function automatic integer ich_map_qp(input integer qp, input integer cpnt);
    integer qlevel;
    begin
        if ((cpnt % 3) == 0) begin
            qlevel = ICH_QUANT_TABLE_LUMA[qp];
        end else if ((ICH_NATIVE_420 != 0) && (cpnt == 1)) begin
            qlevel = ICH_QUANT_TABLE_LUMA[qp];
        end else begin
            qlevel = ICH_QUANT_TABLE_CHROMA[qp];
            if ((ICH_DSC_VERSION_MINOR == 2) &&
                (ICH_CPNT_BIT_DEPTH[0] == ICH_CPNT_BIT_DEPTH[1]))
                qlevel = qlevel > 0 ? qlevel - 1 : 0;
        end
        ich_map_qp = qlevel;
    end
endfunction

function automatic integer ich_max_qerr(input integer qp, input integer cpnt);
    integer qlevel;
    begin
        qlevel = ich_map_qp(qp, cpnt);
        ich_max_qerr = qlevel == 0 ? 0 : (1 << (qlevel - 1));
    end
endfunction

function automatic integer ich_center(input integer hpos);
    localparam int POS_BITS = ICH_SLICE_WIDTH < 3 ? 2 : $clog2(ICH_SLICE_WIDTH+1);
    logic [POS_BITS-1:0] bounded, group_index;
    integer center;
    begin
        // Positions outside the slice always select the same edge tap.
        // Bound the dividend before rounding down to a group of three.
        bounded = hpos < 0 ? '0 : POS_BITS'(hpos > ICH_SLICE_WIDTH ? ICH_SLICE_WIDTH : hpos);
        group_index = bounded / POS_BITS'(3);
        center = int'(group_index) * 3 + 1;
        if ((ICH_NATIVE_420 != 0) || (ICH_NATIVE_422 != 0)) begin
            if (center < 2) center = 2;
            if (center > ICH_SLICE_WIDTH - 3)
                center = ICH_SLICE_WIDTH - 3;
        end else begin
            if (center < 3) center = 3;
            if (center > ICH_SLICE_WIDTH - 4)
                center = ICH_SLICE_WIDTH - 4;
        end
        return center;
    end
endfunction

// Read just the padded coordinates consumed by each phase.
integer ich_lookup_center;
wire signed [31:0] ich_prev_start = ich_lookup_center + 2;
`ifdef DSCE_ICH_WINDOW
// Previous-line data is immutable within a row. The update opcode reads
// only current taps. Lookup centers normally advance by zero or three.
integer ich_cached_center, ich_cached_row;
logic ich_cache_valid, ich_tail_only;
wire signed [31:0] ich_next_center = ich_center($signed(cmd.data.arg0));
wire ich_same_row = ich_cache_valid && ich_cached_row == $signed(cmd.data.arg1);
wire ich_slide = ich_same_row && ich_next_center == ich_cached_center + 3;
wire signed [31:0] ich_refill = ich_prev_start + (ich_tail_only ? 4 : 0);
`else
wire signed [31:0] ich_refill = ich_prev_start;
`endif
wire signed [31:0] ich_curr_start = $signed(ich_request.arg0) + 2;
wire signed [31:0] ich_orig_start = $signed(ich_request.arg0) + 5;
`ifdef DSCE_ICH_PIPE
// Issue a component-major burst. Replies are ordered, so the receive
// cursor can lag behind without allocating tags or extra line read ports.
logic [1:0] issue_component;
logic [2:0] issue_tap;
`ifdef DSCE_LOOKAHEAD_ORIG
// Each update is followed by one lookup per visible pixel of this group.
// Reuse the ordered request and response FIFOs, including the short tail.
localparam int ICH_COL_BITS = $clog2(ICH_SLICE_WIDTH+1);
logic [ICH_COL_BITS-1:0] orig_column;
logic [1:0] orig_left;
`else
logic orig_sent;
`endif
wire [2:0] first_tap = ich_state == ICH_PREV && ich_tail_only ? 3'd4 : 3'd0;
wire [2:0] last_tap = ich_state == ICH_PREV ? 3'd6 : 3'd2;
`endif

// Return {component3,component2,component1,component0}.
function automatic [127:0] ich_lookup_pixels(input integer entry,
                                               input integer vpos);
    logic [127:0] p;
    integer offset;
    integer index;
    integer cpnt;
    logic first_line;
    begin
        if ((entry < 0) || (entry >= ICH_SIZE)) entry = 0;
        p = '0;
        first_line = ich_is_first;
        if ((first_line == 0) && (entry >= ICH_RESERVED)) begin
            offset = (entry - ICH_RESERVED + 1) >> 1;
            if (ICH_NATIVE_420 != 0) begin
                if ((entry - ICH_RESERVED) & 1) begin
                    index = offset + 1;
                    p[31:0] = 32'(ich_prev[0][index]);
                    p[63:32] = 32'(ich_prev[1][index]);
                    p[95:64] = 32'(ich_prev[2 + (vpos & 1)][index]);
                end else begin
                    p[31:0] = 32'(ich_prev[1][offset + 1]);
                    p[63:32] = 32'(ich_prev[0][offset + 2]);
                    p[95:64] = 32'(ich_prev[2 + (vpos & 1)][offset + 2]);
                end
            end else if (ICH_NATIVE_422 != 0) begin
                if ((entry - ICH_RESERVED) & 1) begin
                    index = offset + 1;
                    p[31:0] = 32'(ich_prev[0][index]);
                    p[63:32] = 32'(ich_prev[1][index]);
                    p[95:64] = 32'(ich_prev[2][index]);
                    p[127:96] = 32'(ich_prev[3][index]);
                end else begin
                    p[31:0] = 32'(ich_prev[3][offset + 1]);
                    p[63:32] = 32'(ich_prev[1][offset + 2]);
                    p[95:64] = 32'(ich_prev[2][offset + 2]);
                    p[127:96] = 32'(ich_prev[0][offset + 2]);
                end
            end else begin
                index = entry - ICH_RESERVED;
                p[31:0] = 32'(ich_prev[0][index]);
                p[63:32] = 32'(ich_prev[1][index]);
                p[95:64] = 32'(ich_prev[2][index]);
            end
        end else begin
            for (cpnt = 0; cpnt < 4; ++cpnt)
                if (cpnt < ICH_NUM_COMPONENTS)
                    p[cpnt*32 +: 32] = ich_history[cpnt][entry];
        end
        ich_lookup_pixels = p;
    end
endfunction

// The request decoder has already included vpos == 0 in ich_is_first.
function automatic logic ich_effective_valid(input integer entry);
    return ich_valid[entry] || ((entry >= ICH_RESERVED) && !ich_is_first);
endfunction

function automatic logic ich_scan_hit(input integer hpos,
                                         input integer vpos,
                                         input integer qp);
    logic [127:0] candidate;
    integer max_error [0:3];
    integer modified_qp;
    integer entry;
    integer cpnt;
    logic hit;
    logic [ICH_SIZE-1:0] hit_vector;
    integer difference;
    begin
        ich_scan_hit = 0;
        if ((hpos == 0) && (vpos == 0)) begin
            ich_scan_hit = 0;
        end else begin
            modified_qp = qp + 2;
            if (modified_qp > 2 * ICH_BITS_PER_COMPONENT - 1)
                modified_qp = 2 * ICH_BITS_PER_COMPONENT - 1;
            for (cpnt = 0; cpnt < 4; ++cpnt)
                max_error[cpnt] = ich_max_qerr(modified_qp, cpnt);
            // The function only reports whether any effective-valid entry
            // matches, so the serial first-hit chain can be replaced by 32
            // independent hit bits and a balanced OR.  Per-entry lookup,
            // QP saturation, component count and the absdiff > max_error
            // boundary are unchanged; the hpos/vpos == 0 case stays zero.
            hit_vector = '0;
            for (entry = 0; entry < ICH_SIZE; ++entry) begin
                if (ich_effective_valid(entry)) begin
                    candidate = ich_lookup_pixels(entry, vpos);
                    hit = 1;
                    for (cpnt = 0; cpnt < 4; ++cpnt) begin
                        if (cpnt < ICH_NUM_COMPONENTS) begin
                            difference = $signed(candidate[cpnt*32 +: 32]) -
                                         $signed(ich_orig[cpnt]);
                            if (ich_abs(difference) > max_error[cpnt]) hit = 0;
                        end
                    end
                    hit_vector[entry] = hit;
                end
            end
            ich_scan_hit = |hit_vector;
        end
    end
endfunction

// The final ORIG response is available one cycle before ADVANCE_PHASE.
// Save eight ordered subtree minima on that otherwise idle boundary.
typedef struct packed {
    logic signed [31:0] sad;
    logic [6:0] idx;
} ich_winner_t;
localparam int ICH_GROUP_SIZE = 4;

function automatic ich_winner_t ich_group_best(input integer first, vpos);
    logic [127:0] candidate;
    integer entry;
    integer level;
    integer index;
    integer sad_vec [0:ICH_GROUP_SIZE-1];
    integer idx_vec [0:ICH_GROUP_SIZE-1];
    integer weighted_sad;
    integer diff0, diff1, diff2, diff3;
    begin
        for (index = 0; index < ICH_GROUP_SIZE; ++index) begin
            entry = first + index;
            if (ich_effective_valid(entry)) begin
                candidate = ich_lookup_pixels(entry, vpos);
                diff0 = ich_distance($signed(candidate[31:0]), $signed(ich_orig[0]));
                diff1 = ich_distance($signed(candidate[63:32]), $signed(ich_orig[1]));
                diff2 = ich_distance($signed(candidate[95:64]), $signed(ich_orig[2]));
                diff3 = ich_distance($signed(candidate[127:96]), $signed(ich_orig[3]));
                if (ICH_NATIVE_422 != 0)
                    weighted_sad = 2*diff0 + diff1 +
                                   diff2 + 2*diff3;
                else if ((ICH_NATIVE_420 == 0) ||
                         (ICH_DSC_VERSION_MINOR == 1))
                    weighted_sad = 2*diff0 + diff1 + diff2;
                else
                    weighted_sad = diff0 + diff1 + diff2;
                sad_vec[index] = weighted_sad;
                idx_vec[index] = entry;
            end else begin
                sad_vec[index] = 1 << 30;
                idx_vec[index] = 99;
            end
        end
        // Balanced minimum tree over (sad, index).  The serial code updated
        // only on a strictly lower SAD, so the lowest index wins ties; the
        // tree keeps the left (lower-index) child on `<=`.  Invalid entries
        // use the serial sentinel 1<<30 / index 99; legal weighted SADs are
        // bounded by 6*(2**16-1) and can never reach the sentinel.
        for (level = ICH_GROUP_SIZE / 2; level >= 1; level = level / 2) begin
            for (index = 0; index < level; ++index) begin
                if (sad_vec[2*index] <= sad_vec[2*index+1]) begin
                    sad_vec[index] = sad_vec[2*index];
                    idx_vec[index] = idx_vec[2*index];
                end else begin
                    sad_vec[index] = sad_vec[2*index+1];
                    idx_vec[index] = idx_vec[2*index+1];
                end
            end
        end
        ich_group_best = {sad_vec[0], 7'(idx_vec[0])};
    end
endfunction

function automatic ich_winner_t ich_min(input ich_winner_t a, b);
    return $signed(a.sad) <= $signed(b.sad) ? a : b;
endfunction

wire ich_capture_best = ich_state == ICH_ADVANCE && ich_phase_saved == ICH_ORIG &&
                        ich_component + 1 == ICH_NUM_COMPONENTS;
for (genvar g = 0; g < ICH_SIZE/ICH_GROUP_SIZE; ++g) begin : ich_lane
    ich_winner_t best;
    always_ff @(posedge clk)
        if (ich_capture_best)
            best <= ich_group_best(g * ICH_GROUP_SIZE, $signed(ich_request.arg1));
end

// Working copies for the one-tick subc_ich_update() emulation.
logic [31:0] ich_w_hist [0:3][0:31];
logic [31:0] ich_w_valid;
integer ich_update_hpos_w;
integer ich_w_cleared, ich_w_updated;

// A move to the front shifts each entry up to and including the first
// invalid or matching slot. A prefix OR gives this mask directly, avoiding
// three cascaded priority encoders and index decoders per group update.
function automatic logic [ICH_SIZE-1:0] ich_shift_mask(input logic [1:0] sample);
    logic [ICH_SIZE-1:0] stop, shift;
    logic hit;
    begin
        stop = '0;
        for (int e = 0; e < ICH_SIZE; ++e) begin
            hit = ich_request.arg3 != 0;
            for (int c = 0; c < ICH_NUM_COMPONENTS; ++c)
                if (ich_w_hist[c][e] != ich_curr[c][sample])
                    hit = 0;
            stop[e] = !ich_w_valid[e] || hit ||
                      (e == ICH_RESERVED-1 && !ich_is_first);
        end
        // Bit zero is always inserted, even if the first slot matches.
        for (int e = 0; e < ICH_SIZE; ++e)
            shift[e] = !(|(stop & ((32'd1 << e) - 1)));
        return shift;
    end
endfunction

// Single-tick emulation of subc_ich_update(): three samples, sequential
// working state, then one register commit.  This is the finish tick of the
// Chronon Curr phase, so the response latency matches IchUnit exactly.
task automatic ich_update_all;
    integer s, cp, j;
    logic [ICH_SIZE-1:0] shift;
    begin
        ich_w_valid = ich_valid;
        for (cp = 0; cp < 4; ++cp)
            for (j = 0; j < ICH_SIZE; ++j)
                ich_w_hist[cp][j] = ich_history[cp][j];
        ich_w_cleared = 0;
        ich_w_updated = 0;
        for (s = 0; s < 3; ++s) begin
            ich_update_hpos_w = $signed(ich_request.arg0) + s;
            if ((ich_update_hpos_w == 0) &&
                (($signed(ich_request.arg1) == 0) || (ICH_MULTI_SLICE_PER_LINE != 0))) begin
                ich_w_valid = '0;
                ich_w_cleared = 1;
            end
            if (ich_update_hpos_w >= 3) begin
                shift = ich_shift_mask(s[1:0]);
                for (cp = 0; cp < 4; ++cp) begin
                    if (cp < ICH_NUM_COMPONENTS) begin
                        for (j = ICH_SIZE-1; j > 0; --j)
                            if (shift[j]) ich_w_hist[cp][j] = ich_w_hist[cp][j-1];
                        ich_w_hist[cp][0] = ich_curr[cp][s];
                    end
                end
                ich_w_valid = ich_w_valid | (shift & ~(shift >> 1));
                ich_w_valid[0] = 1'b1;
                ich_w_updated = ich_w_updated + 1;
            end
        end
        ich_valid <= ich_w_valid;
        for (cp = 0; cp < 4; ++cp)
            for (j = 0; j < ICH_SIZE; ++j)
                ich_history[cp][j] <= ich_w_hist[cp][j];
        ich_response.value0 <= 32'(ich_w_cleared);
        ich_response.value1 <= 32'(ich_w_updated);
        ich_response.value2 <= 0;
        ich_response_pending <= 1'b1;
        ich_state <= ICH_IDLE;
    end
endtask

// Declared before the task that reads them; SystemVerilog requires the
// declaration to precede any use, including inside automatic tasks.
logic ich_scan_hit_c;
wire ich_winner_t ich_round2 [0:3], ich_round3 [0:1];
for (genvar g = 0; g < 4; ++g) begin : ich_reduce
    assign ich_round2[g] = ich_min(ich_lane[2*g].best, ich_lane[2*g+1].best);
    if (g < 2) begin : level3
        assign ich_round3[g] = ich_min(ich_round2[2*g], ich_round2[2*g+1]);
    end
end
ich_winner_t ich_left, ich_right;
integer ich_pick_best_c;
logic [127:0] ich_picked_pixels_c;

task automatic ich_finish_lookup;
    begin
        if (!ich_is_first &&
            !(($signed(ich_request.arg0) == 0) && ($signed(ich_request.arg1) == 0)))
            ich_valid[31:25] <= '1;
        if (ich_scan_hit_c) begin
            ich_lookup_index <= 7'(ich_pick_best_c);
            for (ich_i = 0; ich_i < 4; ++ich_i)
                ich_pixels[ich_i] <= ich_picked_pixels_c[ich_i*32 +: 32];
        end
        ich_response.value0 <= 32'(ich_scan_hit_c);
        ich_response.value1 <= ich_scan_hit_c ? 32'(ich_pick_best_c) : 32'(ich_lookup_index);
`ifdef DSCE_GROUP_ICH
        // RGB888 fits in three unsigned nine-bit lanes. Misses retain
        // the old winner, just as the legacy follow-up opcode 4 does.
        for (int c=0; c<3; ++c)
            ich_response.value2[c*9+:9] <= ich_scan_hit_c ?
                ich_picked_pixels_c[c*32+:9] : ich_pixels[c][8:0];
`else
        ich_response.value2 <= ich_scan_hit_c ? ich_picked_pixels_c[31:0] : ich_pixels[0];
`endif
        ich_response_pending <= 1'b1;
        ich_state <= ICH_IDLE;
    end
endtask

function automatic integer ich_components_for(input ich_state_e state);
    ich_components_for = (state == ICH_PREV && ICH_NATIVE_420 != 0) ?
                         4 : ICH_NUM_COMPONENTS;
endfunction


// The threshold hit tests all entries independently of the SAD winner.
always_ff @(posedge clk)
    if (ich_capture_best)
        ich_scan_hit_c <= ich_scan_hit($signed(ich_request.arg0), $signed(ich_request.arg1),
                                       $signed(ich_request.arg2));

always_comb begin
    ich_left = ich_round3[0];
    ich_right = ich_round3[1];
    ich_pick_best_c = $signed(ich_left.sad) <= $signed(ich_right.sad) ?
                      int'(ich_left.idx) : int'(ich_right.idx);
    ich_picked_pixels_c = ich_lookup_pixels(ich_pick_best_c,
                                            $signed(ich_request.arg1));
end

always_comb begin
    commit.rdy = 1'b1;
`ifdef DSCE_ICH_TUPLE
    // Only queued update/lookup commands may replace a retiring reply.
    cmd.rdy = ich_state == ICH_IDLE && (!ich_response_pending ||
              (resp.rdy && cmd.vld && (cmd.data.opcode == 2 || cmd.data.opcode == 3)));
`else
    cmd.rdy = (ich_state == ICH_IDLE) && !ich_response_pending;
`endif
    resp.vld = ich_response_pending ||
               (cmd.vld && cmd.rdy && (cmd.data.opcode == 8'd1 || cmd.data.opcode == 8'd4));
    ich_init_response = '0;
    ich_init_response.slice_id = cmd.data.slice_id;
    ich_init_response.group_id = cmd.data.group_id;
    ich_init_response.opcode = cmd.data.opcode;
    if (cmd.data.opcode == 8'd4) begin
        ich_init_response.value0 = ich_pixels[1];
        ich_init_response.value1 = ich_pixels[2];
        ich_init_response.value2 = ich_pixels[3];
    end
    resp.data = ich_response_pending ? ich_response : ich_init_response;
    line_req.vld = 1'b0;
    orig_req.vld = 1'b0;
    line_req.data = '0;
    orig_req.data = '0;
    line_req.data.slice_id = ich_request.slice_id;
    orig_req.data.slice_id = ich_request.slice_id;
    line_req.data.component = 8'(ich_component);
    orig_req.data.component = 8'(ich_component);
    line_req.data.address = 16'(ich_read_index);
    orig_req.data.address = 16'(ich_read_index);
    line_req.data.tag = ich_state == ICH_PREV ? 8'd1 : 8'd0;
    orig_req.data.tag = 8'd0;
`ifdef DSCE_ICH_PIPE
    line_req.data.component = 8'(issue_component);
    line_req.data.address = 16'((ich_state == ICH_PREV ? ich_prev_start : ich_curr_start)
                                + int'(issue_tap));
    line_req.vld = (ich_state == ICH_PREV || ich_state == ICH_CURR) && issue_component < 3;
    line_resp.rdy = ich_state == ICH_PREV || ich_state == ICH_CURR;
    // The pixel port is independent. Its single packed response can
    // wait in the channel until all previous-line taps are available.
    orig_req.data.component = 0;
`ifdef DSCE_LOOKAHEAD_ORIG
    orig_req.data.address = 16'(orig_column) + 16'd5;
    orig_req.vld = |orig_left;
`else
    orig_req.data.address = 16'(ich_orig_start);
    orig_req.vld = (ich_state == ICH_PREV || ich_state == ICH_ORIG) && !orig_sent;
`endif
    orig_resp.rdy = ich_state == ICH_ORIG;
`else
    line_resp.rdy = ich_awaiting &&
                    ((ich_state == ICH_PREV) || (ich_state == ICH_CURR));
    orig_resp.rdy = ich_awaiting && (ich_state == ICH_ORIG);
    if (((ich_state == ICH_PREV) || (ich_state == ICH_CURR)) && !ich_awaiting)
        line_req.vld = 1'b1;
    if ((ich_state == ICH_ORIG) && !ich_awaiting)
        orig_req.vld = 1'b1;
`endif
end

wire ich_soft_reset = cmd.vld && cmd.rdy && (cmd.data.opcode == 8'd1);

always_ff @(posedge clk) begin
    if (!rst_n || ich_soft_reset) begin
        ich_state <= ICH_IDLE;
        ich_phase_saved <= ICH_IDLE;
        ich_valid <= '0;
        ich_response_pending <= 1'b0;
        ich_response <= '0;
        ich_request <= '0;
        ich_is_first <= 1'b1;
        ich_lookup_center <= 0;
`ifdef DSCE_ICH_WINDOW
        ich_cache_valid <= 0;
        ich_cached_center <= 0;
        ich_cached_row <= 0;
        ich_tail_only <= 0;
`endif
        ich_component <= 0;
        ich_read_index <= 0;
        ich_awaiting <= 1'b0;
        ich_lookup_index <= 0;
`ifdef DSCE_ICH_PIPE
        issue_component <= 0;
        issue_tap <= 0;
`ifdef DSCE_LOOKAHEAD_ORIG
        orig_column <= 0;
        orig_left <= 0;
`else
        orig_sent <= 0;
`endif
`endif
        for (ich_i = 0; ich_i < 4; ++ich_i) begin
            ich_pixels[ich_i] <= 0;
            for (ich_j = 0; ich_j < ICH_SIZE; ++ich_j)
                ich_history[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[ich_i];
        end
    end else begin
        if (resp.vld && resp.rdy) ich_response_pending <= 1'b0;
        if (cmd.vld && cmd.rdy) begin
            ich_response <= '0;
            ich_response.slice_id <= cmd.data.slice_id;
            ich_response.group_id <= cmd.data.group_id;
            ich_response.opcode <= cmd.data.opcode;
            case (cmd.data.opcode)
              8'd2, 8'd3: begin
                  ich_request <= cmd.data;
`ifdef DSCE_ICH_PIPE
                  issue_component <= 0;
                  issue_tap <= cmd.data.opcode == 3 && ich_slide ? 4 : 0;
`ifdef DSCE_LOOKAHEAD_ORIG
                  if (cmd.data.opcode == 2) begin
                      orig_column <= ICH_COL_BITS'(cmd.data.arg0);
                      orig_left <= cmd.data.arg0 > ICH_SLICE_WIDTH-3 ?
                                   2'(ICH_SLICE_WIDTH - cmd.data.arg0) : 2'd3;
                  end
`else
                  orig_sent <= 0;
`endif
`endif
                  ich_is_first <= ich_first_line($signed(cmd.data.arg1));
                  ich_lookup_center <= ich_center($signed(cmd.data.arg0));
                  ich_state <= ICH_PREV;
                  ich_component <= 0;
                  ich_read_index <= ich_center($signed(cmd.data.arg0)) + 2;
                  ich_awaiting <= 1'b0;
`ifdef DSCE_ICH_WINDOW
                  if (cmd.data.opcode == 2) begin
                      ich_state <= ICH_CURR;
                      ich_read_index <= $signed(cmd.data.arg0) + 2;
                  end else if (ich_first_line($signed(cmd.data.arg1)) ||
                               (ich_same_row && ich_next_center == ich_cached_center)) begin
                      ich_state <= ICH_ORIG;
                      ich_read_index <= $signed(cmd.data.arg0) + 5;
                  end else begin
                      ich_cached_row <= $signed(cmd.data.arg1);
                      ich_cached_center <= ich_next_center;
                      ich_cache_valid <= 1;
                      ich_tail_only <= ich_slide;
                      if (ich_slide) begin
                          for (int c=0; c<ICH_NUM_COMPONENTS; ++c)
                              for (int i=0; i<4; ++i) ich_prev[c][i] <= ich_prev[c][i+3];
                          ich_read_index <= ich_next_center + 6;
                      end
                  end
`endif
              end
              8'd4: begin
                  ich_response.value0 <= ich_pixels[1];
                  ich_response.value1 <= ich_pixels[2];
                  ich_response.value2 <= ich_pixels[3];
                  ich_response_pending <= !resp.rdy;
              end
              default: begin
                  ich_response.status <= 8'd2;
                  ich_response_pending <= 1'b1;
              end
            endcase
        end

`ifdef DSCE_ICH_PIPE
        if (line_req.vld && line_req.rdy) begin
            if (issue_tap == last_tap) begin
`ifdef DSCE_ICH_TUPLE
                issue_component <= 3;
`else
                issue_component <= issue_component + 1'b1;
`endif
                issue_tap <= first_tap;
            end else issue_tap <= issue_tap + 1'b1;
        end
`ifdef DSCE_LOOKAHEAD_ORIG
        if (orig_req.vld && orig_req.rdy) begin
            orig_column <= orig_column + 1'b1;
            orig_left <= orig_left - 1'b1;
        end
`else
        if (orig_req.vld && orig_req.rdy) orig_sent <= 1;
`endif
        if (line_resp.vld && line_resp.rdy) begin
`ifdef DSCE_ICH_TUPLE
            // All three planes share an address and return on the same
            // clock. Reuse PQR's three unsigned nine-bit lanes.
            for (int c=0; c<3; ++c) begin
                if (ich_state == ICH_PREV)
                    ich_prev[c][ich_read_index-ich_prev_start] <= line_resp.data.sample[c*9+:9];
                else
                    ich_curr[c][ich_read_index-ich_curr_start] <= 32'(line_resp.data.sample[c*9+:9]);
            end
            if (ich_read_index == (ich_state == ICH_PREV ? ich_prev_start+6 : ich_curr_start+2)) begin
                if (ich_state == ICH_PREV) ich_state <= ICH_ORIG;
                else begin
                    ich_phase_saved <= ICH_CURR;
                    ich_state <= ICH_ADVANCE_PHASE;
                end
            end else ich_read_index <= ich_read_index + 1;
`else
            if (ich_state == ICH_PREV)
                ich_prev[ich_component][ich_read_index-ich_prev_start] <= ICH_PREV_BITS'(line_resp.data.sample);
            else
                ich_curr[ich_component][ich_read_index-ich_curr_start] <= line_resp.data.sample;
            if (ich_read_index == (ich_state == ICH_PREV ? ich_prev_start+6 : ich_curr_start+2)) begin
                ich_read_index <= ich_state == ICH_PREV ? ich_refill : ich_curr_start;
                if (ich_component == 2) begin
                    ich_component <= 0;
                    if (ich_state == ICH_PREV) ich_state <= ICH_ORIG;
                    else begin
                        ich_phase_saved <= ICH_CURR;
                        ich_state <= ICH_ADVANCE_PHASE;
                    end
                end else ich_component <= ich_component + 1;
            end else ich_read_index <= ich_read_index + 1;
`endif
        end
        if (orig_resp.vld && orig_resp.rdy) begin
            for (int c=0; c<3; ++c)
                ich_orig[c] <= 32'(orig_resp.data.sample[c*9+:9]);
            ich_component <= 2;
            ich_phase_saved <= ICH_ORIG;
            ich_state <= ICH_ADVANCE;
        end
        if (ich_state == ICH_ADVANCE) ich_state <= ICH_ADVANCE_PHASE;
`else
        if (line_req.vld && line_req.rdy) ich_awaiting <= 1'b1;
        if (orig_req.vld && orig_req.rdy) ich_awaiting <= 1'b1;

        if (ich_awaiting && line_resp.vld && line_resp.rdy) begin
`ifdef DSCE_COMPACT_LINE_STORE
`ifdef VERILATOR
            if (|line_resp.data.sample[31:16])
                $fatal(1, "ICH compact line_resp sample exceeds unsigned 16 bits");
`endif
`endif
            if (ich_state == ICH_PREV) begin
                if (ich_read_index >= ich_lookup_center + 2 && ich_read_index <= ich_lookup_center + 8)
                    ich_prev[ich_component][ich_read_index - ich_lookup_center - 2] <= ICH_PREV_BITS'(line_resp.data.sample);
            end else begin
                for (int tap = 0; tap < 3; ++tap)
                    if (ich_read_index == $signed(ich_request.arg0) + 2 + tap)
                        ich_curr[ich_component][tap] <= line_resp.data.sample;
            end
            ich_awaiting <= 1'b0;
            if (ich_read_index == (ich_state == ICH_PREV ? ich_prev_start + 6 : ich_curr_start + 2)) begin
                // Chronon spends one tick incrementing the component index.
                ich_phase_saved <= ich_state;
                ich_state <= ICH_ADVANCE;
            end else begin
                ich_read_index <= ich_read_index + 1;
            end
        end

        if (ich_awaiting && orig_resp.vld && orig_resp.rdy) begin
`ifdef DSCE_COMPACT_LINE_STORE
`ifdef VERILATOR
            if (|orig_resp.data.sample[31:16])
                $fatal(1, "ICH compact orig_resp sample exceeds unsigned 16 bits");
`endif
`endif
            if (ich_read_index == $signed(ich_request.arg0) + 5)
                ich_orig[ich_component] <= orig_resp.data.sample;
            ich_awaiting <= 1'b0;
            ich_phase_saved <= ich_state;
            ich_state <= ICH_ADVANCE;
        end

        if (ich_state == ICH_ADVANCE) begin
            if (ich_component + 1 < ich_components_for(ich_phase_saved)) begin
                ich_component <= ich_component + 1;
                ich_read_index <= ich_phase_saved == ICH_PREV ? ich_refill :
                                  ich_phase_saved == ICH_CURR ? ich_curr_start : ich_orig_start;
                ich_state <= ich_phase_saved;
            end else begin
                ich_state <= ICH_ADVANCE_PHASE;
            end
        end
`endif

        if (ich_state == ICH_ADVANCE_PHASE) begin
            ich_component <= 0;
            ich_read_index <= ich_request.opcode == 2 ? ich_curr_start : ich_orig_start;
            case (ich_phase_saved)
              ICH_PREV: ich_state <= ich_request.opcode == 8'd2 ? ICH_CURR : ICH_ORIG;
              ICH_CURR: ich_update_all();
              ICH_ORIG: ich_finish_lookup();
              default: ich_state <= ICH_IDLE;
            endcase
        end
    end

    if (rst_n && ich_soft_reset) begin
        ich_response <= '0;
        ich_response.slice_id <= cmd.data.slice_id;
        ich_response.group_id <= cmd.data.group_id;
        ich_response.opcode <= cmd.data.opcode;
        ich_response_pending <= !resp.rdy;
    end
end
/* verilator lint_on WIDTHEXPAND */
/* verilator lint_on WIDTHTRUNC */
/* verilator lint_on UNUSEDSIGNAL */
/* verilator lint_on MULTIDRIVEN */
