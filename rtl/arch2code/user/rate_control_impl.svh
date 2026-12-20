// User-owned RateControlUnit implementation.  All arithmetic uses signed
// 32-bit temporaries, matching subc/rate_control.c.  The command response and
// QP broadcast are held until accepted; RC events are retained in a bounded
// FIFO until opcode 4 consumes them.
import dsce_case_config_pkg::*;

localparam int RC_SCALE_BINARY_POINT = 3;
localparam int RC_OFFSET_FRACTIONAL_BITS = 11;
localparam int RC_EVENT_DEPTH = 64;
localparam int RC_MAX_NEW_EVENTS = 16;
localparam logic [7:0] RC_EV_CHUNK_COMPLETE = 1;
localparam logic [7:0] RC_EV_VBR_CLAMP = 2;
localparam logic [7:0] RC_EV_RCB_OVERFLOW = 3;
localparam logic [7:0] RC_EV_RC_MODEL_OVERFLOW = 4;
localparam logic [7:0] RC_EV_CBR_UNDERFLOW = 5;
localparam logic [7:0] RC_EV_SECOND_OFFSET_APPLIED = 6;
localparam logic [7:0] RC_EV_OFFSET_CLAMP_ENABLE = 7;
localparam logic [7:0] RC_EV_SCALE_INCREMENT_START = 8;

// In this configuration a complete chunk requires no padding. Both
// opcode 7 and the group update consume exactly RC_PIXEL_BITS per pixel.
localparam int RC_PIXEL_BITS = RC_BITS_PER_PIXEL >>> 4;
localparam bit RC_ALIGNED_CBR = RC_VBR_ENABLE == 0 && RC_SLICE_WIDTH >= 3 &&
    (RC_BITS_PER_PIXEL & 15) == 0 && RC_PIXEL_BITS * RC_SLICE_WIDTH == RC_CHUNK_SIZE * 8;

// In the compact frame the controller issues one RC update per group
// and initializes RC at the start of every slice. Scale starts at 0,
// can load INITIAL_SCALE or 9, decrements only above 8 and advances at
// most once per group. The adjustment counter starts at 0 or 1.
`ifdef DSCE_COMPACT_LINE_STORE
localparam longint RC_GROUPS = ((64'(MODEL_INTERNAL_WIDTH) + 2) / 3) * MODEL_SLICE_HEIGHT;
localparam longint RC_SCALE_MAX = RC_GROUPS + (RC_INITIAL_SCALE_VALUE > 9 ?
                                             64'(RC_INITIAL_SCALE_VALUE) : 64'd9);
localparam int RC_SCALE_BITS = $clog2(RC_SCALE_MAX + 1);
localparam int RC_COUNTER_BITS = $clog2(RC_GROUPS + 2);
`else
localparam int RC_SCALE_BITS = 32;
localparam int RC_COUNTER_BITS = 32;
`endif

// subc_rc_state_t
int signed rc_buffer_fullness, rc_bpg_frac_accum, rc_num_bits_chunk;
int signed rc_chunk_pixel_times, rc_chunk_count, rc_bits_clamped;
int signed rc_xform_offset, rc_throttle_frac;
logic [RC_SCALE_BITS-1:0] rc_current_scale;
logic [RC_COUNTER_BITS-1:0] rc_scale_adjust_counter;
int signed rc_prev_range, rc_size_group;
int signed rc_st_qp, rc_prev_qp, rc_coded_group_size;
int signed rc_pixel_count, rc_delay_debit, rc_second_offset_applied;
int signed rc_offset_clamp_enable, rc_scale_increment_start;
int signed rc_bit_save_mode, rc_mpp_state, rc_error_occurred;

// subc_rc_group_t fields written by opcode 5
int signed rc_group_rc_size_unit [0:3];
int signed rc_group_predicted_size [0:3];
int signed rc_group_midpoint_selected [0:3];
int signed rc_group_ich_selected, rc_group_first_flat;
int signed rc_group_vpos, rc_group_size;

module_response_st rc_response, rc_response_next;
qp_broadcast_st rc_qp_response, rc_qp_response_next;
logic rc_response_pending, rc_qp_pending, rc_pop_event;
logic rc_command_accept;

// The 64-slot queue reserves a complete batch before accepting opcode 3.
// The occupancy includes 64. Only the two addresses wrap modulo 64.
localparam int RC_PTR_BITS = $clog2(RC_EVENT_DEPTH);
logic [RC_PTR_BITS-1:0] rc_event_head, rc_event_tail;
logic [RC_PTR_BITS:0] rc_event_count;
logic [7:0] rc_new_event_type [0:RC_MAX_NEW_EVENTS-1];
int signed rc_new_event_value [0:RC_MAX_NEW_EVENTS-1];
logic [4:0] rc_new_event_count;

// Blocking next-state temporaries.
int signed rc_n_buffer_fullness, rc_n_bpg_frac_accum, rc_n_num_bits_chunk;
int signed rc_n_chunk_pixel_times, rc_n_chunk_count, rc_n_bits_clamped;
int signed rc_n_xform_offset, rc_n_throttle_frac, rc_n_current_scale;
int signed rc_n_scale_adjust_counter, rc_n_prev_range, rc_n_size_group;
int signed rc_n_st_qp, rc_n_prev_qp, rc_n_coded_group_size;
int signed rc_n_pixel_count, rc_n_delay_debit, rc_n_second_offset_applied;
int signed rc_n_offset_clamp_enable, rc_n_scale_increment_start;
int signed rc_n_bit_save_mode, rc_n_mpp_state, rc_n_error_occurred;

integer rc_init_index, rc_loop;

// Consecutive events stripe across banks. Rotate the incoming batch
// by the tail column, carrying wrapped columns into the next row.
localparam int RC_ROWS = RC_EVENT_DEPTH / RC_MAX_NEW_EVENTS;
wire [39:0] rc_heads [0:RC_MAX_NEW_EVENTS-1];
for (genvar b = 0; b < RC_MAX_NEW_EVENTS; ++b) begin : event_bank
    logic [39:0] entries [0:RC_ROWS-1];
    wire [3:0] lane = 4'(b) - rc_event_tail[3:0];
    wire [1:0] row = rc_event_tail[5:4] + 2'(b < int'(rc_event_tail[3:0]));
    assign rc_heads[b] = entries[rc_event_head[5:4]];
    always_ff @(posedge clk)
        if (rst_n && rc_command_accept && int'(lane) < int'(rc_new_event_count))
            entries[row] <= {rc_new_event_type[lane], rc_new_event_value[lane]};
end

task automatic rc_emit(input logic [7:0] event_type, input int signed event_value);
    begin
        if (int'(rc_new_event_count) < RC_MAX_NEW_EVENTS) begin
            rc_new_event_type[rc_new_event_count[3:0]] = event_type;
            rc_new_event_value[rc_new_event_count[3:0]] = event_value;
            rc_new_event_count = rc_new_event_count + 5'd1;
        end
    end
endtask

// Temporary values for each inlined RemoveBitsEncoderBuffer step.
int signed rc_drain_pixels;
int signed rc_consumed_bits, rc_adjustment_bits, rc_chunk_bytes;

function automatic int signed rc_force_mpp;
    int signed max_bits_per_group, adj_fullness, bug_fix_condition;
    begin
        max_bits_per_group = (3 * RC_BITS_PER_PIXEL + 15) >>> 4;
        adj_fullness = rc_buffer_fullness;
        bug_fix_condition = (RC_BITS_PER_PIXEL * RC_SLICE_WIDTH) & 15;
        if ((bug_fix_condition != 0 &&
             rc_num_bits_chunk + max_bits_per_group + 8 == RC_CHUNK_SIZE * 8) ||
            rc_num_bits_chunk + max_bits_per_group + 8 > RC_CHUNK_SIZE * 8) begin
            adj_fullness = adj_fullness - 8;
            if (adj_fullness < max_bits_per_group - RC_UNITS_PER_GROUP)
                return 1;
        end else if (RC_VBR_ENABLE == 0 && rc_pixel_count >= RC_INITIAL_XMIT_DELAY) begin
            if (adj_fullness < max_bits_per_group - RC_UNITS_PER_GROUP)
                return 1;
        end
        return 0;
    end
endfunction

// Combinational calculation temporaries.
// The delay term for the next CalcFullnessOffset depends only on the
// post-update pixel count and the advance of this command. Opcode 7 drains
// bits without advancing that count. Store the term off the event path.
function automatic int signed rc_delay_term(input int signed pixels, advance);
    int signed n;
    begin
        n = pixels == 0 ? 3 : advance;
        if (RC_INITIAL_XMIT_DELAY - pixels < n)
            n = RC_INITIAL_XMIT_DELAY - pixels;
        return (RC_BITS_PER_PIXEL * n) <<< (RC_OFFSET_FRACTIONAL_BITS - 4);
    end
endfunction

// CalcFullnessOffset has only three row classes. Prepare the model
// contribution at the preceding update so the next command only selects
// a word before multiplication. A new command may arrive every cycle.
function automatic int signed rc_prepare_offset(
    input int signed row_class, xform, fraction, pixels, debit, clamped, second_applied);
    int signed increment, next_offset;
    begin
        increment = row_class == 0 ? -(RC_FIRST_LINE_BPG_OFS <<< RC_OFFSET_FRACTIONAL_BITS) :
                                     RC_NFL_BPG_OFFSET;
        if (row_class == 1) begin
            increment -= RC_SECOND_LINE_BPG_OFS <<< RC_OFFSET_FRACTIONAL_BITS;
            if (second_applied == 0)
                xform -= RC_SECOND_LINE_OFS_ADJ;
        end else
            increment += RC_NSL_BPG_OFFSET;
        if (pixels < RC_INITIAL_XMIT_DELAY)
            increment -= debit;
        next_offset = xform + ((fraction + increment + RC_SLICE_BPG_OFFSET) >>>
                              RC_OFFSET_FRACTIONAL_BITS);
        if (clamped != 0 && next_offset > RC_FINAL_OFFSET)
            next_offset = RC_FINAL_OFFSET;
        return next_offset;
    end
endfunction

for (genvar r = 0; r < 3; ++r) begin : rc_row
    int signed xform;
    wire signed [31:0] model_offset = xform - RC_MODEL_SIZE;
    always_ff @(posedge clk)
        if (!rst_n)
            xform <= rc_prepare_offset(r, RC_INITIAL_OFFSET + RC_SECOND_LINE_OFS_ADJ,
                                               0, 0, rc_delay_term(0, 0), 0, 0);
        else if (rc_command_accept && (cmd.data.opcode == 1 || cmd.data.opcode == 3))
            xform <= rc_prepare_offset(r, rc_n_xform_offset, rc_n_throttle_frac,
                                               rc_n_pixel_count, rc_n_delay_debit,
                                               rc_n_offset_clamp_enable, rc_n_second_offset_applied);
end

int signed rc_current_bpg_target, rc_increment;
logic [7:0] rc_final_event;
int signed rc_final_value;
logic rc_model_overflow;
int signed rc_calc_scale, rc_calc_bpg_offset, rc_update_event_start;
int signed rc_prev_qp_local, rc_prev2_qp_local, rc_size_group_prev;
int signed rc_mpsel, rc_throttle_offset_local, rc_size_sum;
int signed rc_model_buffer_fullness, rc_new_range, rc_range_found;
int signed rc_overflow_avoid, rc_selected_range, rc_bpg;
int signed rc_tgt_bits_group, rc_min_qp, rc_max_qp;
int signed rc_tgt_minus_offset, rc_tgt_plus_offset, rc_incr_amount;
int signed rc_pred_activity, rc_bit_save_thresh, rc_depth1;
int signed rc_selected_st_qp, rc_cur_qp;

always_comb begin
    rc_n_buffer_fullness = rc_buffer_fullness;
    rc_n_bpg_frac_accum = rc_bpg_frac_accum;
    rc_n_num_bits_chunk = rc_num_bits_chunk;
    rc_n_chunk_pixel_times = rc_chunk_pixel_times;
    rc_n_chunk_count = rc_chunk_count;
    rc_n_bits_clamped = rc_bits_clamped;
    rc_n_xform_offset = rc_xform_offset;
    rc_n_throttle_frac = rc_throttle_frac;
    rc_n_current_scale = int'(rc_current_scale);
    rc_n_scale_adjust_counter = int'(rc_scale_adjust_counter);
    rc_n_prev_range = rc_prev_range;
    rc_n_size_group = rc_size_group;
    rc_n_st_qp = rc_st_qp;
    rc_n_prev_qp = rc_prev_qp;
    rc_n_coded_group_size = rc_coded_group_size;
    rc_n_pixel_count = rc_pixel_count;
    rc_n_delay_debit = rc_delay_debit;
    rc_n_second_offset_applied = rc_second_offset_applied;
    rc_n_offset_clamp_enable = rc_offset_clamp_enable;
    rc_n_scale_increment_start = rc_scale_increment_start;
    rc_n_bit_save_mode = rc_bit_save_mode;
    rc_n_mpp_state = rc_mpp_state;
    rc_n_error_occurred = rc_error_occurred;

    rc_response_next = '0;
    rc_response_next.slice_id = cmd.data.slice_id;
    rc_response_next.group_id = cmd.data.group_id;
    rc_response_next.opcode = cmd.data.opcode;
    rc_qp_response_next = '0;
    rc_qp_response_next.slice_id = cmd.data.slice_id;
    rc_qp_response_next.group_id = cmd.data.group_id;
    rc_pop_event = 0;
    rc_new_event_count = 0;
    for (rc_loop = 0; rc_loop < RC_MAX_NEW_EVENTS; ++rc_loop) begin
        rc_new_event_type[rc_loop] = 0;
        rc_new_event_value[rc_loop] = 0;
    end

    rc_current_bpg_target = 0;
    rc_increment = 0;
    rc_final_event = 0;
    rc_final_value = 0;
    rc_model_overflow = 0;
    rc_calc_scale = 0;
    rc_calc_bpg_offset = 0;
    rc_update_event_start = 0;
    rc_prev_qp_local = 0;
    rc_prev2_qp_local = 0;
    rc_size_group_prev = 0;
    rc_mpsel = 0;
    rc_throttle_offset_local = 0;
    rc_size_sum = 0;
    rc_model_buffer_fullness = 0;
    rc_new_range = 0;
    rc_range_found = 0;
    rc_overflow_avoid = 0;
    rc_selected_range = 0;
    rc_bpg = 0;
    rc_tgt_bits_group = 0;
    rc_min_qp = 0;
    rc_max_qp = 0;
    rc_tgt_minus_offset = 0;
    rc_tgt_plus_offset = 0;
    rc_incr_amount = 0;
    rc_pred_activity = 0;
    rc_bit_save_thresh = 0;
    rc_depth1 = 0;
    rc_selected_st_qp = 0;
    rc_cur_qp = 0;
    rc_drain_pixels = 0;
    rc_consumed_bits = 0;
    rc_adjustment_bits = 0;
    rc_chunk_bytes = 0;

    if (rc_command_accept) begin
        case (cmd.data.opcode)
          1: begin
            // subc_rc_init and RateControlUnit::reset
            rc_n_buffer_fullness = 0;
            rc_n_bpg_frac_accum = 0;
            rc_n_num_bits_chunk = 0;
            rc_n_chunk_pixel_times = 0;
            rc_n_chunk_count = 0;
            rc_n_bits_clamped = 0;
            rc_n_xform_offset = RC_INITIAL_OFFSET + RC_SECOND_LINE_OFS_ADJ;
            rc_n_throttle_frac = 0;
            rc_n_current_scale = 0;
            rc_n_scale_adjust_counter = 0;
            rc_n_prev_range = 0;
            rc_n_size_group = 0;
            rc_n_st_qp = 0;
            rc_n_prev_qp = 0;
            rc_n_coded_group_size = 0;
            rc_n_pixel_count = 0;
            rc_n_delay_debit = rc_delay_term(0, 0);
            rc_n_second_offset_applied = 0;
            rc_n_offset_clamp_enable = 0;
            rc_n_scale_increment_start = 0;
            rc_n_bit_save_mode = 0;
            rc_n_mpp_state = 0;
            rc_n_error_occurred = 0;
          end
          8: begin
            rc_response_next.value0 = rc_buffer_fullness;
            rc_response_next.value1 = rc_num_bits_chunk;
            rc_response_next.value2 = rc_pixel_count;
          end
          9: begin
            rc_response_next.value0 = rc_force_mpp();
            rc_response_next.value1 = rc_st_qp;
            rc_response_next.value2 = rc_prev_qp;
          end
          10: begin
            rc_n_st_qp = $signed(cmd.data.arg0);
            rc_n_prev_qp = $signed(cmd.data.arg1);
          end
          5: begin
            rc_response_next.value0 = 0;
          end
          2: begin
            if ($signed(cmd.data.arg0) < 0) begin
                rc_response_next.status = 8'hff;
            end else begin
                rc_n_buffer_fullness = rc_n_buffer_fullness + $signed(cmd.data.arg0);
                if (rc_n_buffer_fullness > RC_RCB_BITS) begin
                    rc_n_error_occurred = 1;
                    rc_emit(RC_EV_RCB_OVERFLOW, rc_n_buffer_fullness);
                end
                rc_n_coded_group_size = $signed(cmd.data.arg0);
                rc_response_next.value0 = rc_n_buffer_fullness;
                rc_response_next.value1 = int'(rc_new_event_count);
            end
          end
          3: begin
            // CalcFullnessOffset, including all event ordering.
            if (cmd.data.group_id == 0) begin
                rc_n_current_scale = RC_INITIAL_SCALE_VALUE;
                rc_n_scale_adjust_counter = 1;
            end else if (cmd.data.arg0 == 0 && rc_n_current_scale > 8) begin
                rc_n_scale_adjust_counter = rc_n_scale_adjust_counter + 1;
                if (rc_n_scale_adjust_counter >= RC_SCALE_DECREMENT_INTERVAL) begin
                    rc_n_scale_adjust_counter = 0;
                    rc_n_current_scale = rc_n_current_scale - 1;
                end
            end else if (rc_n_scale_increment_start != 0) begin
                rc_n_scale_adjust_counter = rc_n_scale_adjust_counter + 1;
                if (rc_n_scale_adjust_counter >= RC_SCALE_INCREMENT_INTERVAL) begin
                    rc_n_scale_adjust_counter = 0;
                    rc_n_current_scale = rc_n_current_scale + 1;
                end
            end

            if (cmd.data.arg0 == 0) begin
                rc_current_bpg_target = RC_FIRST_LINE_BPG_OFS;
                rc_increment = -(RC_FIRST_LINE_BPG_OFS <<< RC_OFFSET_FRACTIONAL_BITS);
            end else begin
                rc_current_bpg_target = -(RC_NFL_BPG_OFFSET >>> RC_OFFSET_FRACTIONAL_BITS);
                rc_increment = RC_NFL_BPG_OFFSET;
            end

            if (cmd.data.arg0 == 1) begin
                rc_current_bpg_target = rc_current_bpg_target + RC_SECOND_LINE_BPG_OFS;
                rc_increment = rc_increment -
                               (RC_SECOND_LINE_BPG_OFS <<< RC_OFFSET_FRACTIONAL_BITS);
                if (rc_n_second_offset_applied == 0) begin
                    rc_n_second_offset_applied = 1;
                    rc_n_xform_offset = rc_n_xform_offset - RC_SECOND_LINE_OFS_ADJ;
                    rc_emit(RC_EV_SECOND_OFFSET_APPLIED, 0);
                end
            end else begin
                rc_current_bpg_target = rc_current_bpg_target -
                                        (RC_NSL_BPG_OFFSET >>> RC_OFFSET_FRACTIONAL_BITS);
                rc_increment = rc_increment + RC_NSL_BPG_OFFSET;
            end

            if (rc_n_pixel_count < RC_INITIAL_XMIT_DELAY) begin
                rc_increment = rc_increment - rc_delay_debit;
            end else begin
                if (RC_SCALE_INCREMENT_INTERVAL != 0 &&
                    rc_n_scale_increment_start == 0 && cmd.data.arg0 > 0 &&
                    rc_n_xform_offset > 0) begin
                    rc_n_current_scale = 9;
                    rc_n_scale_adjust_counter = 0;
                    rc_n_scale_increment_start = 1;
                    rc_emit(RC_EV_SCALE_INCREMENT_START, 0);
                end
            end

            rc_current_bpg_target = rc_current_bpg_target -
                                    (RC_SLICE_BPG_OFFSET >>> RC_OFFSET_FRACTIONAL_BITS);
            rc_increment = rc_increment + RC_SLICE_BPG_OFFSET;
            rc_n_throttle_frac = rc_n_throttle_frac + rc_increment;
            // This is the same clamped offset used for the model. A clamp
            // newly enabled by a value below FINAL_OFFSET cannot alter it.
            rc_n_xform_offset = cmd.data.arg0 == 0 ? rc_row[0].xform :
                                cmd.data.arg0 == 1 ? rc_row[1].xform : rc_row[2].xform;
            rc_n_throttle_frac = rc_n_throttle_frac & 2047;
            if (rc_n_xform_offset < RC_FINAL_OFFSET &&
                rc_n_offset_clamp_enable == 0) begin
                rc_n_offset_clamp_enable = 1;
                rc_emit(RC_EV_OFFSET_CLAMP_ENABLE, 0);
            end
            rc_calc_scale = int'(rc_n_current_scale[RC_SCALE_BITS-1:0]);
            rc_calc_bpg_offset = rc_current_bpg_target;
            rc_update_event_start = int'(rc_new_event_count);

            // RateControl and the caller's post-update underflow handling.
            if ($signed(cmd.data.arg1) < 1 || $signed(cmd.data.arg1) > 3) begin
                rc_response_next.status = 8'hff;
            end else begin
                rc_prev_qp_local = rc_n_st_qp;
                rc_prev2_qp_local = rc_n_prev_qp;
                rc_size_group_prev = rc_n_size_group;
                rc_mpsel = rc_group_midpoint_selected[0] +
                           rc_group_midpoint_selected[1] +
                           rc_group_midpoint_selected[2] +
                           rc_group_midpoint_selected[3];
                if (RC_ALIGNED_CBR) begin
                    // The transmit delay can fall inside a group. Test the
                    // three positions independently, then drain in one step.
                    rc_drain_pixels =
                        int'(rc_pixel_count + 1 >= RC_INITIAL_XMIT_DELAY) +
                        int'(cmd.data.arg1 >= 2 && rc_pixel_count + 2 >= RC_INITIAL_XMIT_DELAY) +
                        int'(cmd.data.arg1 == 3 && rc_pixel_count + 3 >= RC_INITIAL_XMIT_DELAY);
                    rc_n_pixel_count = rc_pixel_count + $signed(cmd.data.arg1);
                    rc_n_buffer_fullness = rc_buffer_fullness - rc_drain_pixels * RC_PIXEL_BITS;
                    rc_n_chunk_pixel_times = rc_chunk_pixel_times + rc_drain_pixels;
                    // With at most three pixels there is at most one wrap.
                    if (rc_n_chunk_pixel_times >= RC_SLICE_WIDTH) begin
                        rc_n_chunk_pixel_times = rc_n_chunk_pixel_times - RC_SLICE_WIDTH;
                        rc_n_chunk_count = rc_chunk_count + 1;
                        rc_emit(RC_EV_CHUNK_COMPLETE, RC_CHUNK_SIZE);
                    end
                    rc_n_num_bits_chunk = rc_n_chunk_pixel_times * RC_PIXEL_BITS;
                end else begin
                    for (rc_loop = 0; rc_loop < 3; ++rc_loop) begin
                        if (rc_loop < $signed(cmd.data.arg1)) begin
                            rc_n_pixel_count = rc_n_pixel_count + 1;
                            if (rc_n_pixel_count >= RC_INITIAL_XMIT_DELAY) begin
                                rc_n_bpg_frac_accum = rc_n_bpg_frac_accum + (RC_BITS_PER_PIXEL & 15);
                                rc_consumed_bits = (RC_BITS_PER_PIXEL >>> 4) +
                                                   (rc_n_bpg_frac_accum >>> 4);
                                rc_n_buffer_fullness = rc_n_buffer_fullness - rc_consumed_bits;
                                rc_n_num_bits_chunk = rc_n_num_bits_chunk + rc_consumed_bits;
                                rc_n_bpg_frac_accum = rc_n_bpg_frac_accum & 15;
                                rc_n_chunk_pixel_times = rc_n_chunk_pixel_times + 1;
                                if (rc_n_chunk_pixel_times >= RC_SLICE_WIDTH) begin
                                    if (RC_VBR_ENABLE != 0) begin
                                        rc_chunk_bytes = (rc_n_num_bits_chunk - rc_n_bits_clamped + 7) / 8;
                                        rc_adjustment_bits = rc_chunk_bytes * 8 -
                                            (rc_n_num_bits_chunk - rc_n_bits_clamped);
                                        rc_n_buffer_fullness = rc_n_buffer_fullness - rc_adjustment_bits;
                                        rc_n_bits_clamped = 0;
                                        rc_emit(RC_EV_CHUNK_COMPLETE, rc_chunk_bytes);
                                    end else begin
                                        rc_adjustment_bits = RC_CHUNK_SIZE * 8 - rc_n_num_bits_chunk;
                                        rc_n_buffer_fullness = rc_n_buffer_fullness - rc_adjustment_bits;
                                        rc_emit(RC_EV_CHUNK_COMPLETE, RC_CHUNK_SIZE);
                                    end
                                    rc_n_bpg_frac_accum = 0;
                                    rc_n_num_bits_chunk = 0;
                                    rc_n_chunk_count = rc_n_chunk_count + 1;
                                    rc_n_chunk_pixel_times = 0;
                                end
                            end
                        end
                    end
                end

                rc_size_sum = 0;
                for (rc_loop = 0; rc_loop < 4; ++rc_loop)
                    if (rc_loop < RC_UNITS_PER_GROUP)
                        rc_size_sum = rc_size_sum + rc_group_rc_size_unit[rc_loop];
                rc_throttle_offset_local = cmd.data.arg0 == 0 ? rc_row[0].model_offset :
                                           cmd.data.arg0 == 1 ? rc_row[1].model_offset :
                                                               rc_row[2].model_offset;
                rc_model_buffer_fullness =
                    (rc_calc_scale * (rc_n_buffer_fullness + rc_throttle_offset_local)) >>>
                    RC_SCALE_BINARY_POINT;

                rc_new_range = 0;
                rc_range_found = 0;
                rc_overflow_avoid = 0;
                for (rc_loop = 14; rc_loop > 0; --rc_loop) begin
                    if (rc_range_found == 0) begin
                        rc_overflow_avoid = (rc_n_buffer_fullness + rc_throttle_offset_local >
                                            (RC_NATIVE_422 != 0 ? -224 : -172)) ? 1 : 0;
                        if (rc_model_buffer_fullness >
                            RC_BUF_THRESH[rc_loop-1] - RC_MODEL_SIZE) begin
                            rc_new_range = rc_loop;
                            rc_range_found = 1;
                        end
                    end
                end
                rc_model_overflow = rc_model_buffer_fullness > 0;
                if (rc_model_overflow)
                    rc_n_error_occurred = 1;

                rc_selected_range = rc_n_prev_range;
                rc_n_prev_range = rc_new_range;
                rc_bpg = (RC_BITS_PER_PIXEL * $signed(cmd.data.arg1) + 8) >>> 4;
                rc_tgt_bits_group = rc_bpg + RC_RANGE_BPG_OFFSET[rc_selected_range] +
                                    rc_calc_bpg_offset;
                if (rc_tgt_bits_group < 0) rc_tgt_bits_group = 0;
                rc_min_qp = RC_RANGE_MIN_QP[rc_selected_range];
                rc_max_qp = RC_RANGE_MAX_QP[rc_selected_range];
                rc_tgt_minus_offset = rc_tgt_bits_group - RC_TGT_OFFSET_LO;
                if (rc_tgt_minus_offset < 0) rc_tgt_minus_offset = 0;
                rc_tgt_plus_offset = rc_tgt_bits_group + RC_TGT_OFFSET_HI;
                if (rc_tgt_plus_offset < 0) rc_tgt_plus_offset = 0;
                rc_incr_amount = (rc_n_coded_group_size - rc_tgt_bits_group) >>> 1;

                if (RC_NATIVE_420 != 0)
                    rc_pred_activity = rc_n_prev_qp +
                        (rc_group_predicted_size[0] > rc_group_predicted_size[1] ?
                         rc_group_predicted_size[0] : rc_group_predicted_size[1]) +
                        rc_group_predicted_size[2];
                else if (RC_NATIVE_422 == 0)
                    rc_pred_activity = rc_n_prev_qp + rc_group_predicted_size[0] +
                        (rc_group_predicted_size[1] > rc_group_predicted_size[2] ?
                         rc_group_predicted_size[1] : rc_group_predicted_size[2]);
                else
                    rc_pred_activity = rc_n_prev_qp +
                        ((rc_group_predicted_size[0] + rc_group_predicted_size[3] +
                          rc_group_predicted_size[1] + rc_group_predicted_size[2]) >>> 1);

                rc_depth1 = RC_BITS_PER_COMPONENT;
                if (RC_CONVERT_RGB != 0 && RC_BITS_PER_COMPONENT != 16)
                    rc_depth1 = rc_depth1 + 1;
                rc_bit_save_thresh = RC_BITS_PER_COMPONENT + rc_depth1 - 2;
                if (RC_DSC_VERSION_MINOR == 2 && cmd.data.arg0 > 0 &&
                    rc_group_first_flat == -1) begin
                    if (rc_group_ich_selected == 0 && rc_mpsel >= 3) begin
                        rc_n_mpp_state = rc_n_mpp_state + 1;
                        if (rc_n_mpp_state >= 2)
                            rc_n_bit_save_mode = 2;
                    end else if (rc_group_ich_selected == 0 &&
                                 rc_pred_activity >= rc_bit_save_thresh) begin
                        // Reference deliberately retains both bit-save states.
                    end else if (rc_group_ich_selected != 0) begin
                        rc_n_bit_save_mode = rc_n_bit_save_mode > 1 ?
                                             rc_n_bit_save_mode : 1;
                    end else begin
                        rc_n_mpp_state = 0;
                        rc_n_bit_save_mode = 0;
                    end
                end else begin
                    rc_n_bit_save_mode = 0;
                    rc_n_mpp_state = 0;
                end

                if (RC_DSC_VERSION_MINOR == 2 && rc_n_buffer_fullness < 192) begin
                    rc_selected_st_qp = rc_min_qp;
                end else if (rc_n_bit_save_mode != 0) begin
                    rc_max_qp = (RC_BITS_PER_COMPONENT * 2 - 1 < rc_max_qp + 1) ?
                                RC_BITS_PER_COMPONENT * 2 - 1 : rc_max_qp + 1;
                    rc_selected_st_qp = rc_n_bit_save_mode == 1 ?
                                        rc_prev_qp_local : rc_prev_qp_local + 2;
                end else if (rc_size_sum == RC_UNITS_PER_GROUP) begin
                    if (RC_DSC_VERSION_MINOR == 2) begin
                        rc_min_qp = rc_min_qp - 4 > 0 ? rc_min_qp - 4 : 0;
                        rc_selected_st_qp = rc_prev_qp_local - 1;
                    end else begin
                        rc_selected_st_qp = rc_min_qp / 2 > rc_prev_qp_local - 1 ?
                                            rc_min_qp / 2 : rc_prev_qp_local - 1;
                    end
                end else if ((RC_DSC_VERSION_MINOR == 1 &&
                              rc_n_coded_group_size < rc_tgt_minus_offset &&
                              rc_size_sum < rc_tgt_minus_offset) ||
                             (RC_DSC_VERSION_MINOR == 2 &&
                              rc_size_sum < rc_tgt_minus_offset)) begin
                    if (RC_DSC_VERSION_MINOR == 2)
                        rc_selected_st_qp = rc_prev_qp_local - 1;
                    else
                        rc_selected_st_qp = rc_min_qp > rc_prev_qp_local - 1 ?
                                            rc_min_qp : rc_prev_qp_local - 1;
                end else if (rc_n_buffer_fullness >= 64 &&
                             rc_n_coded_group_size > rc_tgt_plus_offset) begin
                    rc_cur_qp = rc_prev_qp_local > rc_min_qp ? rc_prev_qp_local : rc_min_qp;
                    if (rc_prev2_qp_local == rc_cur_qp) begin
                        if (rc_size_sum * 2 < rc_size_group_prev * RC_EDGE_FACTOR) begin
                            if (RC_DSC_VERSION_MINOR == 2)
                                rc_selected_st_qp = rc_cur_qp + rc_incr_amount;
                            else
                                rc_selected_st_qp = rc_max_qp < rc_cur_qp + rc_incr_amount ?
                                                    rc_max_qp : rc_cur_qp + rc_incr_amount;
                        end else begin
                            rc_selected_st_qp = rc_cur_qp;
                        end
                    end else if (rc_prev2_qp_local < rc_cur_qp) begin
                        if (rc_size_sum * 2 < rc_size_group_prev * RC_EDGE_FACTOR &&
                            rc_cur_qp < RC_QUANT_INCR_LIMIT0) begin
                            if (RC_DSC_VERSION_MINOR == 2)
                                rc_selected_st_qp = rc_cur_qp + rc_incr_amount;
                            else
                                rc_selected_st_qp = rc_max_qp < rc_cur_qp + rc_incr_amount ?
                                                    rc_max_qp : rc_cur_qp + rc_incr_amount;
                        end else begin
                            rc_selected_st_qp = rc_cur_qp;
                        end
                    end else if (rc_cur_qp < RC_QUANT_INCR_LIMIT1) begin
                        if (RC_DSC_VERSION_MINOR == 2)
                            rc_selected_st_qp = rc_cur_qp + rc_incr_amount;
                        else
                            rc_selected_st_qp = rc_max_qp < rc_cur_qp + rc_incr_amount ?
                                                rc_max_qp : rc_cur_qp + rc_incr_amount;
                    end else begin
                        rc_selected_st_qp = rc_cur_qp;
                    end
                end else begin
                    rc_selected_st_qp = rc_prev_qp_local;
                end

                if (RC_DSC_VERSION_MINOR == 2) begin
                    if (rc_selected_st_qp < rc_min_qp) rc_selected_st_qp = rc_min_qp;
                    if (rc_selected_st_qp > rc_max_qp) rc_selected_st_qp = rc_max_qp;
                end
                if (rc_overflow_avoid != 0)
                    rc_selected_st_qp = RC_RANGE_MAX_QP[14];

                rc_n_size_group = rc_size_sum;
                rc_n_st_qp = rc_selected_st_qp;
                rc_n_prev_qp = rc_prev_qp_local;
                if (rc_n_buffer_fullness > RC_RCB_BITS) begin
                    rc_n_error_occurred = 1;
                    rc_final_event = RC_EV_RCB_OVERFLOW;
                    rc_final_value = rc_n_buffer_fullness;
                end else if (rc_n_buffer_fullness < 0) begin
                    if (RC_VBR_ENABLE != 0) begin
                        rc_n_bits_clamped = rc_n_bits_clamped - rc_n_buffer_fullness;
                        rc_final_event = RC_EV_VBR_CLAMP;
                        rc_final_value = -rc_n_buffer_fullness;
                        rc_n_buffer_fullness = 0;
                    end else begin
                        rc_n_error_occurred = 1;
                        rc_final_event = RC_EV_CBR_UNDERFLOW;
                        rc_final_value = rc_n_buffer_fullness;
                    end
                end

                // Up to three offset events and three chunk completions
                // precede this pair. Slot addresses do not depend on the
                // late model comparison. Only counted slots reach the FIFO.
                rc_new_event_type[rc_new_event_count[3:0]] =
                    rc_model_overflow ? RC_EV_RC_MODEL_OVERFLOW : rc_final_event;
                rc_new_event_value[rc_new_event_count[3:0]] =
                    rc_model_overflow ? rc_model_buffer_fullness : rc_final_value;
                rc_new_event_type[rc_new_event_count[3:0] + 4'd1] = rc_final_event;
                rc_new_event_value[rc_new_event_count[3:0] + 4'd1] = rc_final_value;
                rc_response_next.value2 = int'(rc_new_event_count) - rc_update_event_start +
                                          int'(rc_model_overflow) + int'(rc_final_event != 0);
                rc_new_event_count = rc_new_event_count +
                                     5'(rc_model_overflow) + 5'(rc_final_event != 0);
            end
            // An invalid group advances by zero, matching the saved count.
            rc_n_delay_debit = rc_delay_term(rc_n_pixel_count,
                                            cmd.data.arg1 <= 3 ? int'(cmd.data.arg1[1:0]) : 0);
            rc_response_next.value0 = rc_n_st_qp;
            rc_response_next.value1 = rc_n_prev_qp;
            rc_qp_response_next.qp = rc_n_st_qp[7:0];
            rc_qp_response_next.prev_qp = rc_n_prev_qp[7:0];
          end
          7: begin
            rc_n_bpg_frac_accum = rc_n_bpg_frac_accum + (RC_BITS_PER_PIXEL & 15);
            rc_consumed_bits = (RC_BITS_PER_PIXEL >>> 4) + (rc_n_bpg_frac_accum >>> 4);
            rc_n_buffer_fullness = rc_n_buffer_fullness - rc_consumed_bits;
            rc_n_num_bits_chunk = rc_n_num_bits_chunk + rc_consumed_bits;
            rc_n_bpg_frac_accum = rc_n_bpg_frac_accum & 15;
            rc_n_chunk_pixel_times = rc_n_chunk_pixel_times + 1;
            if (rc_n_chunk_pixel_times >= RC_SLICE_WIDTH) begin
                if (RC_VBR_ENABLE != 0) begin
                    rc_chunk_bytes = (rc_n_num_bits_chunk - rc_n_bits_clamped + 7) / 8;
                    rc_adjustment_bits = rc_chunk_bytes * 8 -
                                         (rc_n_num_bits_chunk - rc_n_bits_clamped);
                    rc_n_buffer_fullness = rc_n_buffer_fullness - rc_adjustment_bits;
                    rc_n_bits_clamped = 0;
                    rc_emit(RC_EV_CHUNK_COMPLETE, rc_chunk_bytes);
                end else begin
                    rc_adjustment_bits = RC_CHUNK_SIZE * 8 - rc_n_num_bits_chunk;
                    rc_n_buffer_fullness = rc_n_buffer_fullness - rc_adjustment_bits;
                    rc_emit(RC_EV_CHUNK_COMPLETE, RC_CHUNK_SIZE);
                end
                rc_n_bpg_frac_accum = 0;
                rc_n_num_bits_chunk = 0;
                rc_n_chunk_count = rc_n_chunk_count + 1;
                rc_n_chunk_pixel_times = 0;
            end
            rc_response_next.value0 = rc_n_chunk_count;
            rc_response_next.value1 = int'(rc_new_event_count);
          end
          4: begin
            if (rc_event_count == 0) begin
                rc_response_next.status = 1; // retry_response
            end else begin
                rc_response_next.value0 = {24'b0, rc_heads[rc_event_head[3:0]][39:32]};
                rc_response_next.value1 = rc_heads[rc_event_head[3:0]][31:0];
                rc_pop_event = 1;
            end
          end
          default: begin
            rc_response_next.status = 2;
          end
        endcase
    end
end

always_comb begin
    cmd.rdy = !rc_response_pending;
    // Never overwrite the fixed event FIFO or a held QP broadcast.  Event
    // draining can proceed independently through opcode 4.
    if ((cmd.data.opcode == 2 || cmd.data.opcode == 7) &&
        rc_event_count == (RC_PTR_BITS+1)'(RC_EVENT_DEPTH))
        cmd.rdy = 0;
    if (cmd.data.opcode == 3 &&
        (rc_event_count > (RC_PTR_BITS+1)'(RC_EVENT_DEPTH - RC_MAX_NEW_EVENTS) ||
         (rc_qp_pending && !qp.rdy)))
        cmd.rdy = 0;
    rc_command_accept = cmd.vld && cmd.rdy;
    resp.vld = rc_response_pending || rc_command_accept;
    resp.data = rc_response_pending ? rc_response : rc_response_next;
    qp.vld = rc_qp_pending;
    qp.data = rc_qp_response;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        rc_buffer_fullness <= 0;
        rc_bpg_frac_accum <= 0;
        rc_num_bits_chunk <= 0;
        rc_chunk_pixel_times <= 0;
        rc_chunk_count <= 0;
        rc_bits_clamped <= 0;
        rc_xform_offset <= RC_INITIAL_OFFSET + RC_SECOND_LINE_OFS_ADJ;
        rc_throttle_frac <= 0;
        rc_current_scale <= 0;
        rc_scale_adjust_counter <= 0;
        rc_prev_range <= 0;
        rc_size_group <= 0;
        rc_st_qp <= 0;
        rc_prev_qp <= 0;
        rc_coded_group_size <= 0;
        rc_pixel_count <= 0;
        rc_delay_debit <= rc_delay_term(0, 0);
        rc_second_offset_applied <= 0;
        rc_offset_clamp_enable <= 0;
        rc_scale_increment_start <= 0;
        rc_bit_save_mode <= 0;
        rc_mpp_state <= 0;
        rc_error_occurred <= 0;
        rc_group_vpos <= 0;
        rc_group_size <= 0;
        rc_group_ich_selected <= 0;
        rc_group_first_flat <= 0;
        for (rc_init_index = 0; rc_init_index < 4; ++rc_init_index) begin
            rc_group_rc_size_unit[rc_init_index] <= 0;
            rc_group_predicted_size[rc_init_index] <= 0;
            rc_group_midpoint_selected[rc_init_index] <= 0;
        end
        rc_response <= '0;
        rc_qp_response <= '0;
        rc_response_pending <= 0;
        rc_qp_pending <= 0;
        rc_event_head <= 0;
        rc_event_tail <= 0;
        rc_event_count <= 0;
    end else begin
        if (rc_response_pending && resp.rdy)
            rc_response_pending <= 0;
        if (rc_qp_pending && qp.rdy)
            rc_qp_pending <= 0;

        if (rc_pop_event) begin
            rc_event_head <= rc_event_head + 1'b1;
            rc_event_count <= rc_event_count - 1;
        end
        if (rc_command_accept && rc_new_event_count != 0) begin
            rc_event_tail <= rc_event_tail + RC_PTR_BITS'(rc_new_event_count);
            rc_event_count <= rc_event_count + (RC_PTR_BITS+1)'(rc_new_event_count);
        end

        if (rc_command_accept) begin
            rc_buffer_fullness <= rc_n_buffer_fullness;
            rc_bpg_frac_accum <= rc_n_bpg_frac_accum;
            rc_num_bits_chunk <= rc_n_num_bits_chunk;
            rc_chunk_pixel_times <= rc_n_chunk_pixel_times;
            rc_chunk_count <= rc_n_chunk_count;
            rc_bits_clamped <= rc_n_bits_clamped;
            rc_xform_offset <= rc_n_xform_offset;
            rc_throttle_frac <= rc_n_throttle_frac;
`ifdef VERILATOR
            if (rc_n_current_scale != int'(rc_n_current_scale[RC_SCALE_BITS-1:0]) ||
                rc_n_scale_adjust_counter != int'(rc_n_scale_adjust_counter[RC_COUNTER_BITS-1:0]))
                $fatal(1, "RC update exceeds the compact slice budget");
`endif
            rc_current_scale <= RC_SCALE_BITS'(rc_n_current_scale);
            rc_scale_adjust_counter <= RC_COUNTER_BITS'(rc_n_scale_adjust_counter);
            rc_prev_range <= rc_n_prev_range;
            rc_size_group <= rc_n_size_group;
            rc_st_qp <= rc_n_st_qp;
            rc_prev_qp <= rc_n_prev_qp;
            rc_coded_group_size <= rc_n_coded_group_size;
            rc_pixel_count <= rc_n_pixel_count;
            rc_delay_debit <= rc_n_delay_debit;
            rc_second_offset_applied <= rc_n_second_offset_applied;
            rc_offset_clamp_enable <= rc_n_offset_clamp_enable;
            rc_scale_increment_start <= rc_n_scale_increment_start;
            rc_bit_save_mode <= rc_n_bit_save_mode;
            rc_mpp_state <= rc_n_mpp_state;
            rc_error_occurred <= rc_n_error_occurred;
            rc_response <= rc_response_next;
            rc_response_pending <= !resp.rdy;

            if (cmd.data.opcode == 5) begin
                for (rc_init_index = 0; rc_init_index < 4; ++rc_init_index) begin
                    rc_group_rc_size_unit[rc_init_index] <=
                        (cmd.data.arg0 >> (rc_init_index * 8)) & 8'hff;
                    rc_group_predicted_size[rc_init_index] <=
                        (cmd.data.arg1 >> (rc_init_index * 8)) & 8'hff;
                    rc_group_midpoint_selected[rc_init_index] <=
                        (cmd.data.arg2 >> rc_init_index) & 1;
                end
                rc_group_ich_selected <= cmd.data.arg3 & 1;
                rc_group_first_flat <= $signed(cmd.data.arg3 >> 1) - 1;
            end
            if (cmd.data.opcode == 3) begin
                rc_group_vpos <= $signed(cmd.data.arg0);
                rc_group_size <= $signed(cmd.data.arg1);
                rc_qp_response <= rc_qp_response_next;
                rc_qp_pending <= 1;
            end
            if (cmd.data.opcode == 1) begin
                rc_group_vpos <= 0;
                rc_group_size <= 0;
                rc_group_ich_selected <= 0;
                rc_group_first_flat <= 0;
                rc_event_head <= 0;
                rc_event_tail <= 0;
                rc_event_count <= 0;
                for (rc_init_index = 0; rc_init_index < 4; ++rc_init_index) begin
                    rc_group_rc_size_unit[rc_init_index] <= 0;
                    rc_group_predicted_size[rc_init_index] <= 0;
                    rc_group_midpoint_selected[rc_init_index] <= 0;
                end
            end
        end
    end
end
