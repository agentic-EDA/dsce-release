// User-owned FlatnessUnit implementation.  Arithmetic and state ordering
// follow subc/flatness.c; command and original-line sequencing follow
// chronon/full/include/stream_units.hpp.
import dsce_case_config_pkg::*;

localparam int FLAT_GROUPS_PER_SUPERGROUP = 4;
localparam int FLAT_PADDING_LEFT = 5;

module_command_st flat_request;
module_response_st flat_response;
module_response_st flat_init_response;
// The current check and four lookahead checks start three pixels apart, each inspecting at most seven
// samples. All participating taps are loaded before flat_active ends.
localparam int FLAT_TAPS = 3 * FLAT_GROUPS_PER_SUPERGROUP + 7;
// Pixel frontend returns unsigned original samples, including the
// extra reversible chroma bit. Standalone tests retain the full ABI.
`ifdef DSCE_COMPACT_LINE_STORE
localparam int FLAT_BITS = DSC_CONVERT_RGB == 0 ? DSC_BITS_PER_COMPONENT :
    (INPUT_BITS_PER_COMPONENT == 16 ? 16 : INPUT_BITS_PER_COMPONENT + 1);
`else
localparam int FLAT_BITS = 32;
`endif
wire [FLAT_BITS-1:0] flat_orig [0:FLATNESS_NUM_COMPONENTS-1][0:FLAT_TAPS-1];
int signed flat_first_flat, flat_prev_first_flat;
int signed flat_flatness_type, flat_prev_flatness_type;
int signed flat_orig_is_flat, flat_prev_is_flat;
int signed flat_cpnt, flat_read_index, flat_previous_qp;
logic flat_active, flat_awaiting, flat_response_pending;
`ifdef DSCE_FLAT_BURST
logic [4:0] flat_sent;
`endif

wire signed [31:0] flat_base = $signed(flat_request.arg0) + FLAT_PADDING_LEFT;

`ifdef DSCE_FLAT_WINDOW
// Current tests inspect [0,3] and [1,6]. Only the final eligible
// supergroup phase observes the four shifted windows through tap 18.
wire flat_lookahead = flat_request.group_id[1:0] == 3 &&
    $signed(flat_request.arg1) >= FLATNESS_MIN_QP &&
    $signed(flat_request.arg1) <= FLATNESS_MAX_QP;
wire signed [31:0] flat_limit = flat_lookahead ? FLAT_TAPS : 7;
localparam int FLAT_PASSES = 1;
if (FLAT_BITS != 9 || FLATNESS_NUM_COMPONENTS != 3) begin : bad_window
    $error("packed flatness requires three nine-bit lanes");
end
`else
localparam int flat_limit = FLAT_TAPS;
localparam int FLAT_PASSES = FLATNESS_NUM_COMPONENTS;
`endif

// Fill one slot per accepted response. Each check can see all banks.
localparam int FLAT_LANES = 8;
wire signed [31:0] flat_slot = flat_read_index - flat_base;
for (genvar b = 0; b < FLAT_TAPS; b += FLAT_LANES) begin : tap_bank
    localparam int N = (FLAT_TAPS-b < FLAT_LANES) ? FLAT_TAPS-b : FLAT_LANES;
    logic [N-1:0][FLAT_BITS-1:0] taps [0:FLATNESS_NUM_COMPONENTS-1];
    always_ff @(posedge clk)
        if (rst_n && orig_resp.vld && orig_resp.rdy && flat_slot >= b && flat_slot < b+N)
`ifdef DSCE_FLAT_WINDOW
            for (int c=0; c<3; ++c)
                taps[c][flat_slot-b] <= orig_resp.data.sample[9*c+:9];
`else
            taps[flat_cpnt][flat_slot-b] <= FLAT_BITS'(orig_resp.data.sample);
`endif
    for (genvar c = 0; c < FLATNESS_NUM_COMPONENTS; ++c) begin : component
        for (genvar i = 0; i < N; ++i) begin : sample
            assign flat_orig[c][b+i] = taps[c][i];
        end
    end
end

function automatic int signed flat_map_qp_to_qlevel(input int signed qp_value,
                                                     input int signed cpnt);
    int signed qlevel;
    begin
        if ((cpnt % 3) == 0)
            qlevel = FLATNESS_QUANT_TABLE_LUMA[qp_value];
        else if (FLATNESS_NATIVE_420 != 0 && cpnt == 1)
            qlevel = FLATNESS_QUANT_TABLE_LUMA[qp_value];
        else begin
            qlevel = FLATNESS_QUANT_TABLE_CHROMA[qp_value];
            if (FLATNESS_DSC_VERSION_MINOR == 2 &&
                FLATNESS_CPNT_BIT_DEPTH[0] ==
                FLATNESS_CPNT_BIT_DEPTH[1])
                qlevel = qlevel > 0 ? qlevel - 1 : 0;
        end
        return qlevel;
    end
endfunction

function automatic int signed flat_quant_divisor(input int signed qlevel);
    begin
        // DSC QuantDivisor table: 1, 2, 4, ..., 65536.
        return 32'sd1 <<< qlevel;
    end
endfunction

function automatic int signed flat_check_orig(input int signed primary_qp,
                                               input int signed distance);
    int signed hpos;
    int signed thresh [0:3];
    int signed i, cpnt, max_value, min_value, sample, adjusted_qp, vf_thresh;
    int signed somewhat_flat, very_flat;
    begin
        hpos = $signed(flat_request.arg0) + distance;
        adjusted_qp = primary_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA;
        if (adjusted_qp < 0) adjusted_qp = 0;
        for (i = 0; i < 4; ++i)
            thresh[i] = flat_map_qp_to_qlevel(adjusted_qp, i);

        if (hpos + 1 >= FLATNESS_SLICE_WIDTH)
            return 0;

        somewhat_flat = 1;
        very_flat = 1;
        for (cpnt = 0; cpnt < 4; ++cpnt) begin
            if (cpnt < FLATNESS_NUM_COMPONENTS) begin
                vf_thresh = FLATNESS_DET_THRESH;
                max_value = -1;
                min_value = 99999;
                for (i = 0; i < 4; ++i) begin
                    sample = int'(flat_orig[cpnt][distance + i]);
                    if (max_value < sample) max_value = sample;
                    if (min_value > sample) min_value = sample;
                end
                if (max_value - min_value >
                    (vf_thresh > flat_quant_divisor(thresh[cpnt]) ?
                     vf_thresh : flat_quant_divisor(thresh[cpnt])))
                    somewhat_flat = 0;
                if (max_value - min_value > vf_thresh)
                    very_flat = 0;
            end
        end
        if (very_flat != 0) return 2;
        if (somewhat_flat != 0) return 1;

        if (hpos + 2 >= FLATNESS_SLICE_WIDTH)
            return 0;

        somewhat_flat = 1;
        very_flat = 1;
        for (cpnt = 0; cpnt < 4; ++cpnt) begin
            if (cpnt < FLATNESS_NUM_COMPONENTS) begin
                vf_thresh = FLATNESS_DET_THRESH;
                max_value = -1;
                min_value = 99999;
                for (i = 1; i < 7; ++i) begin
                    sample = int'(flat_orig[cpnt][distance + i]);
                    if (max_value < sample) max_value = sample;
                    if (min_value > sample) min_value = sample;
                end
                if (max_value - min_value >
                    (vf_thresh > flat_quant_divisor(thresh[cpnt]) ?
                     vf_thresh : flat_quant_divisor(thresh[cpnt])))
                    somewhat_flat = 0;
                if (max_value - min_value > vf_thresh)
                    very_flat = 0;
            end
        end
        if (very_flat != 0) return 2;
        if (somewhat_flat != 0) return 1;
        return 0;
    end
endfunction

// Next-state temporaries implement the blocking assignments in
// subc_flat_adjust followed by subc_flat_latch_syntax.
int signed flat_n_first_flat, flat_n_prev_first_flat;
int signed flat_n_flatness_type, flat_n_prev_flatness_type;
int signed flat_n_orig_is_flat, flat_n_prev_is_flat;
int signed flat_n_st_qp, flat_n_prev_qp;
int signed flat_phase, flat_info_sent, flat_detection_done;
int signed flat_detected_type, flat_detect_index;
logic [31:0] flat_result_value0, flat_result_value1, flat_result_value2;

always_comb begin
    flat_n_first_flat = flat_first_flat;
    flat_n_prev_first_flat = flat_prev_first_flat;
    flat_n_flatness_type = flat_flatness_type;
    flat_n_prev_flatness_type = flat_prev_flatness_type;
    flat_n_orig_is_flat = flat_orig_is_flat;
    flat_n_prev_is_flat = flat_prev_is_flat;
    flat_n_st_qp = $signed(flat_request.arg2);
    flat_n_prev_qp = flat_previous_qp;
    flat_phase = {16'b0, flat_request.group_id} % 32'd4;
    flat_info_sent = ($signed(flat_request.arg1) >= FLATNESS_MIN_QP &&
                      $signed(flat_request.arg1) <= FLATNESS_MAX_QP) ? 1 : 0;
    flat_detection_done = 0;
    flat_detected_type = 0;
    flat_detect_index = 0;

    if (flat_info_sent != 0 && flat_phase == FLAT_GROUPS_PER_SUPERGROUP - 1) begin
        flat_n_prev_is_flat = flat_n_first_flat >= 0 ? 1 : 0;
        flat_n_prev_first_flat = -1;
        for (flat_detect_index = 0;
             flat_detect_index < FLAT_GROUPS_PER_SUPERGROUP;
             ++flat_detect_index) begin
            if (flat_detection_done == 0) begin
                flat_detected_type = flat_check_orig(
                    $signed(flat_request.arg1),
                    (flat_detect_index + 1) * 3);
                if (flat_n_prev_is_flat == 0 && flat_detected_type != 0) begin
                    flat_n_prev_first_flat = flat_detect_index;
                    flat_n_prev_flatness_type = flat_detected_type - 1;
                    flat_detection_done = 1;
                end else begin
                    flat_n_prev_is_flat = flat_detected_type;
                end
            end
        end
    end else if (flat_info_sent == 0 &&
                 flat_phase == FLAT_GROUPS_PER_SUPERGROUP - 1) begin
        flat_n_prev_first_flat = -1;
    end else if (flat_phase == 0) begin
        flat_n_first_flat = flat_n_prev_first_flat;
        flat_n_flatness_type = flat_n_prev_flatness_type;
    end

    flat_n_orig_is_flat = 0;
    if (flat_n_first_flat >= 0 && flat_phase == flat_n_first_flat)
        flat_n_orig_is_flat = 1;

    if (FLATNESS_DSC_VERSION_MINOR == 1) begin
        if (flat_n_orig_is_flat != 0 &&
            $signed(flat_request.arg1) < FLATNESS_RC_LAST_RANGE_MAX_QP) begin
            if (flat_n_flatness_type == 0 ||
                $signed(flat_request.arg1) < FLATNESS_SOMEWHAT_FLAT_QP_THRESH)
                flat_n_st_qp = flat_n_st_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA > 0 ?
                               flat_n_st_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA : 0;
            else
                flat_n_st_qp = FLATNESS_VERY_FLAT_QP;
        end
    end else begin
        if ($signed(flat_request.arg0) >= FLATNESS_SLICE_WIDTH - 1) begin
            flat_n_orig_is_flat = 1;
            flat_n_flatness_type = 1;
        end
        if (flat_n_orig_is_flat != 0 &&
            $signed(flat_request.arg1) < FLATNESS_RC_LAST_RANGE_MAX_QP) begin
            if (flat_n_flatness_type == 0 ||
                $signed(flat_request.arg1) < FLATNESS_SOMEWHAT_FLAT_QP_THRESH) begin
                flat_n_st_qp = flat_n_st_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA > 0 ?
                               flat_n_st_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA : 0;
                flat_n_prev_qp = flat_n_prev_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA > 0 ?
                                 flat_n_prev_qp - FLATNESS_SOMEWHAT_FLAT_QP_DELTA : 0;
            end else begin
                flat_n_st_qp = FLATNESS_VERY_FLAT_QP;
                flat_n_prev_qp = FLATNESS_VERY_FLAT_QP;
            end
        end
    end

    // VLCUnit fpos side effect, deliberately after FlatnessAdjustment.
    if (flat_phase == 0 && flat_n_first_flat >= 0 &&
        $signed(flat_request.arg1) < FLATNESS_SOMEWHAT_FLAT_QP_THRESH)
        flat_n_flatness_type = 0;

    flat_result_value0 = ((flat_n_prev_qp & 32'hff) << 8) |
                         (flat_n_st_qp & 32'hff);
    flat_result_value1 = ((flat_n_prev_flatness_type & 32'hff) << 8) |
                         (flat_n_prev_first_flat + 1);
    flat_result_value2 = flat_check_orig($signed(flat_request.arg1), 0);
end

always_comb begin
    qp.rdy = 1'b1; // Chronon FlatnessUnit drains and discards every broadcast.
    cmd.rdy = !flat_active && !flat_response_pending;
    resp.vld = flat_response_pending || (cmd.vld && cmd.rdy && cmd.data.opcode == 8'd1);
    flat_init_response = '0;
    flat_init_response.slice_id = cmd.data.slice_id;
    flat_init_response.group_id = cmd.data.group_id;
    flat_init_response.opcode = cmd.data.opcode;
    resp.data = flat_response_pending ? flat_response : flat_init_response;
`ifdef DSCE_FLAT_BURST
    // Ordered requests and replies have separate cursors. A blocked
    // request stays on the same address until the frontend accepts it.
    orig_resp.rdy = flat_active && flat_slot < int'(flat_sent);
    orig_req.vld = flat_active && int'(flat_sent) < flat_limit &&
                   flat_base + int'(flat_sent) < DERIVED_LINE_READ_SAMPLES;
`else
    orig_resp.rdy = flat_active && flat_awaiting;
    orig_req.vld = flat_active && !flat_awaiting &&
                   flat_read_index < DERIVED_LINE_READ_SAMPLES && flat_slot < flat_limit;
`endif
    orig_req.data = '0;
    orig_req.data.slice_id = flat_request.slice_id;
    orig_req.data.component = flat_cpnt[7:0];
`ifdef DSCE_FLAT_BURST
    orig_req.data.address = 16'(flat_base + int'(flat_sent));
`else
    orig_req.data.address = flat_read_index[15:0];
`endif
    orig_req.data.tag = 0;
end

`ifdef DSCE_FLAT_BURST
always_ff @(posedge clk)
    if (!rst_n || (cmd.vld && cmd.rdy)) flat_sent <= 0;
    else if (orig_req.vld && orig_req.rdy) flat_sent <= flat_sent + 1'b1;
`endif
always_ff @(posedge clk) begin
    if (!rst_n) begin
        flat_request <= '0;
        flat_response <= '0;
        flat_first_flat <= -1;
        flat_prev_first_flat <= -1;
        flat_flatness_type <= 0;
        flat_prev_flatness_type <= 0;
        flat_orig_is_flat <= 0;
        flat_prev_is_flat <= 0;
        flat_cpnt <= 0;
        flat_read_index <= 0;
        flat_previous_qp <= 0;
        flat_active <= 0;
        flat_awaiting <= 0;
        flat_response_pending <= 0;
    end else begin
        if (flat_response_pending && resp.rdy)
            flat_response_pending <= 0;

        if (cmd.vld && cmd.rdy) begin
            if (cmd.data.opcode == 2) begin
                flat_request <= cmd.data;
                flat_previous_qp <= $signed(cmd.data.arg3);
                flat_cpnt <= 0;
                flat_read_index <= $signed(cmd.data.arg0) + FLAT_PADDING_LEFT;
                flat_awaiting <= 0;
                flat_active <= 1;
            end else begin
                flat_response <= '0;
                flat_response.slice_id <= cmd.data.slice_id;
                flat_response.group_id <= cmd.data.group_id;
                flat_response.opcode <= cmd.data.opcode;
                flat_response.status <= cmd.data.opcode == 1 ? 0 : 2;
                flat_response_pending <= !resp.rdy;
                if (cmd.data.opcode == 1) begin
                    flat_first_flat <= -1;
                    flat_prev_first_flat <= -1;
                    flat_flatness_type <= 0;
                    flat_prev_flatness_type <= 0;
                    flat_orig_is_flat <= 0;
                    flat_prev_is_flat <= 0;
                    flat_cpnt <= 0;
                    flat_read_index <= 0;
                    flat_previous_qp <= 0;
                    flat_active <= 0;
                    flat_awaiting <= 0;
                end
            end
        end else if (flat_active) begin
`ifdef DSCE_FLAT_BURST
            if (flat_read_index < DERIVED_LINE_READ_SAMPLES && flat_slot < flat_limit) begin
                if (orig_resp.vld && orig_resp.rdy) flat_read_index <= flat_read_index + 1;
`else
            if (flat_awaiting) begin
                if (orig_resp.vld) begin
                    flat_read_index <= flat_read_index + 1;
                    flat_awaiting <= 0;
                end
            end else if (flat_read_index < DERIVED_LINE_READ_SAMPLES && flat_slot < flat_limit) begin
                if (orig_req.rdy)
                    flat_awaiting <= 1;
`endif
            end else if (flat_cpnt + 1 < FLAT_PASSES) begin
                flat_cpnt <= flat_cpnt + 1;
                flat_read_index <= flat_base;
            end else begin
                flat_first_flat <= flat_n_first_flat;
                flat_prev_first_flat <= flat_n_prev_first_flat;
                flat_flatness_type <= flat_n_flatness_type;
                flat_prev_flatness_type <= flat_n_prev_flatness_type;
                flat_orig_is_flat <= flat_n_orig_is_flat;
                flat_prev_is_flat <= flat_n_prev_is_flat;
                flat_response <= '0;
                flat_response.slice_id <= flat_request.slice_id;
                flat_response.group_id <= flat_request.group_id;
                flat_response.opcode <= flat_request.opcode;
                flat_response.status <= 0;
                flat_response.value0 <= flat_result_value0;
                flat_response.value1 <= flat_result_value1;
                flat_response.value2 <= flat_result_value2;
                flat_active <= 0;
                flat_response_pending <= 1;
            end
        end
    end
end
