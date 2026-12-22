// User-owned per-SSP entropy implementation; included after generated ports.
// SSP_ID is bound by arch2code for each generated entropy instance (0..3).
localparam int ENT_UNITS = dsce_case_config_pkg::ENTROPY_UNITS_PER_GROUP;
localparam int ENT_QP_ENTRIES = dsce_case_config_pkg::DERIVED_QUANT_TABLE_ENTRIES;
// One prefix plus at most three residuals or ICH indices per unit.
// Only unit zero can add flatness syntax (at most two more events).
function automatic int ent_capacity();
    int slots;
    slots = 0;
    for (int u = 0; u < ENT_UNITS; ++u)
        if (dsce_case_config_pkg::ENTROPY_UNIT_SSP[u] == SSP_ID)
            slots += (u == 0 ? 6 : 4);
    return slots > 0 ? slots : 1;
endfunction
localparam int ENT_MAX_EVENTS = ent_capacity();
localparam int ENT_MAX_RESULTS = 12;
localparam logic ENT_ACTIVE = SSP_ID < dsce_case_config_pkg::MODEL_NUM_SSPS;

integer ent_predicted_size[0:3];
integer ent_prev_primary_qp;
integer ent_ich_selected;
integer ent_prev_ich_selected;
integer ent_first_flat;
integer ent_prev_first_flat;
integer ent_flatness_type;
integer ent_prev_flatness_type;
integer ent_last_rc_size[0:3];
integer ent_last_midpoint[0:3];
integer ent_last_ich_selected;
integer ent_group_orig_within_qerr[0:5];
integer ent_group_ich_lookup[0:5];
integer ent_result_count;
logic signed [31:0] ent_normal_residual[0:3][0:2];
logic signed [31:0] ent_midpoint_residual[0:3][0:2];
logic ent_result_valid[0:3][0:2];

logic [ENT_MAX_EVENTS-1:0][31:0] ent_event_value;
logic [ENT_MAX_EVENTS-1:0][7:0] ent_event_nbits;
integer ent_event_count;
integer ent_event_index;
integer ent_ssp_bits;
logic ent_done_sent;
logic ent_response_pending;
module_response_st ent_response;
module_response_st ent_init_response;
module_response_st ent_resp_comb;
integer ent_slice_id;
integer ent_group_id;

integer calc_event_count;
logic [ENT_MAX_EVENTS-1:0][31:0] calc_event_value;
logic [ENT_MAX_EVENTS-1:0][7:0] calc_event_nbits;
integer calc_ssp_bits;
integer calc_error;
integer calc_predicted_size[0:3];
integer calc_rc_size[0:3];
integer calc_midpoint[0:3];
integer calc_prev_primary_qp;
integer calc_ich_selected;
integer calc_prev_ich_selected;
integer calc_first_flat;
integer calc_flatness_type;
integer calc_orig_within_qerr[0:5];
integer calc_ich_lookup[0:5];
logic [31:0] calc_packed_rc;
logic [31:0] calc_packed_predicted;

integer ent_unit_idx;
integer ent_sample_idx;
integer ent_flat_idx;
integer ent_calc_idx;
integer ent_reset_idx;
integer ent_reset_sample;
integer ent_cpnt_v;
integer ent_ssp_v;
integer ent_qp_v;
integer ent_qlevel_v;
integer ent_adj_size_v;
integer ent_ich_disallow_v;
integer ent_required_size_v[0:2];
integer ent_max_size_v;
integer ent_prefix_v;
integer ent_size_v;
integer ent_max_pfx_v;
integer ent_all_orig_v;
integer ent_alt_size_v;
integer ent_alt_pfx_v;
integer ent_sample_count_v;

function automatic integer ent_clamp(input integer value, input integer lo, input integer hi);
    if (value < lo) return lo;
    if (value > hi) return hi;
    return value;
endfunction

function automatic integer ent_map_qlevel(input integer qp, input integer cpnt);
    integer qlevel;
    integer qp_index;
    begin
        qp_index = ent_clamp(qp, 0, ENT_QP_ENTRIES-1);
        if ((cpnt % 3) == 0) begin
            qlevel = dsce_case_config_pkg::ENTROPY_QUANT_TABLE_LUMA[qp_index];
        end else if ((dsce_case_config_pkg::ENTROPY_NATIVE_420 != 0) && cpnt == 1) begin
            qlevel = dsce_case_config_pkg::ENTROPY_QUANT_TABLE_LUMA[qp_index];
        end else begin
            qlevel = dsce_case_config_pkg::ENTROPY_QUANT_TABLE_CHROMA[qp_index];
            if (dsce_case_config_pkg::ENTROPY_DSC_VERSION_MINOR == 2 &&
                dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[0] ==
                dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[1]) begin
                qlevel = (qlevel > 0) ? qlevel-1 : 0;
            end
        end
        return qlevel;
    end
endfunction

function automatic integer ent_residual_size(input integer eq);
    begin
        if (eq == 0) return 0;
        if (eq >= -1 && eq <= 0) return 1;
        if (eq >= -2 && eq <= 1) return 2;
        if (eq >= -4 && eq <= 3) return 3;
        if (eq >= -8 && eq <= 7) return 4;
        if (eq >= -16 && eq <= 15) return 5;
        if (eq >= -32 && eq <= 31) return 6;
        if (eq >= -64 && eq <= 63) return 7;
        if (eq >= -128 && eq <= 127) return 8;
        if (eq >= -256 && eq <= 255) return 9;
        if (eq >= -512 && eq <= 511) return 10;
        if (eq >= -1024 && eq <= 1023) return 11;
        if (eq >= -2048 && eq <= 2047) return 12;
        if (eq >= -4096 && eq <= 4095) return 13;
        if (eq >= -8192 && eq <= 8191) return 14;
        if (eq >= -16384 && eq <= 16383) return 15;
        if (eq >= -32768 && eq <= 32767) return 16;
        if (eq >= -65536 && eq <= 65535) return 17;
        if (eq >= -131702 && eq <= 131701) return 18;
        return 0;
    end
endfunction

function automatic integer ent_residual(input integer unit, input integer sample, input integer midpoint);
    begin
        if (!ent_result_valid[unit][sample]) return 0;
        if (midpoint != 0) return ent_midpoint_residual[unit][sample];
        return ent_normal_residual[unit][sample];
    end
endfunction

task automatic ent_emit_calc(input integer ssp, input integer value, input integer nbits);
    begin
        if (ssp == SSP_ID) begin
            if (calc_event_count >= ENT_MAX_EVENTS) begin
                calc_error = 2;
            end else begin
                calc_event_value[calc_event_count] = value;
                calc_event_nbits[calc_event_count] = nbits;
                calc_event_count = calc_event_count + 1;
            end
            calc_ssp_bits = calc_ssp_bits + nbits;
        end
    end
endtask

task automatic ent_reset_state;
    begin
        ent_prev_primary_qp <= 0;
        ent_ich_selected <= 0;
        ent_prev_ich_selected <= 0;
        ent_first_flat <= -1;
        ent_prev_first_flat <= -1;
        ent_flatness_type <= 0;
        ent_prev_flatness_type <= 0;
        ent_last_ich_selected <= 0;
        ent_result_count <= 0;
        ent_event_count <= 0;
        ent_event_index <= 0;
        ent_ssp_bits <= 0;
        ent_done_sent <= 1'b1;
        ent_slice_id <= 0;
        ent_group_id <= 0;
        for (ent_reset_idx = 0; ent_reset_idx < 4; ++ent_reset_idx) begin
            ent_predicted_size[ent_reset_idx] <= 0;
            ent_last_rc_size[ent_reset_idx] <= 0;
            ent_last_midpoint[ent_reset_idx] <= 0;
            for (ent_reset_sample = 0; ent_reset_sample < 3; ++ent_reset_sample) begin
                ent_result_valid[ent_reset_idx][ent_reset_sample] <= 1'b0;
                ent_normal_residual[ent_reset_idx][ent_reset_sample] <= 0;
                ent_midpoint_residual[ent_reset_idx][ent_reset_sample] <= 0;
            end
        end
        for (ent_reset_idx = 0; ent_reset_idx < 6; ++ent_reset_idx) begin
            ent_group_orig_within_qerr[ent_reset_idx] <= 0;
            ent_group_ich_lookup[ent_reset_idx] <= 0;
        end
    end
endtask

wire ent_code_ready = cmd.vld && cmd.rdy && cmd.data.opcode == 2 &&
                      ent_result_count >= cmd.data.arg3;

// Full-group combinational next-state and ordered event generation.  Every
// loop has a static bound; only the events owned by SSP_ID are stored.
always_comb begin
    calc_event_count = 0;
    calc_ssp_bits = 0;
    calc_error = 0;
    calc_prev_primary_qp = cmd.data.arg1;
    calc_ich_selected = ent_ich_selected;
    calc_prev_ich_selected = ent_prev_ich_selected;
    calc_first_flat = ent_first_flat;
    calc_flatness_type = ent_flatness_type;
    calc_packed_rc = 0;
    calc_packed_predicted = 0;
    ent_cpnt_v = 0;
    ent_ssp_v = 0;
    ent_qp_v = cmd.data.arg1;
    ent_qlevel_v = 0;
    ent_adj_size_v = 0;
    ent_ich_disallow_v = 0;
    ent_max_size_v = 0;
    ent_prefix_v = 0;
    ent_size_v = 0;
    ent_max_pfx_v = 0;
    ent_all_orig_v = 0;
    ent_alt_size_v = 0;
    ent_alt_pfx_v = 0;
    ent_sample_count_v = cmd.data.arg3;
    for (ent_sample_idx = 0; ent_sample_idx < 3; ++ent_sample_idx) begin
        ent_required_size_v[ent_sample_idx] = 0;
    end
    for (ent_unit_idx = 0; ent_unit_idx < 4; ++ent_unit_idx) begin
        calc_predicted_size[ent_unit_idx] = ent_predicted_size[ent_unit_idx];
        calc_rc_size[ent_unit_idx] = 0;
        calc_midpoint[ent_unit_idx] = 0;
    end
    for (ent_flat_idx = 0; ent_flat_idx < 6; ++ent_flat_idx) begin
        calc_orig_within_qerr[ent_flat_idx] = ent_group_orig_within_qerr[ent_flat_idx];
        calc_ich_lookup[ent_flat_idx] = ent_group_ich_lookup[ent_flat_idx];
    end
    for (ent_calc_idx = 0; ent_calc_idx < ENT_MAX_EVENTS; ++ent_calc_idx) begin
        calc_event_value[ent_calc_idx] = 0;
        calc_event_nbits[ent_calc_idx] = 0;
    end
    // A partial group repeats the rightmost ICH lookup and marks missing
    // samples within qerr; residual values absent from the PQR set read zero.
    for (ent_sample_idx = 0; ent_sample_idx < 3; ++ent_sample_idx) begin
        if (ent_sample_idx >= ent_sample_count_v) begin
            calc_ich_lookup[ent_sample_idx] = ent_sample_count_v > 0 ?
                calc_ich_lookup[ent_sample_count_v-1] : 0;
            calc_orig_within_qerr[ent_sample_idx] = 1;
        end
    end
    if ((cmd.data.group_id & 16'h3) == 0) begin
        calc_first_flat = ent_prev_first_flat;
        calc_flatness_type = ent_prev_flatness_type;
    end

    for (ent_unit_idx = 0; ent_unit_idx < 4; ++ent_unit_idx) begin
        if (ent_unit_idx < ENT_UNITS) begin
            ent_cpnt_v = dsce_case_config_pkg::ENTROPY_UNIT_CPNT[ent_unit_idx];
            ent_ssp_v = dsce_case_config_pkg::ENTROPY_UNIT_SSP[ent_unit_idx];
            ent_qlevel_v = ent_map_qlevel(ent_qp_v, ent_cpnt_v);
            ent_adj_size_v = ent_predicted_size[ent_unit_idx] +
                ent_map_qlevel(ent_prev_primary_qp, ent_cpnt_v) - ent_qlevel_v;
            ent_adj_size_v = ent_clamp(ent_adj_size_v, 0,
                dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[ent_cpnt_v]-ent_qlevel_v-1);
            ent_ich_disallow_v = 0;
            if (dsce_case_config_pkg::ENTROPY_BITS_PER_COMPONENT == 16 &&
                ent_unit_idx == 0 && 3*ent_qlevel_v <= 3-ent_adj_size_v) begin
                ent_ich_disallow_v = 1;
            end
            if (ent_unit_idx == 0) begin
                calc_prev_ich_selected = calc_ich_selected;
            end
            if (ent_unit_idx == 0 && (cmd.data.group_id & 16'h3) == 3 &&
                ent_qp_v >= dsce_case_config_pkg::ENTROPY_FLATNESS_MIN_QP &&
                ent_qp_v <= dsce_case_config_pkg::ENTROPY_FLATNESS_MAX_QP) begin
                ent_emit_calc(ent_ssp_v, ent_prev_first_flat < 0 ? 0 : 1, 1);
            end
            if (ent_unit_idx == 0 && (cmd.data.group_id & 16'h3) == 0 && calc_first_flat >= 0) begin
                if (ent_qp_v >= dsce_case_config_pkg::ENTROPY_SOMEWHAT_FLAT_QP_THRESH) begin
                    ent_emit_calc(ent_ssp_v, calc_flatness_type, 1);
                end else begin
                    calc_flatness_type = 0;
                end
                ent_emit_calc(ent_ssp_v, calc_first_flat, 2);
            end

            if (ent_unit_idx > 0 && calc_ich_selected != 0) begin
                for (ent_flat_idx = 0; ent_flat_idx < 3; ++ent_flat_idx) begin
                    if (dsce_case_config_pkg::ENTROPY_ICH_INDEX_UNIT_MAP[ent_flat_idx] == ent_unit_idx) begin
                        ent_emit_calc(ent_ssp_v, calc_ich_lookup[ent_flat_idx], 5);
                    end
                end
            end else begin
                ent_max_size_v = 0;
                for (ent_sample_idx = 0; ent_sample_idx < 3; ++ent_sample_idx) begin
                    ent_required_size_v[ent_sample_idx] = ent_residual_size(
                        ent_residual(ent_unit_idx, ent_sample_idx, 0));
                    if (ent_required_size_v[ent_sample_idx] > ent_max_size_v) begin
                        ent_max_size_v = ent_required_size_v[ent_sample_idx];
                    end
                end
                if (cmd.data.arg0[0] != 0 || ent_max_size_v >=
                    dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[ent_cpnt_v]-ent_qlevel_v) begin
                    ent_max_size_v = dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[ent_cpnt_v]-ent_qlevel_v;
                    for (ent_sample_idx = 0; ent_sample_idx < 3; ++ent_sample_idx) begin
                        ent_required_size_v[ent_sample_idx] = ent_max_size_v;
                    end
                end
                if (ent_adj_size_v < ent_max_size_v) begin
                    ent_prefix_v = ent_max_size_v-ent_adj_size_v;
                    ent_size_v = ent_max_size_v;
                end else begin
                    ent_prefix_v = 0;
                    ent_size_v = ent_adj_size_v;
                end
                if (ent_unit_idx == 0 && calc_prev_ich_selected != 0 && ent_ich_disallow_v == 0) begin
                    ent_prefix_v = ent_prefix_v + 1;
                end
                calc_ich_selected = 0;
                ent_all_orig_v = 1;
                for (ent_flat_idx = 0; ent_flat_idx < 3; ++ent_flat_idx) begin
                    if (calc_orig_within_qerr[ent_flat_idx] == 0) ent_all_orig_v = 0;
                end

                if (ent_unit_idx == 0 && ent_all_orig_v != 0 && cmd.data.arg0[0] == 0 &&
                    ent_ich_disallow_v == 0 && cmd.data.arg0[1] != 0) begin
                    ent_alt_size_v = dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[0] +
                                     1-ent_map_qlevel(ent_qp_v, 0);
                    ent_alt_pfx_v = calc_prev_ich_selected != 0 ? 0 : ent_alt_size_v-ent_adj_size_v;
                    calc_ich_selected = 1;
                    if (calc_prev_ich_selected != 0) begin
                        ent_emit_calc(ent_ssp_v, 1, ent_alt_pfx_v+1);
                    end else begin
                        ent_emit_calc(ent_ssp_v, 0, ent_alt_pfx_v);
                    end
                    for (ent_flat_idx = 0; ent_flat_idx < 3; ++ent_flat_idx) begin
                        if (dsce_case_config_pkg::ENTROPY_ICH_INDEX_UNIT_MAP[ent_flat_idx] == 0) begin
                            ent_emit_calc(ent_ssp_v, calc_ich_lookup[ent_flat_idx], 5);
                        end
                    end
                    calc_rc_size[0] = 16;
                    for (ent_flat_idx = 1; ent_flat_idx < 4; ++ent_flat_idx) begin
                        calc_rc_size[ent_flat_idx] = 0;
                    end
                end else begin
                    ent_max_pfx_v = dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[ent_cpnt_v]-
                                    ent_qlevel_v + ((ent_unit_idx == 0 && ent_ich_disallow_v == 0) ? 1 : 0)-
                                    ent_adj_size_v;
                    if (dsce_case_config_pkg::ENTROPY_BITS_PER_COMPONENT == 16 &&
                        ent_unit_idx == 0 && ent_qlevel_v == 0 && ent_ich_disallow_v != 0 &&
                        ent_max_pfx_v + 48 > 61) begin
                        ent_max_pfx_v = 13;
                        ent_prefix_v = 13;
                        if (ent_prefix_v >= ent_max_pfx_v) begin
                            ent_prefix_v = ent_max_pfx_v;
                            ent_size_v = dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[ent_cpnt_v]-ent_qlevel_v;
                            ent_max_size_v = ent_size_v;
                            for (ent_sample_idx = 0; ent_sample_idx < 3; ++ent_sample_idx) begin
                                ent_required_size_v[ent_sample_idx] = ent_max_size_v;
                            end
                        end
                    end
                    if (ent_prefix_v == ent_max_pfx_v) begin
                        ent_emit_calc(ent_ssp_v, 0, ent_max_pfx_v);
                    end else begin
                        ent_emit_calc(ent_ssp_v, 1, ent_prefix_v+1);
                    end
                    for (ent_sample_idx = 0; ent_sample_idx < 3; ++ent_sample_idx) begin
                        if (ent_max_size_v ==
                            dsce_case_config_pkg::ENTROPY_CPNT_BIT_DEPTH[ent_cpnt_v]-ent_qlevel_v) begin
                            ent_emit_calc(ent_ssp_v, ent_residual(ent_unit_idx, ent_sample_idx, 1), ent_size_v);
                            calc_midpoint[ent_unit_idx] = 1;
                        end else begin
                            ent_emit_calc(ent_ssp_v, ent_residual(ent_unit_idx, ent_sample_idx, 0), ent_size_v);
                            calc_midpoint[ent_unit_idx] = 0;
                        end
                    end
                    calc_rc_size[ent_unit_idx] = ent_max_size_v*3+1;
                    calc_predicted_size[ent_unit_idx] =
                        (2+ent_required_size_v[0]+ent_required_size_v[1]+2*ent_required_size_v[2]) >> 2;
                end
            end
        end
    end
    for (ent_unit_idx = 0; ent_unit_idx < 4; ++ent_unit_idx) begin
        calc_packed_rc[ent_unit_idx*8 +: 8] = calc_rc_size[ent_unit_idx][7:0];
        calc_packed_predicted[ent_unit_idx*8 +: 8] =
            {calc_midpoint[ent_unit_idx][0], calc_predicted_size[ent_unit_idx][6:0]};
    end
end

always_comb begin
    pqr_result.rdy = !ENT_ACTIVE ? 1'b1 : (!ent_code_ready &&
        (ent_result_count < ENT_MAX_RESULTS || pqr_result.data.unit >= ENT_UNITS));
    cmd.rdy = !ent_response_pending && ent_done_sent;
    resp.vld = ent_response_pending || (cmd.vld && cmd.rdy);
    ent_init_response = '0;
    ent_init_response.slice_id = cmd.data.slice_id;
    ent_init_response.group_id = cmd.data.group_id;
    ent_init_response.opcode = cmd.data.opcode;
    ent_resp_comb = ent_init_response;
    ent_resp_comb.status = 8'd0;
    case (cmd.data.opcode)
      8'd1: begin end
      8'd6: begin
          if (cmd.data.arg0 >= 6) ent_resp_comb.status = 8'd2;
      end
      8'd7: begin end
      8'd2: begin
          if (ent_result_count < $signed(cmd.data.arg3)) begin
              ent_resp_comb.status = 8'd1;
              ent_resp_comb.value0 = ent_result_count;
              ent_resp_comb.value1 = cmd.data.arg3;
          end else if (calc_error != 0) begin
              ent_resp_comb.status = 8'd2;
          end else begin
              ent_resp_comb.value0 = calc_ssp_bits;
              ent_resp_comb.value1 = calc_packed_rc;
              ent_resp_comb.value2 = calc_packed_predicted;
          end
      end
      8'd3: begin
          ent_resp_comb.value0 = {ent_last_midpoint[3][0], ent_last_midpoint[2][0],
                                  ent_last_midpoint[1][0], ent_last_midpoint[0][0]};
          ent_resp_comb.value1 = ent_first_flat;
          ent_resp_comb.value2 = ent_last_ich_selected;
      end
      8'd4: begin
          if (cmd.data.arg0 < 4) begin
              ent_resp_comb.value0 = ent_last_rc_size[cmd.data.arg0];
              ent_resp_comb.value1 = ent_predicted_size[cmd.data.arg0];
              ent_resp_comb.value2 = ent_last_midpoint[cmd.data.arg0];
          end else begin
              ent_resp_comb.status = 8'd2;
          end
      end
      default: ent_resp_comb.status = 8'd2;
    endcase
    resp.data = ent_response_pending ? ent_response : ent_resp_comb;
    syntax.vld = !ent_done_sent;
    syntax.data = '0;
    syntax.data.slice_id = ent_slice_id;
    syntax.data.group_id = ent_group_id;
    syntax.data.ssp = SSP_ID;
    if (ent_event_index < ent_event_count) begin
        syntax.data.data = ent_event_value[ent_event_index];
        syntax.data.nbits = ent_event_nbits[ent_event_index];
    end else begin
        syntax.data.data = ent_event_count;
        syntax.data.nbits = 8'hff;
    end
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        ent_response_pending <= 1'b0;
        ent_response <= '0;
        ent_reset_state();
    end else begin
        if (resp.vld && resp.rdy) ent_response_pending <= 1'b0;
        if (syntax.vld && syntax.rdy) begin
            if (ent_event_index < ent_event_count) begin
                ent_event_index <= ent_event_index + 1;
            end else begin
                ent_done_sent <= 1'b1;
            end
        end
        if (ENT_ACTIVE && pqr_result.vld && pqr_result.rdy && pqr_result.data.unit < ENT_UNITS) begin
            ent_result_count <= ent_result_count + 1;
            if (pqr_result.data.sample < 3) begin
                ent_normal_residual[pqr_result.data.unit][pqr_result.data.sample] <= pqr_result.data.normal_residual;
                ent_midpoint_residual[pqr_result.data.unit][pqr_result.data.sample] <= pqr_result.data.midpoint_residual;
                ent_result_valid[pqr_result.data.unit][pqr_result.data.sample] <= 1'b1;
            end
        end
        if (cmd.vld && cmd.rdy) begin
            ent_response_pending <= 1'b1;
            ent_response <= '0;
            ent_response.slice_id <= cmd.data.slice_id;
            ent_response.group_id <= cmd.data.group_id;
            ent_response.opcode <= cmd.data.opcode;
            case (cmd.data.opcode)
                1: begin
                    ent_reset_state();
                    ent_response_pending <= !resp.rdy;
                end
                6: begin
                    if (cmd.data.arg0 < 6) begin
                        ent_group_orig_within_qerr[cmd.data.arg0] <= cmd.data.arg1;
                        ent_group_ich_lookup[cmd.data.arg0] <= cmd.data.arg2;
                    end else begin
                        ent_response.status <= 2;
                    end
                end
                7: begin
                    ent_prev_first_flat <= $signed(cmd.data.arg0)-1;
                    ent_prev_flatness_type <= cmd.data.arg1;
`ifdef DSCE_GROUP_ICH
                    // Opcode 2 still extends partial groups at the right edge.
                    for (int i=0; i<3; ++i) begin
                        ent_group_orig_within_qerr[i] <= 32'(cmd.data.arg2[6*i+5]);
                        ent_group_ich_lookup[i] <= 32'(cmd.data.arg2[6*i+:5]);
                    end
`endif
                end
                2: begin
                    if (ent_result_count < cmd.data.arg3) begin
                        ent_response.status <= 1;
                        ent_response.value0 <= ent_result_count;
                        ent_response.value1 <= cmd.data.arg3;
                    end else if (calc_error != 0) begin
                        ent_response.status <= 2;
                        ent_result_count <= 0;
                    end else begin
                        ent_result_count <= 0;
                        ent_slice_id <= cmd.data.slice_id;
                        ent_group_id <= cmd.data.group_id;
                        ent_event_count <= calc_event_count;
                        ent_event_index <= 0;
                        ent_ssp_bits <= calc_ssp_bits;
                        ent_done_sent <= 1'b0;
                        ent_response.value0 <= calc_ssp_bits;
                        ent_response.value1 <= calc_packed_rc;
                        ent_response.value2 <= calc_packed_predicted;
                        ent_prev_primary_qp <= calc_prev_primary_qp;
                        ent_ich_selected <= calc_ich_selected;
                        ent_prev_ich_selected <= calc_prev_ich_selected;
                        ent_first_flat <= calc_first_flat;
                        ent_flatness_type <= calc_flatness_type;
                        ent_last_ich_selected <= calc_ich_selected;
                        for (ent_reset_idx = 0; ent_reset_idx < 4; ++ent_reset_idx) begin
                            ent_predicted_size[ent_reset_idx] <= calc_predicted_size[ent_reset_idx];
                            ent_last_rc_size[ent_reset_idx] <= calc_rc_size[ent_reset_idx];
                            ent_last_midpoint[ent_reset_idx] <= calc_midpoint[ent_reset_idx];
                            for (ent_reset_sample = 0; ent_reset_sample < 3; ++ent_reset_sample) begin
                                ent_result_valid[ent_reset_idx][ent_reset_sample] <= 1'b0;
                            end
                        end
                        ent_event_value <= calc_event_value;
                        ent_event_nbits <= calc_event_nbits;
                    end
                end
                3: begin
                    ent_response.value0 <= {ent_last_midpoint[3][0], ent_last_midpoint[2][0],
                                            ent_last_midpoint[1][0], ent_last_midpoint[0][0]};
                    ent_response.value1 <= ent_first_flat;
                    ent_response.value2 <= ent_last_ich_selected;
                end
                4: begin
                    if (cmd.data.arg0 < 4) begin
                        ent_response.value0 <= ent_last_rc_size[cmd.data.arg0];
                        ent_response.value1 <= ent_predicted_size[cmd.data.arg0];
                        ent_response.value2 <= ent_last_midpoint[cmd.data.arg0];
                    end else begin
                        ent_response.status <= 2;
                    end
                end
                default: begin
                    ent_response.status <= 2;
                end
            endcase
            // Chronon's handle() completes in the accepting tick.  Only hold the
            // response when the downstream channel is not ready.
            if (resp.rdy) begin
                ent_response_pending <= 1'b0;
            end else begin
                ent_response <= ent_resp_comb;
                ent_response_pending <= 1'b1;
            end
        end
    end
end
