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
localparam int ICH_LINE_SIZE = ICH_SLICE_WIDTH + 15;
localparam int ICH_LAST_READ = ICH_LINE_SIZE - 1;

typedef enum logic [2:0] {
    ICH_IDLE, ICH_PREV, ICH_CURR, ICH_ORIG, ICH_UPDATE, ICH_LOOKUP,
    ICH_ADVANCE, ICH_ADVANCE_PHASE
} ich_state_e;
ich_state_e ich_state;
ich_state_e ich_phase_saved;

logic [31:0] ich_valid;
logic [31:0] ich_history [0:3][0:ICH_SIZE-1];
logic [31:0] ich_prev [0:3][0:ICH_LINE_SIZE-1];
logic [31:0] ich_curr [0:3][0:ICH_LINE_SIZE-1];
logic [31:0] ich_orig [0:3][0:ICH_LINE_SIZE-1];
logic [31:0] ich_pixels [0:3];
logic [6:0]  ich_lookup_index;

module_command_st ich_request;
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
    integer center;
    begin
        center = (hpos / 3) * 3 + 1;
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

// The accepted request stays stable through PREV and ORIG. Capture the
// clamped center while reading PREV so the final lookup needs no division.
integer ich_lookup_center;

// Return {component3,component2,component1,component0}.
function automatic [127:0] ich_lookup_pixels(input integer entry,
                                               input integer center,
                                               input integer vpos);
    logic [127:0] p;
    integer offset;
    integer index;
    integer cpnt;
    logic first_line;
    begin
        if ((entry < 0) || (entry >= ICH_SIZE)) entry = 0;
        p = '0;
        first_line = ich_first_line(vpos);
        if ((first_line == 0) && (entry >= ICH_RESERVED)) begin
            offset = (entry - ICH_RESERVED + 1) >> 1;
            if (ICH_NATIVE_420 != 0) begin
                if ((entry - ICH_RESERVED) & 1) begin
                    index = center + offset - 2 + 5;
                    p[31:0] = ich_prev[0][index];
                    p[63:32] = ich_prev[1][index];
                    p[95:64] = ich_prev[2 + (vpos & 1)][index];
                end else begin
                    p[31:0] = ich_prev[1][center + offset - 2 + 5];
                    p[63:32] = ich_prev[0][center + offset - 1 + 5];
                    p[95:64] = ich_prev[2 + (vpos & 1)][center + offset - 1 + 5];
                end
            end else if (ICH_NATIVE_422 != 0) begin
                if ((entry - ICH_RESERVED) & 1) begin
                    index = center + offset - 2 + 5;
                    p[31:0] = ich_prev[0][index];
                    p[63:32] = ich_prev[1][index];
                    p[95:64] = ich_prev[2][index];
                    p[127:96] = ich_prev[3][index];
                end else begin
                    p[31:0] = ich_prev[3][center + offset - 2 + 5];
                    p[63:32] = ich_prev[1][center + offset - 1 + 5];
                    p[95:64] = ich_prev[2][center + offset - 1 + 5];
                    p[127:96] = ich_prev[0][center + offset - 1 + 5];
                end
            end else begin
                index = center + entry - ICH_RESERVED - 3 + 5;
                p[31:0] = ich_prev[0][index];
                p[63:32] = ich_prev[1][index];
                p[95:64] = ich_prev[2][index];
            end
        end else begin
            for (cpnt = 0; cpnt < 4; ++cpnt)
                if (cpnt < ICH_NUM_COMPONENTS)
                    p[cpnt*32 +: 32] = ich_history[cpnt][entry];
        end
        ich_lookup_pixels = p;
    end
endfunction

function automatic logic ich_effective_valid(input integer entry,
                                                 input integer hpos,
                                                 input integer vpos);
    begin
        ich_effective_valid = ich_valid[entry] ||
            ((entry >= ICH_RESERVED) && !ich_first_line(vpos) &&
             !((hpos == 0) && (vpos == 0)));
    end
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
                if (ich_effective_valid(entry, hpos, vpos)) begin
                    candidate = ich_lookup_pixels(entry, ich_lookup_center, vpos);
                    hit = 1;
                    for (cpnt = 0; cpnt < 4; ++cpnt) begin
                        if (cpnt < ICH_NUM_COMPONENTS) begin
                            difference = $signed(candidate[cpnt*32 +: 32]) -
                                         $signed(ich_orig[cpnt][hpos+5]);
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

function automatic integer ich_pick_best(input integer hpos, input integer vpos);
    logic [127:0] candidate;
    integer entry;
    integer level;
    integer index;
    integer left;
    integer right;
    integer sad_vec [0:ICH_SIZE-1];
    integer idx_vec [0:ICH_SIZE-1];
    integer weighted_sad;
    integer diff0, diff1, diff2, diff3;
    begin
        for (entry = 0; entry < ICH_SIZE; ++entry) begin
            if (ich_effective_valid(entry, hpos, vpos)) begin
                candidate = ich_lookup_pixels(entry, ich_lookup_center, vpos);
                diff0 = $signed(candidate[31:0]) - $signed(ich_orig[0][hpos+5]);
                diff1 = $signed(candidate[63:32]) - $signed(ich_orig[1][hpos+5]);
                diff2 = $signed(candidate[95:64]) - $signed(ich_orig[2][hpos+5]);
                diff3 = $signed(candidate[127:96]) - $signed(ich_orig[3][hpos+5]);
                if (ICH_NATIVE_422 != 0)
                    weighted_sad = 2*ich_abs(diff0) + ich_abs(diff1) +
                                   ich_abs(diff2) + 2*ich_abs(diff3);
                else if ((ICH_NATIVE_420 == 0) ||
                         (ICH_DSC_VERSION_MINOR == 1))
                    weighted_sad = 2*ich_abs(diff0) + ich_abs(diff1) + ich_abs(diff2);
                else
                    weighted_sad = ich_abs(diff0) + ich_abs(diff1) + ich_abs(diff2);
                sad_vec[entry] = weighted_sad;
                idx_vec[entry] = entry;
            end else begin
                sad_vec[entry] = 1 << 30;
                idx_vec[entry] = 99;
            end
        end
        // Balanced minimum tree over (sad, index).  The serial code updated
        // only on a strictly lower SAD, so the lowest index wins ties; the
        // tree keeps the left (lower-index) child on `<=`.  Invalid entries
        // use the serial sentinel 1<<30 / index 99; legal weighted SADs are
        // bounded by 6*(2**16-1) and can never reach the sentinel.
        for (level = ICH_SIZE / 2; level >= 1; level = level / 2) begin
            for (index = 0; index < level; ++index) begin
                left = 2 * index;
                right = 2 * index + 1;
                if (sad_vec[left] <= sad_vec[right]) begin
                    sad_vec[index] = sad_vec[left];
                    idx_vec[index] = idx_vec[left];
                end else begin
                    sad_vec[index] = sad_vec[right];
                    idx_vec[index] = idx_vec[right];
                end
            end
        end
        ich_pick_best = idx_vec[0];
    end
endfunction

function automatic integer ich_update_location(input integer sample_hpos);
    logic [127:0] candidate;
    integer reserved;
    integer entry;
    integer cpnt;
    integer location;
    logic selected;
    logic hit;
    begin
        reserved = ich_first_line($signed(ich_request.arg1)) ? ICH_SIZE : ICH_RESERVED;
        location = reserved - 1;
        selected = 0;
        for (entry = 0; entry < ICH_SIZE; ++entry) begin
            if ((entry < reserved) && !selected) begin
                if (!ich_valid[entry]) begin
                    location = entry;
                    selected = 1;
                end else begin
                    candidate = ich_lookup_pixels(entry, ich_center($signed(ich_request.arg2)),
                                                  $signed(ich_request.arg1));
                    hit = 1;
                    for (cpnt = 0; cpnt < 4; ++cpnt)
                        if ((cpnt < ICH_NUM_COMPONENTS) &&
                            (candidate[cpnt*32 +: 32] != ich_curr[cpnt][sample_hpos+2]))
                            hit = 0;
                    if (hit && (ich_request.arg3 != 0)) begin
                        location = entry;
                        selected = 1;
                    end
                end
            end
        end
        ich_update_location = location;
    end
endfunction

// Working copies for the one-tick subc_ich_update() emulation.
logic [31:0] ich_w_hist [0:3][0:31];
logic [31:0] ich_w_valid;
integer ich_update_hpos_w;
integer ich_w_cleared, ich_w_updated;

function automatic [127:0] ich_w_lookup_pixels(input integer entry,
                                                input integer hpos,
                                                input integer vpos);
    logic [127:0] p;
    integer center;
    integer offset;
    integer index;
    integer cpnt;
    logic first_line;
    begin
        if ((entry < 0) || (entry >= ICH_SIZE)) entry = 0;
        p = '0;
        first_line = ich_first_line(vpos);
        center = (hpos / 3) * 3 + 1;
        if ((ICH_NATIVE_420 != 0) || (ICH_NATIVE_422 != 0)) begin
            if (center < 2) center = 2;
            if (center > ICH_SLICE_WIDTH - 3)
                center = ICH_SLICE_WIDTH - 3;
        end else begin
            if (center < 3) center = 3;
            if (center > ICH_SLICE_WIDTH - 4)
                center = ICH_SLICE_WIDTH - 4;
        end
        if ((first_line == 0) && (entry >= ICH_RESERVED)) begin
            offset = (entry - ICH_RESERVED + 1) >> 1;
            if (ICH_NATIVE_420 != 0) begin
                if ((entry - ICH_RESERVED) & 1) begin
                    index = center + offset - 2 + 5;
                    p[31:0] = ich_prev[0][index];
                    p[63:32] = ich_prev[1][index];
                    p[95:64] = ich_prev[2 + (vpos & 1)][index];
                end else begin
                    p[31:0] = ich_prev[1][center + offset - 2 + 5];
                    p[63:32] = ich_prev[0][center + offset - 1 + 5];
                    p[95:64] = ich_prev[2 + (vpos & 1)][center + offset - 1 + 5];
                end
            end else if (ICH_NATIVE_422 != 0) begin
                if ((entry - ICH_RESERVED) & 1) begin
                    index = center + offset - 2 + 5;
                    p[31:0] = ich_prev[0][index];
                    p[63:32] = ich_prev[1][index];
                    p[95:64] = ich_prev[2][index];
                    p[127:96] = ich_prev[3][index];
                end else begin
                    p[31:0] = ich_prev[3][center + offset - 2 + 5];
                    p[63:32] = ich_prev[1][center + offset - 1 + 5];
                    p[95:64] = ich_prev[2][center + offset - 1 + 5];
                    p[127:96] = ich_prev[0][center + offset - 1 + 5];
                end
            end else begin
                index = center + entry - ICH_RESERVED - 3 + 5;
                p[31:0] = ich_prev[0][index];
                p[63:32] = ich_prev[1][index];
                p[95:64] = ich_prev[2][index];
            end
        end else begin
            for (cpnt = 0; cpnt < 4; ++cpnt)
                if (cpnt < ICH_NUM_COMPONENTS)
                    p[cpnt*32 +: 32] = ich_w_hist[cpnt][entry];
        end
        ich_w_lookup_pixels = p;
    end
endfunction

function automatic integer ich_w_update_location(input integer sample_hpos);
    integer reserved;
    integer entry;
    integer cpnt;
    integer location;
    logic selected;
    logic hit;
    begin
        reserved = ich_first_line($signed(ich_request.arg1)) ? ICH_SIZE : ICH_RESERVED;
        location = reserved - 1;
        selected = 0;
        for (entry = 0; entry < ICH_SIZE; ++entry) begin
            if ((entry < reserved) && !selected) begin
                if (!ich_w_valid[entry]) begin
                    location = entry;
                    selected = 1;
                end else begin
                    // Every scanned entry is below `reserved`, so the update
                    // lookup always reads the working history table: on the
                    // first line all 32 entries take the history branch, and on
                    // later lines reserved is ICH_RESERVED (25).  Comparing the
                    // history word directly removes the hpos/divide/clamp and
                    // previous-line address mux from this scan without changing
                    // the comparison it performs.
                    hit = 1;
                    for (cpnt = 0; cpnt < 4; ++cpnt)
                        if ((cpnt < ICH_NUM_COMPONENTS) &&
                            (ich_w_hist[cpnt][entry] != ich_curr[cpnt][sample_hpos+2]))
                            hit = 0;
                    if (hit && (ich_request.arg3 != 0)) begin
                        location = entry;
                        selected = 1;
                    end
                end
            end
        end
        ich_w_update_location = location;
    end
endfunction

// Single-tick emulation of subc_ich_update(): three samples, sequential
// working state, then one register commit.  This is the finish tick of the
// Chronon Curr phase, so the response latency matches IchUnit exactly.
task automatic ich_update_all;
    integer s, cp, j, loc;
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
                loc = ich_w_update_location(ich_update_hpos_w);
                for (cp = 0; cp < 4; ++cp) begin
                    if (cp < ICH_NUM_COMPONENTS) begin
                        for (j = ICH_SIZE-1; j > 0; --j)
                            if (j <= loc) ich_w_hist[cp][j] = ich_w_hist[cp][j-1];
                        ich_w_hist[cp][0] = ich_curr[cp][ich_update_hpos_w+2];
                    end
                end
                ich_w_valid[loc] = 1'b1;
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
integer ich_pick_best_c;
logic [127:0] ich_picked_pixels_c;

task automatic ich_finish_lookup;
    begin
        if (!ich_first_line($signed(ich_request.arg1)) &&
            !(($signed(ich_request.arg0) == 0) && ($signed(ich_request.arg1) == 0)))
            ich_valid[31:25] <= '1;
        if (ich_scan_hit_c) begin
            ich_lookup_index <= 7'(ich_pick_best_c);
            for (ich_i = 0; ich_i < 4; ++ich_i)
                ich_pixels[ich_i] <= ich_picked_pixels_c[ich_i*32 +: 32];
        end
        ich_response.value0 <= 32'(ich_scan_hit_c);
        ich_response.value1 <= ich_scan_hit_c ? 32'(ich_pick_best_c) : 32'(ich_lookup_index);
        ich_response.value2 <= ich_scan_hit_c ? ich_picked_pixels_c[31:0] : ich_pixels[0];
        ich_response_pending <= 1'b1;
        ich_state <= ICH_IDLE;
    end
endtask

function automatic integer ich_components_for(input ich_state_e state);
    ich_components_for = (state == ICH_PREV && ICH_NATIVE_420 != 0) ?
                         4 : ICH_NUM_COMPONENTS;
endfunction


always_comb begin
    ich_scan_hit_c = ich_scan_hit($signed(ich_request.arg0), $signed(ich_request.arg1),
                                  $signed(ich_request.arg2));
    ich_pick_best_c = ich_pick_best($signed(ich_request.arg0), $signed(ich_request.arg1));
    ich_picked_pixels_c = ich_lookup_pixels(ich_pick_best_c, ich_lookup_center,
                                            $signed(ich_request.arg1));
end

always_comb begin
    commit.rdy = 1'b1;
    cmd.rdy = (ich_state == ICH_IDLE) && !ich_response_pending;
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
    line_resp.rdy = ich_awaiting &&
                    ((ich_state == ICH_PREV) || (ich_state == ICH_CURR));
    orig_resp.rdy = ich_awaiting && (ich_state == ICH_ORIG);
    if (((ich_state == ICH_PREV) || (ich_state == ICH_CURR)) && !ich_awaiting)
        line_req.vld = 1'b1;
    if ((ich_state == ICH_ORIG) && !ich_awaiting)
        orig_req.vld = 1'b1;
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
        ich_lookup_center <= 0;
        ich_component <= 0;
        ich_read_index <= 0;
        ich_awaiting <= 1'b0;
        ich_lookup_index <= 0;
        for (ich_i = 0; ich_i < 4; ++ich_i) begin
            ich_pixels[ich_i] <= 0;
            for (ich_j = 0; ich_j < ICH_SIZE; ++ich_j)
                ich_history[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[ich_i];
            for (ich_j = 0; ich_j < ICH_LINE_SIZE; ++ich_j) begin
                ich_prev[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[ich_i];
                ich_curr[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[ich_i];
                ich_orig[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[ich_i];
            end
        end
    end else begin
        if (ich_state == ICH_PREV)
            ich_lookup_center <= ich_center($signed(ich_request.arg0));
        if (resp.vld && resp.rdy) ich_response_pending <= 1'b0;
        if (cmd.vld && cmd.rdy) begin
            ich_response <= '0;
            ich_response.slice_id <= cmd.data.slice_id;
            ich_response.group_id <= cmd.data.group_id;
            ich_response.opcode <= cmd.data.opcode;
            case (cmd.data.opcode)
              8'd2, 8'd3: begin
                  ich_request <= cmd.data;
                  ich_state <= ICH_PREV;
                  ich_component <= 0;
                  ich_read_index <= 0;
                  ich_awaiting <= 1'b0;
                  for (ich_i = 0; ich_i < 4; ++ich_i)
                      for (ich_j = 0; ich_j < ICH_LINE_SIZE; ++ich_j) begin
                          ich_prev[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[0];
                          ich_curr[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[0];
                          ich_orig[ich_i][ich_j] <= DERIVED_COMPONENT_INIT_VALUE[0];
                      end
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

        if (line_req.vld && line_req.rdy) ich_awaiting <= 1'b1;
        if (orig_req.vld && orig_req.rdy) ich_awaiting <= 1'b1;

        if (ich_awaiting && line_resp.vld && line_resp.rdy) begin
            if (ich_state == ICH_PREV)
                ich_prev[ich_component][ich_read_index] <= line_resp.data.sample;
            else
                ich_curr[ich_component][ich_read_index] <= line_resp.data.sample;
            ich_awaiting <= 1'b0;
            if (ich_read_index == ICH_LAST_READ) begin
                // Chronon spends one tick incrementing the component index.
                ich_phase_saved <= ich_state;
                ich_state <= ICH_ADVANCE;
            end else begin
                ich_read_index <= ich_read_index + 1;
            end
        end

        if (ich_awaiting && orig_resp.vld && orig_resp.rdy) begin
            ich_orig[ich_component][ich_read_index] <= orig_resp.data.sample;
            ich_awaiting <= 1'b0;
            if (ich_read_index == ICH_LAST_READ) begin
                ich_phase_saved <= ich_state;
                ich_state <= ICH_ADVANCE;
            end else begin
                ich_read_index <= ich_read_index + 1;
            end
        end

        if (ich_state == ICH_ADVANCE) begin
            if (ich_component + 1 < ich_components_for(ich_phase_saved)) begin
                ich_component <= ich_component + 1;
                ich_read_index <= 0;
                ich_state <= ich_phase_saved;
            end else begin
                ich_state <= ICH_ADVANCE_PHASE;
            end
        end

        if (ich_state == ICH_ADVANCE_PHASE) begin
            ich_component <= 0;
            ich_read_index <= 0;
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
