// User-owned ModeCommit implementation.  The group arithmetic follows
// subc/mode_commit.c; output priority follows the current Chronon unit.
import dsce_case_config_pkg::*;

localparam int MC_MAX_RESULTS = 12;
localparam int MC_MAX_WRITES = 24;
`ifndef DSCE_COMPACT_LINE_STORE
localparam int MC_LINE_SIZE = MODE_COMMIT_SLICE_WIDTH + 15;
`endif

typedef enum logic [3:0] {
    MC_IDLE, MC_BUILD, MC_DECIDE, MC_WRITE_BASE, MC_WRITE_OVERRIDE,
    MC_LEFT, MC_RECON, MC_DONE
} mc_state_e;
mc_state_e mc_state;

typedef struct packed {
    logic [7:0] cpnt;
    logic [15:0] index;
    logic [31:0] value;
} mc_override_st;

// Keep the channel ABI intact. The decision and drain stages never
// consume slice, vpos, qp or midpoint_residual. Store only the inputs
// they use, preserving all arithmetic fields at their original precision.
`ifdef DSCE_COMPACT_LINE_STORE
localparam int MC_BITS = 16;
localparam int MC_RES_BITS = 17;
`else
localparam int MC_BITS = 32;
localparam int MC_RES_BITS = 32;
`endif
typedef struct packed {
    logic [15:0] hpos;
    logic [7:0] sample, unit;
    logic [31:0] normal_residual;
} mc_info_t;
typedef struct packed {
    logic [MC_BITS-1:0] normal_recon, midpoint_recon, original;
} mc_pixels_t;
mc_info_t mc_info [0:MC_MAX_RESULTS-1];
mc_pixels_t mc_results [0:MC_MAX_RESULTS-1];
mc_info_t mc_committed_info [0:MC_MAX_RESULTS-1];
mc_pixels_t mc_committed [0:MC_MAX_RESULTS-1];
wire mc_info_t mc_in_info = {pqr_result.data.hpos, pqr_result.data.sample,
                             pqr_result.data.unit, pqr_result.data.normal_residual};
wire mc_pixels_t mc_in_pixels = {MC_BITS'(pqr_result.data.normal_recon),
                                 MC_BITS'(pqr_result.data.midpoint_recon), MC_BITS'(pqr_result.data.original)};
integer mc_result_count;
integer mc_committed_count;
integer mc_build_index;

integer mc_group_predicted [0:3];
logic [2:0][MC_RES_BITS-1:0] mc_group_residual [0:3];
logic [2:0][MC_BITS-1:0] mc_group_midpoint [0:3];
integer mc_group_max_error [0:3];
integer mc_group_max_mid_error [0:3];
integer mc_group_max_ich_error [0:3];
// Effective group inputs for the accepting tick of opcode 2.  Chronon's
// handle() drains one PQR result and then builds/decides the group in the
// same tick, so a result accepted on the command tick must also be visible.
logic mc_use_next;
logic mc_accept_pqr;
integer mc_eff_result_count;
integer mc_ng_residual [0:3][0:2];
integer mc_ng_midpoint [0:3][0:2];
integer mc_ng_max_error [0:3];
integer mc_ng_max_mid_error [0:3];
integer mc_ng_max_ich_error [0:3];
integer mc_eff_size [0:3][0:2];
integer mc_eff_midpoint [0:3][0:2];
integer mc_eff_max_error [0:3];
integer mc_eff_max_mid_error [0:3];
integer mc_eff_max_ich_error [0:3];
integer mc_eff_hpos, mc_eff_qp, mc_eff_prev_qp;
integer mc_eff_orig_within [0:2];
// Group state is read by the effective-input block below; declare before use.
integer mc_group_orig_within [0:2];
integer mc_group_hpos;
integer mc_group_qp;
integer mc_group_prev_qp;

always_comb begin
    integer m;
    mc_accept_pqr = pqr_result.vld && pqr_result.rdy;
    mc_eff_result_count = mc_result_count + ((mc_accept_pqr) ? 1 : 0);
    mc_eff_hpos = mc_use_next ? $signed(cmd.data.arg0) : mc_group_hpos;
    mc_eff_qp = mc_use_next ? $signed(cmd.data.arg1) : mc_group_qp;
    mc_eff_prev_qp = mc_use_next ? $signed(cmd.data.arg2) : mc_group_prev_qp;
    for (m = 0; m < 3; ++m)
        mc_eff_orig_within[m] = (mc_use_next && (m >= $signed(cmd.data.arg3))) ?
                                1 : mc_group_orig_within[m];
end
logic [3:0][MC_BITS-1:0] mc_group_ich_pixels [0:2];
logic [31:0] mc_ich_lookup [0:2];
integer mc_group_sample_count;
integer mc_group_count;
integer signed mc_group_fullness;
integer signed mc_group_chunk_bits;
integer signed mc_group_pixel_count;
integer signed mc_group_orig_is_flat;
integer mc_vpos;

`ifdef DSCE_COMPACT_LINE_STORE
wire [31:0] mc_row_sample [0:3];
`else
logic [31:0] mc_curr [0:3][0:MC_LINE_SIZE-1];
`endif

integer mc_state_prev_ich;
integer mc_state_ich;
integer mc_state_rc_size [0:3];
integer mc_result_force_mpp;
integer mc_result_ich;
integer mc_result_midpoint [0:3];
integer mc_result_rc_size [0:3];
integer mc_result_predicted [0:3];
integer mc_result_write_count;
logic [31:0] mc_left_values [0:3];

logic [15:0] mc_slice_id;
logic [15:0] mc_group_id;
module_response_st mc_response;
module_response_st mc_init_response;
module_response_st mc_simple_response;
logic mc_simple_valid;
logic mc_response_pending;
integer mc_commit_index;
logic mc_commit_done;
logic mc_commit_queued;
integer mc_base_index;
integer mc_override_index;
integer mc_recon_component;
integer mc_recon_x;

integer mc_i;
`ifndef DSCE_COMPACT_LINE_STORE
integer mc_j;
`endif

function automatic integer mc_abs(input integer value);
    mc_abs = value < 0 ? -value : value;
endfunction

function automatic integer mc_ceil_log2(input integer value);
    // A suffix reduction identifies the most significant set bit. The
    // disjoint outputs can be OR-encoded, including bit 31 and zero.
    logic [31:0] bits;
    integer result;
    begin
        bits = value;
        result = 0;
        for (int n = 0; n < 32; ++n)
            if (bits[n] && !(|(bits >> (n + 1))))
                result |= n + 1;
        mc_ceil_log2 = result;
    end
endfunction

function automatic integer mc_residual_size(input integer eq);
    integer n;
    logic [17:1] in_range;
    logic [17:1] sel;
    begin
        // Same value table as the original 18-level priority chain, evaluated
        // as a thermometer code: in_range[n] is eq in [-2^(n-1), 2^(n-1)-1]
        // for n = 1..17, all range compares in parallel.  The ranges are
        // nested, so the first hit is the only sel[n] and the size is its
        // OR-encoded index.  eq == 0 keeps the original 0 result; the
        // asymmetric 18 entry is preserved.  Proven equivalent for every
        // 32-bit eq by synth/tests/mode_commit_residual_size_equiv.ys.
        for (n = 1; n <= 17; ++n)
            in_range[n] = (eq >= -(32'sd1 <<< (n - 1))) && (eq <= (32'sd1 <<< (n - 1)) - 32'sd1);
        sel[1] = in_range[1] && (eq != 0);
        for (n = 2; n <= 17; ++n) sel[n] = in_range[n] && !in_range[n - 1];
        mc_residual_size = (sel[1] ? 1 : 0) | (sel[2] ? 2 : 0) | (sel[3] ? 3 : 0) |
                           (sel[4] ? 4 : 0) | (sel[5] ? 5 : 0) | (sel[6] ? 6 : 0) |
                           (sel[7] ? 7 : 0) | (sel[8] ? 8 : 0) | (sel[9] ? 9 : 0) |
                           (sel[10] ? 10 : 0) | (sel[11] ? 11 : 0) | (sel[12] ? 12 : 0) |
                           (sel[13] ? 13 : 0) | (sel[14] ? 14 : 0) | (sel[15] ? 15 : 0) |
                           (sel[16] ? 16 : 0) | (sel[17] ? 17 : 0);
        if (!in_range[17] && (eq >= -131702) && (eq <= 131701)) mc_residual_size = 18;
    end
endfunction

function automatic integer mc_map_qp(input integer qp, input integer cpnt);
    integer qlevel;
    begin
        if ((cpnt % 3) == 0)
            qlevel = MODE_COMMIT_QUANT_TABLE_LUMA[qp];
        else if ((MODE_COMMIT_NATIVE_420 != 0) && (cpnt == 1))
            qlevel = MODE_COMMIT_QUANT_TABLE_LUMA[qp];
        else begin
            qlevel = MODE_COMMIT_QUANT_TABLE_CHROMA[qp];
            if ((MODE_COMMIT_DSC_VERSION_MINOR == 2) &&
                (MODE_COMMIT_CPNT_BIT_DEPTH[0] == MODE_COMMIT_CPNT_BIT_DEPTH[1]))
                qlevel = qlevel > 0 ? qlevel - 1 : 0;
        end
        mc_map_qp = qlevel;
    end
endfunction

function automatic integer mc_max_residual_size(input integer cpnt, input integer qp);
    mc_max_residual_size = MODE_COMMIT_CPNT_BIT_DEPTH[cpnt] - mc_map_qp(qp, cpnt);
endfunction

function automatic integer mc_qp_adj_pred_size(input integer unit);
    integer cpnt;
    integer predicted;
    integer upper;
    begin
        cpnt = MODE_COMMIT_UNIT_CTYPE[unit];
        predicted = mc_group_predicted[unit] +
                    mc_map_qp(mc_eff_prev_qp, cpnt) - mc_map_qp(mc_eff_qp, cpnt);
        upper = mc_max_residual_size(cpnt, mc_eff_qp) - 1;
        if (predicted < 0) predicted = 0;
        if (predicted > upper) predicted = upper;
        mc_qp_adj_pred_size = predicted;
    end
endfunction

function automatic integer mc_using_midpoint(input integer unit);
    integer cpnt;
    integer qlevel;
    integer sample;
    integer max_size;
    begin
        cpnt = MODE_COMMIT_UNIT_CTYPE[unit];
        qlevel = mc_map_qp(mc_eff_qp, cpnt);
        max_size = 0;
        for (sample = 0; sample < 3; ++sample) begin
            if (mc_eff_size[unit][sample] > max_size)
                max_size = mc_eff_size[unit][sample];
        end
        mc_using_midpoint = (max_size >= MODE_COMMIT_CPNT_BIT_DEPTH[cpnt] - qlevel);
    end
endfunction

function automatic integer mc_estimate_bits;
    integer max_size [0:3];
    integer total_size;
    integer unit_bits [0:3];
    integer unit;
    integer sample;
    integer cpnt;
    integer hpos;
    integer size;
    integer predicted;
    integer maximum;
    begin
        total_size = 0;
        for (unit = 0; unit < 4; ++unit) begin
            max_size[unit] = 0;
            unit_bits[unit] = 0;
        end
        for (unit = 0; unit < 4; ++unit) begin
            if (unit < MODE_COMMIT_UNITS_PER_GROUP) begin
                for (sample = 0; sample < 3; ++sample) begin
                    hpos = mc_eff_hpos + sample - 2 + MODE_COMMIT_UNIT_START_HPOS[unit];
                    if (hpos < MODE_COMMIT_SLICE_WIDTH) begin
                        size = mc_eff_size[unit][sample];
                        if (size > max_size[unit]) max_size[unit] = size;
                    end
                end
                maximum = mc_max_residual_size(MODE_COMMIT_UNIT_CTYPE[unit], mc_eff_qp);
                if (max_size[unit] > maximum) max_size[unit] = maximum;
            end
        end
        for (unit = 0; unit < 4; ++unit) begin
            if (unit < MODE_COMMIT_UNITS_PER_GROUP) begin
                cpnt = MODE_COMMIT_UNIT_CTYPE[unit];
                predicted = mc_qp_adj_pred_size(unit);
                maximum = mc_max_residual_size(cpnt, mc_eff_qp);
                // Compute each unit independently. Only the prefix bit
                // differs for a saturated chroma unit.
                if (max_size[unit] < predicted)
                    unit_bits[unit] = 1 + 3 * predicted;
                else
                    unit_bits[unit] = 4 * max_size[unit] - predicted +
                                      int'(unit == 0 || max_size[unit] != maximum);
            end
        end
        total_size = unit_bits[0] + unit_bits[1] + unit_bits[2] + unit_bits[3];
        if ((max_size[0] < mc_max_residual_size(0, mc_eff_qp)) && (mc_state_ich != 0))
            total_size = total_size + 1;
        mc_estimate_bits = total_size;
    end
endfunction

function automatic integer mc_ich_decision(input integer adj_predicted,
                                            input integer alt_size);
    integer max_p_error [0:3];
    integer unit;
    integer bits_ich;
    integer bits_p;
    integer log_p;
    integer log_ich;
    integer p_cost;
    integer ich_cost;
    begin
        log_p = 0;
        log_ich = 0;
        for (unit = 0; unit < 4; ++unit) begin
            max_p_error[unit] = 0;
            if (unit < MODE_COMMIT_UNITS_PER_GROUP) begin
                if (mc_using_midpoint(unit))
                    max_p_error[unit] = mc_eff_max_mid_error[unit];
                else
                    max_p_error[unit] = mc_eff_max_error[unit];
                log_p = log_p + mc_ceil_log2(max_p_error[unit]);
                log_ich = log_ich + mc_ceil_log2(mc_eff_max_ich_error[unit]);
                if ((MODE_COMMIT_DSC_VERSION_MINOR == 1) && (unit == 0)) begin
                    log_p = log_p * 2;
                    log_ich = log_ich * 2;
                end
            end
        end
        bits_ich = mc_state_ich != 0 ? 1 : alt_size - adj_predicted;
        bits_ich = bits_ich + 5 * MODE_COMMIT_ICH_INDICES_IN_GROUP;
        bits_p = mc_estimate_bits();
        p_cost = bits_p + 4 * log_p;
        ich_cost = bits_ich + 4 * log_ich;
        if ((MODE_COMMIT_DSC_VERSION_MINOR == 2) && (mc_group_orig_is_flat != 2))
            mc_ich_decision = (ich_cost < p_cost);
        else
            mc_ich_decision = (log_ich <= log_p) && (ich_cost < p_cost);
    end
endfunction

// Combinational group decision.  All loops have the fixed sub-C maxima.
integer mc_dec_force;
integer mc_dec_ich;
integer mc_dec_ich_disallow;
integer mc_dec_qlevel [0:3];
integer mc_dec_adj_pred [0:3];
integer mc_dec_midpoint [0:3];
integer mc_midpoint_candidate [0:3];
integer mc_dec_rc_size [0:3];
integer mc_dec_predicted [0:3];
integer mc_dec_required [0:3][0:2];
integer mc_dec_max_size [0:3];
integer mc_dec_all_within;
integer mc_dec_alt_size;
integer mc_dec_max_bits_group;
integer mc_dec_adj_fullness;
integer mc_dec_bug_fix;
integer mc_dec_depth;
integer mc_dec_max_pfx;

integer mc_dec_i, mc_dec_j;

function automatic integer mc_eff_curr(input integer cpnt, input integer index);
    integer k;
    integer unit;
    integer valid [0:11];
    integer value [0:11];
    integer valid_l1 [0:5];
    integer value_l1 [0:5];
    integer valid_l2 [0:2];
    integer value_l2 [0:2];
    integer valid_low, valid_high;
    integer value_low, value_high;
    logic [15:0] column;
    logic [31:0] recon_value;
    begin
        // Form one candidate per result slot, then reduce them as a balanced
        // priority tree. Higher slots still overwrite lower slots exactly as
        // in the original linear scan, including duplicate-address corner cases.
        for (k = 0; k < MC_MAX_RESULTS; ++k) begin
            valid[k] = 0;
            value[k] = 0;
            if (mc_use_next && k < mc_result_count) begin
                unit = int'($signed(mc_info[k].unit));
                column = mc_info[k].hpos;
                recon_value = 32'(mc_results[k].normal_recon);
                if ((unit >= 0) && (unit < 4) &&
                    (MODE_COMMIT_UNIT_CTYPE[unit] == cpnt) &&
                    (($signed(column) + 5) == index)) begin
                    valid[k] = 1;
                    value[k] = $signed(recon_value);
                end
            end
        end
        for (k = 0; k < 6; ++k) begin
            valid_l1[k] = valid[2*k] | valid[2*k+1];
            value_l1[k] = (valid[2*k+1] != 0) ? value[2*k+1] : value[2*k];
        end
        for (k = 0; k < 3; ++k) begin
            valid_l2[k] = valid_l1[2*k] | valid_l1[2*k+1];
            value_l2[k] = (valid_l1[2*k+1] != 0) ? value_l1[2*k+1] : value_l1[2*k];
        end
        valid_low = valid_l2[0] | valid_l2[1];
        value_low = (valid_l2[1] != 0) ? value_l2[1] : value_l2[0];
        valid_high = valid_l2[2];
        value_high = value_l2[2];
`ifdef DSCE_COMPACT_LINE_STORE
        mc_eff_curr = $signed(mc_row_sample[cpnt]);
`else
        mc_eff_curr = $signed(mc_curr[cpnt][index]);
`endif
        if (valid_low != 0) mc_eff_curr = value_low;
        if (valid_high != 0) mc_eff_curr = value_high;
        // An incoming sample follows all stored entries in the same tick.
        unit = int'($signed(mc_in_info.unit));
        if (mc_use_next && mc_accept_pqr && unit >= 0 && unit < 4 &&
            MODE_COMMIT_UNIT_CTYPE[unit] == cpnt &&
            (int'($signed(mc_in_info.hpos)) + 5) == index)
            mc_eff_curr = int'(mc_in_pixels.normal_recon);
    end
endfunction

always_comb begin
    // A zero leaf represents an unused result. Keep the signed comparison
    // against zero, as mc_abs(INT_MIN) can wrap in the 32-bit ABI.
    // One extra combinational leaf for a simultaneous PQR handshake.
    // Stored leaves decode their own fields without a count-driven input mux.
    integer maxima[0:3][0:2][0:MC_MAX_RESULTS];
    mc_info_t candidate_info [0:MC_MAX_RESULTS];
    mc_pixels_t candidate_pixels [0:MC_MAX_RESULTS];
    // Delay the unit/sample selection until after the per-result sizes
    // have been calculated. The newly accepted result has highest priority.
    logic [MC_MAX_RESULTS:0] matches_slot [0:3][0:2];
    integer slot_bits [0:MC_MAX_RESULTS];
    integer log_input [0:3][0:2];
    integer i, kind, span;
    integer k, unit, sample, cpnt, original, error, mid_error, ich_error;
    logic [31:0] residual;
    mc_pixels_t current;
    unit = 0;
    sample = 0;
    cpnt = 0;
    original = 0;
    error = 0;
    mid_error = 0;
    ich_error = 0;
    residual = '0;
    current = '0;
    mc_use_next = cmd.vld && cmd.rdy && (cmd.data.opcode == 8'd2);
    for (k = 0; k < MC_MAX_RESULTS; ++k) begin
        candidate_info[k] = mc_info[k];
        candidate_pixels[k] = mc_results[k];
    end
    candidate_info[MC_MAX_RESULTS] = mc_in_info;
    candidate_pixels[MC_MAX_RESULTS] = mc_in_pixels;
    for (k = 0; k <= MC_MAX_RESULTS; ++k)
        slot_bits[k] = mc_residual_size($signed(candidate_info[k].normal_residual));
    for (k = 0; k < 4; ++k) begin
        for (kind = 0; kind < 3; ++kind) begin
            log_input[k][kind] = 0;
            for (i = 0; i <= MC_MAX_RESULTS; ++i)
                maxima[k][kind][i] = 0;
        end
        for (sample = 0; sample < 3; ++sample) begin
            matches_slot[k][sample] = '0;
            mc_ng_residual[k][sample] = 0;
            mc_ng_midpoint[k][sample] = 0;
        end
    end
    for (k = 0; k <= MC_MAX_RESULTS; ++k) begin
        if (mc_use_next && (k == MC_MAX_RESULTS ? mc_accept_pqr : k < mc_result_count)) begin
            residual = candidate_info[k].normal_residual;
            current = candidate_pixels[k];
            unit = int'($signed(candidate_info[k].unit));
            sample = int'($signed(candidate_info[k].sample));
            if ((unit >= 0) && (unit < MODE_COMMIT_UNITS_PER_GROUP) &&
                (sample >= 0) && (sample < 3)) begin
                matches_slot[unit][sample][k] = 1'b1;
                mc_ng_residual[unit][sample] = $signed(residual);
                mc_ng_midpoint[unit][sample] = int'(current.midpoint_recon);
                cpnt = MODE_COMMIT_UNIT_CTYPE[unit];
                original = int'(current.original);
                error = mc_abs(original - int'(current.normal_recon));
                mid_error = mc_abs(original - int'(current.midpoint_recon));
                ich_error = mc_abs(original - int'(mc_group_ich_pixels[sample][cpnt]));
                if (DSC_FULL_ICH_ERR_PRECISION == 0) begin
                    error = error >> (MODE_COMMIT_BITS_PER_COMPONENT - 8);
                    mid_error = mid_error >> (MODE_COMMIT_BITS_PER_COMPONENT - 8);
                    ich_error = ich_error >> (MODE_COMMIT_BITS_PER_COMPONENT - 8);
                end
                if (error > 0) maxima[unit][0][k] = error;
                if (mid_error > 0) maxima[unit][1][k] = mid_error;
                // Effective orig_within is computed locally: reading the other
                // always_comb's mc_eff_orig_within would close a combinational
                // loop through mc_use_next.
                if (((($signed(cmd.data.arg3) <= sample) ||
                      (mc_group_orig_within[sample] != 0))) &&
                    (ich_error > 0))
                    maxima[unit][2][k] = ich_error;
            end
        end
    end
    for (k = 0; k < 4; ++k) begin
        // Bit length of the largest nonnegative error equals the bit
        // length of their OR. Keep the exact maxima for the saved state.
        for (kind = 0; kind < 3; ++kind)
            for (i = 0; i <= MC_MAX_RESULTS; ++i)
                log_input[k][kind] |= maxima[k][kind][i];
        // Only the three maxima commute. Residual and midpoint slot
        // assignments above retain their original last-writer priority.
        for (kind = 0; kind < 3; ++kind)
            for (span = 1; span <= MC_MAX_RESULTS; span = span * 2)
                for (i = 0; i + span <= MC_MAX_RESULTS; i = i + 2*span)
                    if (maxima[k][kind][i+span] > maxima[k][kind][i])
                        maxima[k][kind][i] = maxima[k][kind][i+span];
        mc_ng_max_error[k] = maxima[k][0][0];
        mc_ng_max_mid_error[k] = maxima[k][1][0];
        mc_ng_max_ich_error[k] = maxima[k][2][0];
        if (mc_use_next) begin
            mc_eff_max_error[k] = log_input[k][0];
            mc_eff_max_mid_error[k] = log_input[k][1];
            mc_eff_max_ich_error[k] = log_input[k][2];
        end else begin
            mc_eff_max_error[k] = mc_group_max_error[k];
            mc_eff_max_mid_error[k] = mc_group_max_mid_error[k];
            mc_eff_max_ich_error[k] = mc_group_max_ich_error[k];
        end
        for (sample = 0; sample < 3; ++sample) begin
            if (mc_use_next) begin
                mc_eff_size[k][sample] = 0;
                for (i = 0; i <= MC_MAX_RESULTS; ++i)
                    if (matches_slot[k][sample][i] && !(|(matches_slot[k][sample] >> (i+1))))
                        mc_eff_size[k][sample] |= slot_bits[i];
                mc_eff_midpoint[k][sample] = mc_ng_midpoint[k][sample];
            end else begin
                mc_eff_size[k][sample] = mc_residual_size(int'($signed(mc_group_residual[k][sample])));
                mc_eff_midpoint[k][sample] = int'(mc_group_midpoint[k][sample]);
            end
        end
    end
end

always_comb begin
    mc_dec_depth = 0;
    mc_dec_max_pfx = 0;
    mc_dec_max_bits_group = (3 * MODE_COMMIT_BITS_PER_PIXEL + 15) >> 4;
    mc_dec_adj_fullness = mc_group_fullness;
    mc_dec_force = 0;
    mc_dec_bug_fix = (MODE_COMMIT_BITS_PER_PIXEL * MODE_COMMIT_SLICE_WIDTH) & 15;
    if (((mc_dec_bug_fix != 0) &&
         (mc_group_chunk_bits + mc_dec_max_bits_group + 8 == MODE_COMMIT_CHUNK_SIZE * 8)) ||
        (mc_group_chunk_bits + mc_dec_max_bits_group + 8 > MODE_COMMIT_CHUNK_SIZE * 8)) begin
        mc_dec_adj_fullness = mc_dec_adj_fullness - 8;
        if (mc_dec_adj_fullness < mc_dec_max_bits_group - MODE_COMMIT_UNITS_PER_GROUP)
            mc_dec_force = 1;
    end else if ((MODE_COMMIT_VBR_ENABLE == 0) &&
                 (mc_group_pixel_count >= MODE_COMMIT_INITIAL_XMIT_DELAY)) begin
        if (mc_dec_adj_fullness < mc_dec_max_bits_group - MODE_COMMIT_UNITS_PER_GROUP)
            mc_dec_force = 1;
    end

    mc_dec_ich_disallow = 0;
    mc_dec_all_within = 1;
    for (mc_dec_i = 0; mc_dec_i < 4; ++mc_dec_i) begin
        mc_dec_qlevel[mc_dec_i] = 0;
        mc_dec_adj_pred[mc_dec_i] = 0;
        if (mc_dec_i < MODE_COMMIT_UNITS_PER_GROUP) begin
            mc_dec_qlevel[mc_dec_i] = mc_map_qp(mc_eff_qp, MODE_COMMIT_UNIT_CTYPE[mc_dec_i]);
            mc_dec_adj_pred[mc_dec_i] = mc_qp_adj_pred_size(mc_dec_i);
        end
    end
    if ((MODE_COMMIT_BITS_PER_COMPONENT == 16) &&
        (3 * mc_dec_qlevel[0] <= 3 - mc_dec_adj_pred[0]))
        mc_dec_ich_disallow = 1;
    for (mc_dec_i = 0; mc_dec_i < 3; ++mc_dec_i)
        if (mc_eff_orig_within[mc_dec_i] == 0) mc_dec_all_within = 0;
    mc_dec_alt_size = MODE_COMMIT_CPNT_BIT_DEPTH[0] + 1 - mc_map_qp(mc_eff_qp, 0);
    mc_dec_ich = 0;
    if ((mc_dec_all_within != 0) && (mc_dec_force == 0) && (mc_dec_ich_disallow == 0))
        mc_dec_ich = mc_ich_decision(mc_dec_adj_pred[0], mc_dec_alt_size);

    for (mc_dec_i = 0; mc_dec_i < 4; ++mc_dec_i) begin
        mc_dec_midpoint[mc_dec_i] = 0;
        mc_dec_rc_size[mc_dec_i] = 0;
        mc_dec_predicted[mc_dec_i] = mc_group_predicted[mc_dec_i];
        mc_dec_max_size[mc_dec_i] = 0;
        for (mc_dec_j = 0; mc_dec_j < 3; ++mc_dec_j)
            mc_dec_required[mc_dec_i][mc_dec_j] = 0;
        // Evaluate non-ICH candidates independently of the cost comparison.
        if (mc_dec_i < MODE_COMMIT_UNITS_PER_GROUP) begin
            mc_dec_depth = MODE_COMMIT_CPNT_BIT_DEPTH[MODE_COMMIT_UNIT_CTYPE[mc_dec_i]];
            for (mc_dec_j = 0; mc_dec_j < 3; ++mc_dec_j) begin
                mc_dec_required[mc_dec_i][mc_dec_j] = mc_eff_size[mc_dec_i][mc_dec_j];
                if (mc_dec_required[mc_dec_i][mc_dec_j] > mc_dec_max_size[mc_dec_i])
                    mc_dec_max_size[mc_dec_i] = mc_dec_required[mc_dec_i][mc_dec_j];
            end
            if ((mc_dec_force != 0) ||
                (mc_dec_max_size[mc_dec_i] >= mc_dec_depth - mc_dec_qlevel[mc_dec_i])) begin
                mc_dec_max_size[mc_dec_i] = mc_dec_depth - mc_dec_qlevel[mc_dec_i];
                for (mc_dec_j = 0; mc_dec_j < 3; ++mc_dec_j)
                    mc_dec_required[mc_dec_i][mc_dec_j] = mc_dec_max_size[mc_dec_i];
            end
            mc_dec_max_pfx = mc_max_residual_size(MODE_COMMIT_UNIT_CTYPE[mc_dec_i], mc_eff_qp) +
                             ((mc_dec_i == 0 && mc_dec_ich_disallow == 0) ? 1 : 0) -
                             mc_dec_adj_pred[mc_dec_i];
            if ((MODE_COMMIT_BITS_PER_COMPONENT == 16) && (mc_dec_i == 0) &&
                (mc_dec_qlevel[mc_dec_i] == 0) && (mc_dec_ich_disallow != 0) &&
                (mc_dec_max_pfx + 16 * 3 > 61)) begin
                // Preserve the current sub-C ordering: prefix_value is compared
                // after max_pfx_size has been assigned the same value.
                mc_dec_max_pfx = 61 - 16 * 3;
                if (61 - 16 * 3 >= mc_dec_max_pfx) begin
                    mc_dec_max_size[mc_dec_i] = mc_dec_depth - mc_dec_qlevel[mc_dec_i];
                    for (mc_dec_j = 0; mc_dec_j < 3; ++mc_dec_j)
                        mc_dec_required[mc_dec_i][mc_dec_j] = mc_dec_max_size[mc_dec_i];
                end
            end
            mc_dec_midpoint[mc_dec_i] =
                (mc_dec_max_size[mc_dec_i] == mc_dec_depth - mc_dec_qlevel[mc_dec_i]);
            mc_dec_rc_size[mc_dec_i] = mc_dec_max_size[mc_dec_i] * 3 + 1;
            if (mc_dec_midpoint[mc_dec_i] != 0)
                for (mc_dec_j = 0; mc_dec_j < 3; ++mc_dec_j)
                    mc_dec_required[mc_dec_i][mc_dec_j] = mc_dec_max_size[mc_dec_i];
            mc_dec_predicted[mc_dec_i] = (2 + mc_dec_required[mc_dec_i][0] +
                                      mc_dec_required[mc_dec_i][1] +
                                      2 * mc_dec_required[mc_dec_i][2]) >> 2;
        end
        mc_midpoint_candidate[mc_dec_i] = mc_dec_midpoint[mc_dec_i];
        if (mc_dec_ich != 0) begin
            mc_dec_midpoint[mc_dec_i] = 0;
            mc_dec_rc_size[mc_dec_i] = mc_dec_i == 0 ? MODE_COMMIT_ICH_INDICES_IN_GROUP * 5 + 1 : 0;
            mc_dec_predicted[mc_dec_i] = mc_group_predicted[mc_dec_i];
        end
    end
end

integer mc_dec_write_count;
integer mc_dec_width_samples;
integer mc_dec_midpoint_units;
mc_override_st mc_result_writes [0:MC_MAX_WRITES-1];
integer mc_result_write_count_c;
logic [31:0] mc_dec_left [0:3];
integer mc_left_index;
integer mc_start_hpos;
integer mc_dw_i, mc_dw_j;
integer mc_ow_i, mc_ow_j;
integer mc_left_i, mc_left_j, mc_left_k;

always_comb begin
    mc_start_hpos = mc_eff_hpos - 2;
    // Closed form of the original sample-major/unit-minor counting loop: the
    // MC_MAX_WRITES guard is never reached (at most 3 x 4 = 12 writes), the
    // width test depends only on the sample and the midpoint test only on the
    // unit, and ICH (which leaves every mc_dec_midpoint at 0) contributes
    // exactly 3 x NUM_COMPONENTS writes.  The mc_dec_writes array that the
    // loop filled was never read.
    mc_dec_width_samples = 1;
    for (mc_dw_i = 1; mc_dw_i < 3; ++mc_dw_i)
        if (mc_start_hpos + mc_dw_i <= MODE_COMMIT_SLICE_WIDTH)
            mc_dec_width_samples = mc_dec_width_samples + 1;
    mc_dec_midpoint_units = 0;
    for (mc_dw_j = 0; mc_dw_j < 4; ++mc_dw_j)
        if ((mc_dw_j < MODE_COMMIT_UNITS_PER_GROUP) && (mc_midpoint_candidate[mc_dw_j] != 0))
            mc_dec_midpoint_units = mc_dec_midpoint_units + 1;
    if (mc_dec_ich != 0) mc_dec_write_count = 3 * MODE_COMMIT_NUM_COMPONENTS;
    else mc_dec_write_count = mc_dec_width_samples * mc_dec_midpoint_units;
end

always_comb begin
    mc_result_write_count_c = 0;
    for (mc_ow_i = 0; mc_ow_i < MC_MAX_WRITES; ++mc_ow_i) mc_result_writes[mc_ow_i] = '0;
    for (mc_ow_i = 0; mc_ow_i < 3; ++mc_ow_i)
        for (mc_ow_j = 0; mc_ow_j < 4; ++mc_ow_j)
            if ((mc_ow_i == 0 || mc_eff_hpos - 2 + mc_ow_i <= MODE_COMMIT_SLICE_WIDTH) &&
                (mc_ow_j < MODE_COMMIT_UNITS_PER_GROUP) && (mc_result_midpoint[mc_ow_j] != 0) &&
                (mc_result_write_count_c < MC_MAX_WRITES)) begin
                mc_result_writes[mc_result_write_count_c].cpnt = 8'(MODE_COMMIT_UNIT_CTYPE[mc_ow_j]);
                mc_result_writes[mc_result_write_count_c].index =
                    16'(mc_eff_hpos - 2 + MODE_COMMIT_UNIT_START_HPOS[mc_ow_j] + mc_ow_i + 5);
                mc_result_writes[mc_result_write_count_c].value = mc_eff_midpoint[mc_ow_j][mc_ow_i];
                mc_result_write_count_c = mc_result_write_count_c + 1;
            end
    if (mc_result_ich != 0)
        for (mc_ow_i = 0; mc_ow_i < 3; ++mc_ow_i)
            for (mc_ow_j = 0; mc_ow_j < 4; ++mc_ow_j)
                if ((mc_ow_j < MODE_COMMIT_NUM_COMPONENTS) && (mc_result_write_count_c < MC_MAX_WRITES)) begin
                    mc_result_writes[mc_result_write_count_c].cpnt = 8'(mc_ow_j);
                    mc_result_writes[mc_result_write_count_c].index = 16'(mc_eff_hpos - 2 + mc_ow_i + 5);
                    mc_result_writes[mc_result_write_count_c].value = 32'(mc_group_ich_pixels[mc_ow_i][mc_ow_j]);
                    mc_result_write_count_c = mc_result_write_count_c + 1;
                end
end

always_comb begin
    mc_left_index = mc_eff_hpos;
    if (mc_left_index > MODE_COMMIT_SLICE_WIDTH - 1) mc_left_index = MODE_COMMIT_SLICE_WIDTH - 1;
    mc_left_index = mc_left_index + 5;
end

always_comb begin
    for (mc_left_i = 0; mc_left_i < 4; ++mc_left_i) begin
        mc_dec_left[mc_left_i] = mc_eff_curr(mc_left_i, mc_left_index);
        if (mc_dec_ich != 0) begin
            // ICH writes are sample-major/component-minor. For one component,
            // only the three possible sample addresses can override the base.
            for (mc_left_k = 0; mc_left_k < 3; ++mc_left_k)
                if ((mc_left_i < MODE_COMMIT_NUM_COMPONENTS) &&
                    (mc_start_hpos + mc_left_k + 5 == mc_left_index))
                    mc_dec_left[mc_left_i] = 32'(mc_group_ich_pixels[mc_left_k][mc_left_i]);
        end else begin
            // Preserve the original sample-major/unit-minor overwrite order,
            // but read the midpoint values directly instead of through the
            // former compressed 24-entry mc_dec_writes priority chain.
            for (mc_left_k = 0; mc_left_k < 3; ++mc_left_k)
                for (mc_left_j = 0; mc_left_j < 4; ++mc_left_j)
                    if ((mc_left_k == 0 || mc_start_hpos + mc_left_k <= MODE_COMMIT_SLICE_WIDTH) &&
                        (mc_left_j < MODE_COMMIT_UNITS_PER_GROUP) &&
                        (MODE_COMMIT_UNIT_CTYPE[mc_left_j] == mc_left_i) &&
                        (mc_midpoint_candidate[mc_left_j] != 0) &&
                        (mc_start_hpos + MODE_COMMIT_UNIT_START_HPOS[mc_left_j] +
                         mc_left_k + 5 == mc_left_index))
                        mc_dec_left[mc_left_i] = mc_eff_midpoint[mc_left_j][mc_left_k];
        end
    end
end

integer mc_error_c;
integer mc_mid_error_c;
integer mc_ich_error_c;
integer mc_original_c;
integer mc_candidate_c;
integer mc_adjusted_error_c;
integer mc_adjusted_mid_error_c;
integer mc_adjusted_ich_error_c;
integer mc_build_unit;
integer mc_build_sample;
integer mc_build_cpnt;

always_comb begin
    mc_build_unit = $signed(mc_committed_info[mc_build_index].unit);
    mc_build_sample = $signed(mc_committed_info[mc_build_index].sample);
    mc_build_cpnt = (mc_build_unit >= 0 && mc_build_unit < 4) ?
                    MODE_COMMIT_UNIT_CTYPE[mc_build_unit] : 0;
    mc_original_c = int'(mc_committed[mc_build_index].original);
    mc_error_c = mc_abs(mc_original_c - int'(mc_committed[mc_build_index].normal_recon));
    mc_mid_error_c = mc_abs(mc_original_c - int'(mc_committed[mc_build_index].midpoint_recon));
    mc_candidate_c = 0;
    if ((mc_build_sample >= 0) && (mc_build_sample < 3) &&
        (mc_build_cpnt >= 0) && (mc_build_cpnt < 4))
        mc_candidate_c = int'(mc_group_ich_pixels[mc_build_sample][mc_build_cpnt]);
    mc_ich_error_c = mc_abs(mc_original_c - mc_candidate_c);
    if (DSC_FULL_ICH_ERR_PRECISION == 0) begin
        mc_adjusted_error_c = mc_error_c >> (MODE_COMMIT_BITS_PER_COMPONENT - 8);
        mc_adjusted_mid_error_c = mc_mid_error_c >> (MODE_COMMIT_BITS_PER_COMPONENT - 8);
        mc_adjusted_ich_error_c = mc_ich_error_c >> (MODE_COMMIT_BITS_PER_COMPONENT - 8);
    end else begin
        mc_adjusted_error_c = mc_error_c;
        mc_adjusted_mid_error_c = mc_mid_error_c;
        mc_adjusted_ich_error_c = mc_ich_error_c;
    end
end

`ifdef DSCE_EARLY_BASE
// Current group columns are private until commit. ICH reads the preceding
// group and PQR reads the previous page. Accept each normal result exactly
// when its write is accepted. The overrides still serialize after decision.
wire mc_can_base = mc_state == MC_IDLE && mc_result_count < MC_MAX_RESULTS;
assign pqr_result.rdy = mc_can_base && line_write.rdy;
`else
assign pqr_result.rdy = (mc_result_count < MC_MAX_RESULTS);
`endif
always_comb begin
    cmd.rdy = (mc_state == MC_IDLE) && !mc_response_pending;
`ifdef DSCE_MODE_WAIT
    // Keep the decision in the FIFO instead of polling with status 1.
    // Include a same-cycle PQR transfer, as in the decision datapath.
    if (cmd.vld && cmd.data.opcode == 8'd2 &&
        mc_result_count + int'(pqr_result.vld && pqr_result.rdy) <
            MODE_COMMIT_UNITS_PER_GROUP * $signed(cmd.data.arg3))
        cmd.rdy = 0;
`endif
    resp.vld = mc_response_pending ||
               (cmd.vld && cmd.rdy &&
                (cmd.data.opcode == 8'd1 ||
                 cmd.data.opcode == 8'd2 ||
                 cmd.data.opcode == 8'd3 ||
                 (cmd.data.opcode >= 8'd5 && cmd.data.opcode <= 8'd11)));
    mc_init_response = '0;
    mc_init_response.slice_id = cmd.data.slice_id;
    mc_init_response.group_id = cmd.data.group_id;
    mc_init_response.opcode = cmd.data.opcode;
    mc_simple_response = '0;
    mc_simple_response.slice_id = cmd.data.slice_id;
    mc_simple_response.group_id = cmd.data.group_id;
    mc_simple_response.opcode = cmd.data.opcode;
    mc_simple_valid = 1'b1;
    case (cmd.data.opcode)
      8'd2: begin
          if (mc_eff_result_count < MODE_COMMIT_UNITS_PER_GROUP * $signed(cmd.data.arg3)) begin
              mc_simple_response.status = 8'd1;
              mc_simple_response.value0 = mc_eff_result_count;
              mc_simple_response.value1 = MODE_COMMIT_UNITS_PER_GROUP * $signed(cmd.data.arg3);
          end else begin
              mc_simple_response.value0 = mc_dec_force;
              mc_simple_response.value1 = mc_dec_ich;
              mc_simple_response.value2 = mc_dec_write_count;
          end
      end
      8'd3: begin
          if (!mc_commit_queued) begin
              mc_simple_response.status = 8'd1;
              mc_simple_response.value0 = mc_committed_count + mc_result_write_count;
              mc_simple_response.value1 = 0;
          end else begin
              mc_simple_response.status = 8'd0;
              mc_simple_response.value0 = mc_result_force_mpp;
              mc_simple_response.value1 = mc_result_ich;
              mc_simple_response.value2 = mc_result_write_count;
          end
      end
      8'd5, 8'd6, 8'd7, 8'd8, 8'd9, 8'd10, 8'd11: mc_simple_response.status = 8'd0;
      default: mc_simple_valid = 1'b0;
    endcase
    resp.data = mc_response_pending ? mc_response :
                (cmd.data.opcode == 8'd1 ? mc_init_response : mc_simple_response);

`ifdef DSCE_EARLY_BASE
    line_write.vld = (mc_can_base && pqr_result.vld) || mc_state == MC_WRITE_OVERRIDE;
    line_write.data = '0;
    line_write.data.slice_id = mc_slice_id;
    if (mc_state != MC_WRITE_OVERRIDE) begin
        line_write.data.slice_id = pqr_result.data.slice;
        line_write.data.component = 8'(MODE_COMMIT_UNIT_CTYPE[mc_in_info.unit]);
        line_write.data.address = mc_in_info.hpos + 16'd5;
        line_write.data.sample = 32'(mc_in_pixels.normal_recon);
`else
    line_write.vld = (mc_state == MC_WRITE_BASE) || (mc_state == MC_WRITE_OVERRIDE);
    line_write.data = '0;
    line_write.data.slice_id = mc_slice_id;
    if (mc_state == MC_WRITE_BASE) begin
        line_write.data.component = 8'(MODE_COMMIT_UNIT_CTYPE[mc_committed_info[mc_base_index].unit]);
        line_write.data.address = mc_committed_info[mc_base_index].hpos + 16'd5;
        line_write.data.sample = 32'(mc_committed[mc_base_index].normal_recon);
`endif
    end else begin
        line_write.data.component = mc_result_writes[mc_override_index].cpnt;
        line_write.data.address = mc_result_writes[mc_override_index].index;
        line_write.data.sample = mc_result_writes[mc_override_index].value;
    end

    left_recon.vld = (mc_state == MC_LEFT);
    left_recon.data = '0;
    left_recon.data.slice_id = mc_slice_id;
    left_recon.data.group_id = mc_group_id;
    left_recon.data.component = 8'(mc_commit_index);
    left_recon.data.sample = (mc_commit_index >= 0 && mc_commit_index < 4) ?
                             mc_left_values[mc_commit_index] : 0;

    recon.vld = (mc_state == MC_RECON);
    recon.data = '0;
    recon.data.slice_id = mc_slice_id;
    recon.data.x = 16'(mc_recon_x);
    recon.data.y = 16'(mc_vpos);
    recon.data.component = 8'(mc_recon_component);
`ifdef DSCE_COMPACT_LINE_STORE
    recon.data.sample = mc_row_sample[mc_recon_component];
`else
    recon.data.sample = mc_curr[mc_recon_component][mc_recon_x+5];
`endif

    commit.vld = (mc_state == MC_DONE);
    commit.data = '0;
    commit.data.slice_id = mc_slice_id;
    commit.data.group_id = mc_group_id;
    commit.data.last = 8'd1;
end

wire mc_soft_reset = cmd.vld && cmd.rdy && (cmd.data.opcode == 8'd1);
`ifdef DSCE_COMPACT_LINE_STORE
`ifdef DSCE_LOCAL_RECON
// Only RGB888 bitstream-only engines use this specialization. Each successful
// group contains a normal PQR result for the last valid column of every
// active component. mc_eff_curr selects it (including a simultaneous final
// transfer) before the ICH / midpoint override. No previous column is read.
`ifndef DSCE_NO_RECON_PROBE
    $error("Local reconstruction requires a bitstream-only engine");
`endif
if (MODE_COMMIT_NUM_COMPONENTS != 3 || MODE_COMMIT_UNITS_PER_GROUP != 3 ||
    DSC_NATIVE_422 != 0 || DSC_NATIVE_420 != 0 || DSC_CONVERT_RGB != 1)
    $error("Unsupported reconstruction geometry");
for (genvar c=0; c<4; ++c) assign mc_row_sample[c] = DERIVED_COMPONENT_INIT_VALUE[c];
`ifdef VERILATOR
always_ff @(posedge clk) if (rst_n && mc_use_next &&
        mc_eff_result_count >= MODE_COMMIT_UNITS_PER_GROUP * $signed(cmd.data.arg3)) begin
    for (int c=0; c<3; ++c) begin
        logic present;
        present = mc_accept_pqr && int'(mc_in_info.unit) == c &&
                  int'(mc_in_info.hpos) + 5 == mc_left_index;
        for (int k=0; k<MC_MAX_RESULTS; ++k)
            if (k < mc_result_count && int'(mc_info[k].unit) == c &&
                int'(mc_info[k].hpos) + 5 == mc_left_index) present = 1;
        assert (present);
    end
end
`endif
`else
// In the frame protocol each decision is followed by a complete drain
// before another decision or reconstruction. The existing bypass tree
// handles this group's results. Mirror the ordered base/override handshakes
// into one bank per component instead of writing all slots in parallel.
localparam int MC_ADDR_BITS = MODE_COMMIT_SLICE_WIDTH > 1 ? $clog2(MODE_COMMIT_SLICE_WIDTH) : 1;
wire [MC_ADDR_BITS-1:0] mc_rd_col = MC_ADDR_BITS'(mc_state == MC_RECON ? mc_recon_x : mc_left_index - 5);
wire [31:0] mc_wr_col = int'(line_write.data.address) - 5;
for (genvar c = 0; c < 4; ++c) begin : recon_bank
    if (c < MODE_COMMIT_NUM_COMPONENTS) begin : active
`ifdef DSCE_BAND_STREAM
        localparam int SAMPLE_BITS = MODEL_CPNT_DEPTH[c];
`else
        localparam int SAMPLE_BITS = 32;
`endif
        logic [SAMPLE_BITS-1:0] samples [0:MODE_COMMIT_SLICE_WIDTH-1];
        logic [MODE_COMMIT_SLICE_WIDTH-1:0] written;
        assign mc_row_sample[c] = written[mc_rd_col] ? 32'(samples[mc_rd_col]) :
                                  DERIVED_COMPONENT_INIT_VALUE[c];
        always_ff @(posedge clk) begin
            if (!rst_n || mc_soft_reset)
                written <= '0;
            else if (line_write.vld && line_write.rdy &&
                     line_write.data.component == c && mc_wr_col < MODE_COMMIT_SLICE_WIDTH) begin
                samples[mc_wr_col] <= SAMPLE_BITS'(line_write.data.sample);
`ifdef VERILATOR
                assert (32'(SAMPLE_BITS'(line_write.data.sample)) == line_write.data.sample);
`endif
                written[mc_wr_col] <= 1'b1;
            end
        end
    end else begin : inactive
        assign mc_row_sample[c] = DERIVED_COMPONENT_INIT_VALUE[c];
    end
end
`endif
`endif


always_ff @(posedge clk) begin
    if (!rst_n || mc_soft_reset) begin
        mc_state <= MC_IDLE;
        mc_result_count <= 0;
        mc_committed_count <= 0;
        mc_build_index <= 0;
        mc_group_hpos <= 0;
        mc_group_sample_count <= 0;
        mc_group_qp <= 0;
        mc_group_prev_qp <= 0;
        mc_group_count <= 0;
        mc_group_fullness <= 0;
        mc_group_chunk_bits <= 0;
        mc_group_pixel_count <= 0;
        mc_group_orig_is_flat <= 0;
        mc_vpos <= 0;
        mc_state_prev_ich <= 0;
        mc_state_ich <= 0;
        mc_result_force_mpp <= 0;
        mc_result_ich <= 0;
        mc_result_write_count <= 0;
        mc_slice_id <= 0;
        mc_group_id <= 0;
        mc_response <= '0;
        mc_response_pending <= 1'b0;
        mc_commit_index <= MODE_COMMIT_NUM_COMPONENTS;
        mc_commit_done <= 1'b1;
        mc_commit_queued <= 1'b0;
        mc_base_index <= 0;
        mc_override_index <= 0;
        mc_recon_component <= 0;
        mc_recon_x <= 0;
        for (mc_i = 0; mc_i < 4; ++mc_i) begin
            mc_group_predicted[mc_i] <= 0;
            mc_group_max_error[mc_i] <= 0;
            mc_group_max_mid_error[mc_i] <= 0;
            mc_group_max_ich_error[mc_i] <= 0;
            mc_state_rc_size[mc_i] <= 0;
            mc_result_midpoint[mc_i] <= 0;
            mc_result_rc_size[mc_i] <= 0;
            mc_result_predicted[mc_i] <= 0;
            mc_left_values[mc_i] <= 0;
            mc_group_residual[mc_i] <= '0;
            mc_group_midpoint[mc_i] <= '0;
            if (mc_i < 3) mc_group_ich_pixels[mc_i] <= '0;
`ifndef DSCE_COMPACT_LINE_STORE
            for (mc_j = 0; mc_j < MC_LINE_SIZE; ++mc_j) begin
                mc_curr[mc_i][mc_j] <= DERIVED_COMPONENT_INIT_VALUE[mc_i];
            end
`endif
        end
        for (mc_i = 0; mc_i < 3; ++mc_i) begin
            mc_group_orig_within[mc_i] <= 0;
            mc_ich_lookup[mc_i] <= 0;
        end
    end else begin
        if (resp.vld && resp.rdy) mc_response_pending <= 1'b0;

        if (pqr_result.vld && pqr_result.rdy) begin
            mc_info[mc_result_count] <= mc_in_info;
            mc_results[mc_result_count] <= mc_in_pixels;
            mc_result_count <= mc_result_count + 1;
        end

        if (cmd.vld && cmd.rdy) begin
            mc_response <= '0;
            mc_response.slice_id <= cmd.data.slice_id;
            mc_response.group_id <= cmd.data.group_id;
            mc_response.opcode <= cmd.data.opcode;
            case (cmd.data.opcode)
              8'd2: begin
                  if (mc_eff_result_count < MODE_COMMIT_UNITS_PER_GROUP * $signed(cmd.data.arg3)) begin
                      mc_response.status <= 8'd1;
                      mc_response.value0 <= mc_eff_result_count;
                      mc_response.value1 <= MODE_COMMIT_UNITS_PER_GROUP * $signed(cmd.data.arg3);
                      mc_response_pending <= !resp.rdy;
                  end else begin
                      // Chronon handle(): build the group, decide it, and commit
                      // its line samples in the accepting tick.
                      mc_commit_queued <= 1'b0;
                      mc_group_hpos <= $signed(cmd.data.arg0);
                      mc_group_sample_count <= $signed(cmd.data.arg3);
                      mc_group_qp <= $signed(cmd.data.arg1);
                      mc_group_prev_qp <= $signed(cmd.data.arg2);
                      mc_group_count <= $signed(cmd.data.group_id);
                      mc_slice_id <= cmd.data.slice_id;
                      mc_group_id <= cmd.data.group_id;
                      mc_committed_count <= mc_eff_result_count;
                      for (mc_i = 0; mc_i < MC_MAX_RESULTS; ++mc_i) begin
                          if (mc_i < mc_eff_result_count) begin
                              mc_committed_info[mc_i] <= (mc_i < mc_result_count) ? mc_info[mc_i] : mc_in_info;
                              mc_committed[mc_i] <= (mc_i < mc_result_count) ? mc_results[mc_i] : mc_in_pixels;
                          end
                      end
                      for (mc_i = 0; mc_i < 4; ++mc_i) begin
                          mc_group_max_error[mc_i] <= mc_ng_max_error[mc_i];
                          mc_group_max_mid_error[mc_i] <= mc_ng_max_mid_error[mc_i];
                          mc_group_max_ich_error[mc_i] <= mc_ng_max_ich_error[mc_i];
                          mc_group_residual[mc_i] <= {MC_RES_BITS'(mc_ng_residual[mc_i][2]),
                              MC_RES_BITS'(mc_ng_residual[mc_i][1]), MC_RES_BITS'(mc_ng_residual[mc_i][0])};
                          mc_group_midpoint[mc_i] <= {MC_BITS'(mc_ng_midpoint[mc_i][2]),
                              MC_BITS'(mc_ng_midpoint[mc_i][1]), MC_BITS'(mc_ng_midpoint[mc_i][0])};
                      end
`ifndef DSCE_COMPACT_LINE_STORE
                      for (mc_i = 0; mc_i < MC_MAX_RESULTS; ++mc_i) begin
                          if (mc_i < mc_result_count) begin
                              mc_curr[MODE_COMMIT_UNIT_CTYPE[$signed(mc_info[mc_i].unit)]]
                                     [$signed(mc_info[mc_i].hpos)+5] <=
                                  mc_results[mc_i].normal_recon;
                          end else if (mc_accept_pqr && (mc_i == mc_result_count)) begin
                              mc_curr[MODE_COMMIT_UNIT_CTYPE[$signed(pqr_result.data.unit)]]
                                     [$signed(pqr_result.data.hpos)+5] <=
                                  MC_BITS'(pqr_result.data.normal_recon);
                          end
                      end
`endif
                      for (mc_i = 0; mc_i < 3; ++mc_i)
                          if (mc_i >= $signed(cmd.data.arg3)) mc_group_orig_within[mc_i] <= 1;
                      mc_state_prev_ich <= mc_state_ich;
                      mc_state_ich <= mc_dec_ich;
                      mc_result_force_mpp <= mc_dec_force;
                      mc_result_ich <= mc_dec_ich;
                      mc_result_write_count <= mc_dec_write_count;
                      for (mc_i = 0; mc_i < 4; ++mc_i) begin
                          mc_result_midpoint[mc_i] <= mc_dec_midpoint[mc_i];
                          mc_state_rc_size[mc_i] <= mc_dec_rc_size[mc_i];
                          mc_result_rc_size[mc_i] <= mc_dec_rc_size[mc_i];
                          mc_result_predicted[mc_i] <= mc_dec_predicted[mc_i];
                          mc_left_values[mc_i] <= mc_dec_left[mc_i];
                      end
                      mc_result_count <= 0;
                      mc_response.value0 <= mc_dec_force;
                      mc_response.value1 <= mc_dec_ich;
                      mc_response.value2 <= mc_dec_write_count;
                      mc_response_pending <= !resp.rdy;
                  end
              end
              8'd3: begin
                  if (!mc_commit_queued) begin
                      mc_commit_queued <= 1'b1;
                      mc_commit_index <= 0;
                      mc_commit_done <= 1'b0;
                      mc_base_index <= 0;
                      mc_override_index <= 0;
                      mc_recon_component <= 0;
                      mc_recon_x <= 0;
`ifndef DSCE_COMPACT_LINE_STORE
                      for (mc_i = 0; mc_i < MC_MAX_WRITES; ++mc_i)
                          if (mc_i < mc_result_write_count)
                              mc_curr[mc_result_writes[mc_i].cpnt][mc_result_writes[mc_i].index]
                                  <= mc_result_writes[mc_i].value;
`endif
`ifndef DSCE_EARLY_BASE
                      if (mc_committed_count > 0) mc_state <= MC_WRITE_BASE;
                      else
`endif
                      if (mc_result_write_count > 0) mc_state <= MC_WRITE_OVERRIDE;
                      else mc_state <= MC_LEFT;
                      mc_response.status <= 8'd1;
                      mc_response.value0 <= mc_committed_count + mc_result_write_count;
                      mc_response.value1 <= 0;
                      mc_response_pending <= 1'b1;
                  end else begin
                      mc_response.value0 <= mc_result_force_mpp;
                      mc_response.value1 <= mc_result_ich;
                      mc_response.value2 <= mc_result_write_count;
                      mc_response_pending <= 1'b1;
                  end
              end
              8'd5: begin
                  for (mc_i = 0; mc_i < 4; ++mc_i)
                      mc_group_predicted[mc_i] <= (cmd.data.arg0 >> (mc_i * 8)) & 32'hff;
                  mc_response_pending <= 1'b1;
              end
              8'd6: begin
                  if (cmd.data.arg0 < 3) begin
                      mc_group_orig_within[cmd.data.arg0] <= (cmd.data.arg1 != 0);
                      mc_ich_lookup[cmd.data.arg0] <= cmd.data.arg2;
`ifdef DSCE_GROUP_ICH
                      for (int c=0; c<3; ++c)
                          mc_group_ich_pixels[cmd.data.arg0][c] <= MC_BITS'(cmd.data.arg3[9*c+:9]);
`endif
                  end
                  mc_response_pending <= 1'b1;
              end
              8'd7: begin
                  if (cmd.data.arg0 < 3) begin
                      mc_group_ich_pixels[cmd.data.arg0][0 +: 2] <= {MC_BITS'(cmd.data.arg2), MC_BITS'(cmd.data.arg1)};
                  end
                  mc_response_pending <= 1'b1;
              end
              8'd8: begin
                  if (cmd.data.arg0 < 3) begin
                      mc_group_ich_pixels[cmd.data.arg0][2 +: 2] <= {MC_BITS'(cmd.data.arg2), MC_BITS'(cmd.data.arg1)};
                  end
                  mc_response_pending <= 1'b1;
              end
              8'd9: begin
                  mc_group_fullness <= $signed(cmd.data.arg0);
                  mc_group_chunk_bits <= $signed(cmd.data.arg1);
                  mc_group_pixel_count <= $signed(cmd.data.arg2);
                  mc_response_pending <= 1'b1;
              end
              8'd10: begin
                  mc_group_orig_is_flat <= $signed(cmd.data.arg0);
`ifdef DSCE_MODE_PACK
                  mc_vpos <= $signed(cmd.data.arg1);
                  for (mc_i = 0; mc_i < 4; ++mc_i)
                      mc_group_predicted[mc_i] <= (cmd.data.arg2 >> (mc_i * 8)) & 32'hff;
`endif
                  mc_response_pending <= 1'b1;
              end
              8'd11: begin
                  mc_vpos <= $signed(cmd.data.arg0);
                  mc_response_pending <= 1'b1;
              end
              default: begin
                  mc_response.status <= 8'd2;
                  mc_response_pending <= 1'b1;
              end
            endcase
        end

        if (mc_state == MC_BUILD) begin
            if ((mc_build_unit >= 0) && (mc_build_unit < MODE_COMMIT_UNITS_PER_GROUP) &&
                (mc_build_sample >= 0) && (mc_build_sample < 3)) begin
                mc_group_residual[mc_build_unit][mc_build_sample]
                    <= MC_RES_BITS'(mc_committed_info[mc_build_index].normal_residual);
                mc_group_midpoint[mc_build_unit][mc_build_sample]
                    <= mc_committed[mc_build_index].midpoint_recon;
`ifndef DSCE_COMPACT_LINE_STORE
                mc_curr[mc_build_cpnt][$signed(mc_committed_info[mc_build_index].hpos)+5]
                    <= mc_committed[mc_build_index].normal_recon;
`endif
                if (mc_adjusted_error_c > mc_group_max_error[mc_build_unit])
                    mc_group_max_error[mc_build_unit] <= mc_adjusted_error_c;
                if (mc_adjusted_mid_error_c > mc_group_max_mid_error[mc_build_unit])
                    mc_group_max_mid_error[mc_build_unit] <= mc_adjusted_mid_error_c;
                if ((mc_group_orig_within[mc_build_sample] != 0) &&
                    (mc_adjusted_ich_error_c > mc_group_max_ich_error[mc_build_unit]))
                    mc_group_max_ich_error[mc_build_unit] <= mc_adjusted_ich_error_c;
            end
            if (mc_build_index == mc_committed_count - 1) mc_state <= MC_DECIDE;
            else mc_build_index <= mc_build_index + 1;
        end

        if (mc_state == MC_DECIDE) begin
            mc_state_prev_ich <= mc_state_ich;
            mc_state_ich <= mc_dec_ich;
            mc_result_force_mpp <= mc_dec_force;
            mc_result_ich <= mc_dec_ich;
            mc_result_write_count <= mc_dec_write_count;
            for (mc_i = 0; mc_i < 4; ++mc_i) begin
                mc_result_midpoint[mc_i] <= mc_dec_midpoint[mc_i];
                mc_state_rc_size[mc_i] <= mc_dec_rc_size[mc_i];
                mc_result_rc_size[mc_i] <= mc_dec_rc_size[mc_i];
                mc_result_predicted[mc_i] <= mc_dec_predicted[mc_i];
                mc_left_values[mc_i] <= mc_dec_left[mc_i];
            end
            mc_response.value0 <= mc_dec_force;
            mc_response.value1 <= mc_dec_ich;
            mc_response.value2 <= mc_dec_write_count;
            mc_response_pending <= 1'b1;
            mc_state <= MC_IDLE;
        end

        if ((mc_state == MC_WRITE_BASE) && line_write.rdy) begin
            if (mc_base_index == mc_committed_count - 1) begin
                mc_committed_count <= 0;
                if (mc_result_write_count > 0) mc_state <= MC_WRITE_OVERRIDE;
                else mc_state <= MC_LEFT;
            end else begin
                mc_base_index <= mc_base_index + 1;
            end
        end
        if ((mc_state == MC_WRITE_OVERRIDE) && line_write.rdy) begin
            if (mc_override_index == mc_result_write_count - 1) mc_state <= MC_LEFT;
            else mc_override_index <= mc_override_index + 1;
        end
        if ((mc_state == MC_LEFT) && left_recon.rdy) begin
            if (mc_commit_index == MODE_COMMIT_NUM_COMPONENTS - 1) begin
                mc_commit_index <= mc_commit_index + 1;
`ifdef DSCE_LOCAL_RECON
                // The private debug image is absent. Architectural writes
                // and the three left-neighbour transfers have all completed.
                mc_state <= MC_DONE;
`else
                if (mc_group_hpos >= MODE_COMMIT_SLICE_WIDTH - 1) mc_state <= MC_RECON;
                else mc_state <= MC_DONE;
`endif
            end else begin
                mc_commit_index <= mc_commit_index + 1;
            end
        end
        if ((mc_state == MC_RECON) && recon.rdy) begin
            if (mc_recon_x == MODE_COMMIT_SLICE_WIDTH - 1) begin
                mc_recon_x <= 0;
                if (mc_recon_component == MODE_COMMIT_NUM_COMPONENTS - 1) mc_state <= MC_DONE;
                else mc_recon_component <= mc_recon_component + 1;
            end else begin
                mc_recon_x <= mc_recon_x + 1;
            end
        end
        if ((mc_state == MC_DONE) && commit.rdy) begin
            mc_commit_done <= 1'b1;
            mc_state <= MC_IDLE;
        end
    end

    if (rst_n && cmd.vld && cmd.rdy &&
        (cmd.data.opcode == 8'd2 || cmd.data.opcode == 8'd3 ||
         (cmd.data.opcode >= 8'd5 && cmd.data.opcode <= 8'd11)))
        mc_response_pending <= !resp.rdy;

    if (rst_n && mc_soft_reset) begin
        mc_response <= '0;
        mc_response.slice_id <= cmd.data.slice_id;
        mc_response.group_id <= cmd.data.group_id;
        mc_response.opcode <= cmd.data.opcode;
        mc_response_pending <= !resp.rdy;
    end
end
