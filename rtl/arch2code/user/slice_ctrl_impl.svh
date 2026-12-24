// Statement-level direct RTL port of subc/slice_ctrl.c and the Chronon
// SliceCtrlUnit tick shell.  Configuration is elaboration-time and comes from
// the current G3 case export; no run-time files, DPI, allocation, or SystemC.
import dsce_case_config_pkg::*;

localparam int SC_MAX_CHUNKS = 4096;
localparam int SC_INIT = 0, SC_FETCH_LINE = 1, SC_GROUP_UPDATE = 2, SC_PQR = 3,
               SC_ICH_SAMPLE = 4, SC_ICH_PIXELS = 5, SC_ICH_A = 6,
               SC_ICH_B = 7, SC_ICH_C = 8, SC_ENT_ICH = 9, SC_FLAT = 10,
               SC_RC_APPLY_FLAT = 11, SC_RC_VIEW = 12, SC_RC_FORCE = 13,
               SC_MODE_RC = 14, SC_MODE_FLAT = 15, SC_MODE_VPOS = 16,
               SC_MODE_PREDICTED = 17, SC_MODE_DECIDE = 18, SC_MUX_BEGIN = 19,
               SC_ENTROPY_FLAT = 20, SC_ENTROPY_CODE = 21, SC_MUX_END = 22,
               SC_ENTROPY_DETAIL = 23, SC_MODE_COMMIT = 24, SC_RC_SET_ENT = 25,
               SC_RC_CREDIT = 26, SC_RC_UPDATE = 27, SC_RC_EVENT = 28,
               SC_RC_PAD_EVENT = 29, SC_LINE_OUTPUT = 30, SC_LINE_ADVANCE = 31,
               SC_BP_LINE = 32, SC_NEXT_LINE = 33, SC_MUX_DRAIN = 34,
               SC_RC_PAD = 35, SC_SET_CHUNKS = 36, SC_MUX_EMIT = 37,
               SC_SLICE_FINALIZE = 38, SC_NEXT_SLICE = 39, SC_DONE = 40;
localparam int SC_TARGET_PF = 0, SC_TARGET_LS = 1, SC_TARGET_BP = 2,
               SC_TARGET_FLAT = 3, SC_TARGET_ICH = 4, SC_TARGET_MODE = 5,
               SC_TARGET_RC = 6, SC_TARGET_MUX = 7, SC_TARGET_OUTPUT = 8,
               SC_TARGET_ENT0 = 9;

// Keep the C state's signed/unsigned widths explicit.  In particular,
// post_mux_bits is int64_t in sub-C while responses carry signed int32_t words.
int signed stage, stage_after, target;
int signed init_index, hpos, vpos, unit, sample_index, sample_count, group_count;
int signed qp, previous_qp, new_quant, group_bits;
logic [31:0] packed_rc, packed_predicted, entropy_midpoint;
logic [31:0] rc_units [0:3];
logic [31:0] predicted_units [0:3];
logic [31:0] midpoint_mask;
int signed ich_selected, first_flat, force_mpp;
int signed buffer_fullness, num_bits_chunk, pixel_count;
logic [31:0] flat_prev;
int signed flat_prev_qp, very_flat, entropy_index;
longint signed post_mux_bits;
int signed error;
logic done, waiting, command_pending;
// Each core advances by two, including the final step to count or count+1.
localparam int SC_SLICE_BITS = $clog2(SLICE_GRID_SLICE_COUNT + 2);
logic [SC_SLICE_BITS-1:0] slice_index;
wire [31:0] slice = 32'(slice_index);
int signed xstart, ystart;
int signed chunk_sizes [0:SC_MAX_CHUNKS-1];
int signed chunk_count;
// CBR emits exactly one chunk per slice row. Include the final increment.
localparam int SC_CHUNK_BITS = DSC_VBR_ENABLE != 0 ? 32 : $clog2(MODEL_SLICE_HEIGHT+1);
logic [SC_CHUNK_BITS-1:0] chunk_index;
// Signed 32-bit prefix of accepted VBR events, excluding the derived final chunk.
int signed chunk_sum;
int signed last_hit, last_lookup, last_pixels [0:3];
`ifdef DSCE_GROUP_ICH
// Three {within_qerr, index} tuples travel with the group's entropy setup.
logic [2:0][5:0] group_ich;
`endif
`ifdef DSCE_OVERLAP_PQR
// The PQR cursor is independent of the ICH lookup cursor. All other
// PQR payload fields stay stable through flatness response capture.
logic pqr_active;
int signed pqr_sample;
`else
wire signed [31:0] pqr_sample = sample_index;
`endif
module_command_st pending_command;
`ifdef DSCE_ICH_QUEUE
// One update followed by the real samples only. The lookup engine and both
// FIFOs preserve order. The group context stays frozen until all replies join.
logic ich_issue;
logic [1:0] ich_cursor;
typedef enum logic [2:0] {IQ_IDLE, IQ_UPDATE, IQ_LOOKUP, IQ_SEND, IQ_ACK} ich_phase_t;
ich_phase_t ich_phase;
logic [1:0] ich_slot;
`endif
`ifdef DSCE_COMMIT_QUEUE
// The first commit command starts writeback and returns busy. The second
// cannot pass MC_IDLE until the commit token has transferred.
logic write_first, write_busy;
`endif
`ifdef DSCE_RC_QUEUE
logic rc_issue;
logic [1:0] rc_cursor;
`endif
`ifdef DSCE_GROUP_FRONT
// One group in flight. The response FIFO retains the early result until
// SC_FLAT. Coordinates and quantizers are invariant up to that join.
logic flat_issue;
`endif
`ifdef DSCE_GROUP_WRITE
logic write_issue;
`endif
`ifdef DSCE_GROUP_SSP
// Broadcast setup/code, but keep per-lane ready and ordered retirement.
logic [2:0] ssp_issue;
`ifdef DSCE_STREAM_SETUP
// Entropy setup only needs the previous flatness result and this group's
// confirmed ICH tuples. Mux-open is independent of the mode decision.
logic [3:0] setup_send, setup_wait;
module_command_st setup_cmd;
function automatic logic setup_bad(input module_response_st reply, input logic [7:0] op);
    return reply.slice_id != slice[15:0] || reply.group_id != group_count[15:0] ||
           reply.opcode != op || reply.status != 0;
endfunction
`endif
// Every successful lane reply overwrites its slot before detail retirement.
int signed ssp_bits [0:2];
if (MODEL_NUM_SSPS != 3) begin : invalid_ssp_group
    $error("Grouped SSP issue requires three substreams");
end
`endif

// The controller status is a frozen external output (delay=1, queue_depth=2);
// it is projected through dsce_frame and must obey valid/ready backpressure.
status_st slice_status_payload;
logic slice_status_valid;
logic selected_command_ready, selected_response_valid;
module_response_st selected_response;
logic command_fire, response_fire, pqr_fire, status_fire;

function automatic int signed map_qp_to_qlevel(
    input int signed qp_value,
    input int signed cpnt
);
    int signed qlevel;
    begin
        if ((cpnt % 3) == 0) begin
            qlevel = MODEL_QUANT_LUMA[qp_value];
        end else if ((DSC_NATIVE_420 != 0) && (cpnt == 1)) begin
            qlevel = MODEL_QUANT_LUMA[qp_value];
        end else begin
            qlevel = MODEL_QUANT_CHROMA[qp_value];
            if ((DSC_VERSION_MINOR == 2) &&
                (MODEL_CPNT_DEPTH[0] == MODEL_CPNT_DEPTH[cpnt])) begin
                qlevel = (qlevel - 1 > 0) ? qlevel - 1 : 0;
            end
        end
        return qlevel;
    end
endfunction

// All thirteen command and response ports are explicitly selected by target.
always_comb begin
    task_port.rdy = 1'b1; // Chronon drains task before examining done.

    cmd_pixel_frontend.vld = 1'b0;
    cmd_line_store.vld = 1'b0;
    cmd_block_prediction.vld = 1'b0;
    cmd_flatness.vld = 1'b0;
    cmd_ich.vld = 1'b0;
    cmd_mode_commit.vld = 1'b0;
    cmd_rate_control.vld = 1'b0;
    cmd_substream_mux.vld = 1'b0;
    cmd_slice_output.vld = 1'b0;
    cmd_entropy0.vld = 1'b0;
    cmd_entropy1.vld = 1'b0;
    cmd_entropy2.vld = 1'b0;
    cmd_entropy3.vld = 1'b0;
    cmd_pixel_frontend.data = pending_command;
    cmd_line_store.data = pending_command;
    cmd_block_prediction.data = pending_command;
    cmd_flatness.data = pending_command;
    cmd_ich.data = pending_command;
    cmd_mode_commit.data = pending_command;
    cmd_rate_control.data = pending_command;
    cmd_substream_mux.data = pending_command;
    cmd_slice_output.data = pending_command;
    cmd_entropy0.data = pending_command;
    cmd_entropy1.data = pending_command;
    cmd_entropy2.data = pending_command;
    cmd_entropy3.data = pending_command;

    resp_pixel_frontend.rdy = 1'b0;
    resp_line_store.rdy = 1'b0;
    resp_block_prediction.rdy = 1'b0;
    resp_flatness.rdy = 1'b0;
    resp_ich.rdy = 1'b0;
    resp_mode_commit.rdy = 1'b0;
    resp_rate_control.rdy = 1'b0;
    resp_substream_mux.rdy = 1'b0;
    resp_slice_output.rdy = 1'b0;
    resp_entropy0.rdy = 1'b0;
    resp_entropy1.rdy = 1'b0;
    resp_entropy2.rdy = 1'b0;
    resp_entropy3.rdy = 1'b0;

    selected_command_ready = 1'b0;
    selected_response_valid = 1'b0;
    selected_response = '0;
    case (target)
      SC_TARGET_PF: begin
        cmd_pixel_frontend.vld = command_pending && !done;
        selected_command_ready = cmd_pixel_frontend.rdy;
        resp_pixel_frontend.rdy = waiting && !done;
        selected_response_valid = resp_pixel_frontend.vld;
        selected_response = resp_pixel_frontend.data;
      end
      SC_TARGET_LS: begin
        cmd_line_store.vld = command_pending && !done;
        selected_command_ready = cmd_line_store.rdy;
        resp_line_store.rdy = waiting && !done;
        selected_response_valid = resp_line_store.vld;
        selected_response = resp_line_store.data;
      end
      SC_TARGET_BP: begin
        cmd_block_prediction.vld = command_pending && !done;
        selected_command_ready = cmd_block_prediction.rdy;
        resp_block_prediction.rdy = waiting && !done;
        selected_response_valid = resp_block_prediction.vld;
        selected_response = resp_block_prediction.data;
      end
      SC_TARGET_FLAT: begin
        cmd_flatness.vld = command_pending && !done;
        selected_command_ready = cmd_flatness.rdy;
        resp_flatness.rdy = waiting && !done;
        selected_response_valid = resp_flatness.vld;
        selected_response = resp_flatness.data;
      end
      SC_TARGET_ICH: begin
        cmd_ich.vld = command_pending && !done;
        selected_command_ready = cmd_ich.rdy;
        resp_ich.rdy = waiting && !done;
        selected_response_valid = resp_ich.vld;
        selected_response = resp_ich.data;
      end
      SC_TARGET_MODE: begin
        cmd_mode_commit.vld = command_pending && !done;
        selected_command_ready = cmd_mode_commit.rdy;
        resp_mode_commit.rdy = waiting && !done;
        selected_response_valid = resp_mode_commit.vld;
        selected_response = resp_mode_commit.data;
      end
      SC_TARGET_RC: begin
        cmd_rate_control.vld = command_pending && !done;
        selected_command_ready = cmd_rate_control.rdy;
        resp_rate_control.rdy = waiting && !done;
        selected_response_valid = resp_rate_control.vld;
        selected_response = resp_rate_control.data;
      end
      SC_TARGET_MUX: begin
        cmd_substream_mux.vld = command_pending && !done;
        selected_command_ready = cmd_substream_mux.rdy;
        resp_substream_mux.rdy = waiting && !done;
        selected_response_valid = resp_substream_mux.vld;
        selected_response = resp_substream_mux.data;
      end
      SC_TARGET_OUTPUT: begin
        cmd_slice_output.vld = command_pending && !done;
        selected_command_ready = cmd_slice_output.rdy;
        resp_slice_output.rdy = waiting && !done;
        selected_response_valid = resp_slice_output.vld;
        selected_response = resp_slice_output.data;
      end
      SC_TARGET_ENT0: begin
        cmd_entropy0.vld = command_pending && !done;
        selected_command_ready = cmd_entropy0.rdy;
        resp_entropy0.rdy = waiting && !done;
        selected_response_valid = resp_entropy0.vld;
        selected_response = resp_entropy0.data;
      end
      SC_TARGET_ENT0 + 1: begin
        cmd_entropy1.vld = command_pending && !done;
        selected_command_ready = cmd_entropy1.rdy;
        resp_entropy1.rdy = waiting && !done;
        selected_response_valid = resp_entropy1.vld;
        selected_response = resp_entropy1.data;
      end
      SC_TARGET_ENT0 + 2: begin
        cmd_entropy2.vld = command_pending && !done;
        selected_command_ready = cmd_entropy2.rdy;
        resp_entropy2.rdy = waiting && !done;
        selected_response_valid = resp_entropy2.vld;
        selected_response = resp_entropy2.data;
      end
      SC_TARGET_ENT0 + 3: begin
        cmd_entropy3.vld = command_pending && !done;
        selected_command_ready = cmd_entropy3.rdy;
        resp_entropy3.rdy = waiting && !done;
        selected_response_valid = resp_entropy3.vld;
        selected_response = resp_entropy3.data;
      end
      default: begin
        selected_command_ready = 1'b0;
        selected_response_valid = 1'b0;
        selected_response = '0;
      end
    endcase

`ifdef DSCE_ICH_QUEUE
    // The main sequencer owns neither port between group launch and
    // SC_MODE_RC. Keep one registered payload until mode accepts it.
    if (ich_phase != IQ_IDLE) begin
        resp_ich.rdy = !done && (ich_phase == IQ_UPDATE || ich_phase == IQ_LOOKUP);
        resp_mode_commit.rdy = !done && ich_phase == IQ_ACK;
        cmd_mode_commit.vld = !done && ich_phase == IQ_SEND;
        cmd_mode_commit.data = '0;
        cmd_mode_commit.data.slice_id = slice[15:0];
        cmd_mode_commit.data.group_id = group_count[15:0];
        cmd_mode_commit.data.opcode = 6;
        cmd_mode_commit.data.arg0 = 32'(ich_slot);
        cmd_mode_commit.data.arg1 = last_hit;
        cmd_mode_commit.data.arg2 = last_lookup;
        cmd_mode_commit.data.arg3 = last_pixels[0];
    end
    if (ich_issue) begin
        cmd_ich.vld = !done;
        cmd_ich.data = '0;
        cmd_ich.data.slice_id = slice[15:0];
        cmd_ich.data.group_id = group_count[15:0];
        if (ich_cursor == 0) begin
            cmd_ich.data.opcode = 2;
            cmd_ich.data.arg0 = hpos;
            cmd_ich.data.arg1 = vpos;
            cmd_ich.data.arg2 = (hpos > 0) ? hpos - 1 : 0;
            cmd_ich.data.arg3 = ich_selected;
        end else begin
            cmd_ich.data.opcode = 3;
            cmd_ich.data.arg0 = hpos + int'(ich_cursor) - 1;
            cmd_ich.data.arg1 = vpos;
            cmd_ich.data.arg2 = qp;
            cmd_ich.data.arg3 = int'(ich_cursor) - 1;
        end
    end
`endif
`ifdef DSCE_RC_QUEUE
    // No result of an earlier command is an argument of a later command.
    // The RC unit itself still applies each state update in FIFO order.
    if (rc_issue) begin
        cmd_rate_control.vld = !done;
        cmd_rate_control.data = '0;
        cmd_rate_control.data.slice_id = slice[15:0];
        cmd_rate_control.data.group_id = group_count[15:0];
        case (rc_cursor)
          0: begin
              cmd_rate_control.data.opcode = 5;
              cmd_rate_control.data.arg0 = packed_rc;
              cmd_rate_control.data.arg1 = packed_predicted;
              cmd_rate_control.data.arg2 = midpoint_mask;
              cmd_rate_control.data.arg3 = (ich_selected & 1) | ((first_flat + 1) << 1);
          end
          1: begin
              cmd_rate_control.data.opcode = 2;
              cmd_rate_control.data.arg0 = group_bits;
          end
          2: begin
              cmd_rate_control.data.opcode = 3;
              cmd_rate_control.data.arg0 = vpos;
              cmd_rate_control.data.arg1 = sample_count;
          end
          3: cmd_rate_control.data.opcode = 4;
        endcase
    end
`endif
`ifdef DSCE_GROUP_FRONT
    if (flat_issue) begin
        cmd_flatness.vld = !done;
        cmd_flatness.data = '0;
        cmd_flatness.data.slice_id = slice[15:0];
        cmd_flatness.data.group_id = group_count[15:0];
        cmd_flatness.data.opcode = 2;
        cmd_flatness.data.arg0 = hpos + sample_count - 1;
        cmd_flatness.data.arg1 = qp;
        cmd_flatness.data.arg2 = new_quant;
        cmd_flatness.data.arg3 = qp;
    end
`endif
`ifdef DSCE_GROUP_WRITE
    if (write_issue) begin
        cmd_mode_commit.vld = !done;
        cmd_mode_commit.data = '0;
        cmd_mode_commit.data.slice_id = slice[15:0];
        cmd_mode_commit.data.group_id = group_count[15:0];
        cmd_mode_commit.data.opcode = 3;
    end
`endif
`ifdef DSCE_GROUP_SSP
`ifdef DSCE_STREAM_SETUP
    setup_cmd = '0;
    setup_cmd.slice_id = slice[15:0];
    setup_cmd.group_id = group_count[15:0];
    setup_cmd.opcode = 7;
    setup_cmd.arg0 = 32'(flat_prev[7:0]);
    setup_cmd.arg1 = 32'(flat_prev[15:8]);
    setup_cmd.arg2 = 32'(group_ich);
    if (setup_send[0]) begin cmd_entropy0.vld = !done; cmd_entropy0.data = setup_cmd; end
    if (setup_send[1]) begin cmd_entropy1.vld = !done; cmd_entropy1.data = setup_cmd; end
    if (setup_send[2]) begin cmd_entropy2.vld = !done; cmd_entropy2.data = setup_cmd; end
    if (setup_send[3]) begin
        cmd_substream_mux.vld = !done;
        cmd_substream_mux.data = '0;
        cmd_substream_mux.data.slice_id = slice[15:0];
        cmd_substream_mux.data.group_id = group_count[15:0];
        cmd_substream_mux.data.opcode = 2;
    end
    if (setup_wait[0]) resp_entropy0.rdy = !done;
    if (setup_wait[1]) resp_entropy1.rdy = !done;
    if (setup_wait[2]) resp_entropy2.rdy = !done;
    if (setup_wait[3]) resp_substream_mux.rdy = !done;
`endif
    if (ssp_issue[0]) cmd_entropy0.vld = !done;
    if (ssp_issue[1]) cmd_entropy1.vld = !done;
    if (ssp_issue[2]) cmd_entropy2.vld = !done;
`endif

`ifdef DSCE_OVERLAP_PQR
    pqr_request.vld = !done && pqr_active;
`else
    pqr_request.vld = !done && !command_pending && !waiting &&
                      (stage == SC_PQR) && (unit >= 0) &&
                      (unit < MODEL_UNITS_PER_GROUP);
`endif
    pqr_request.data = '0;
    pqr_request.data.slice = slice[15:0];
    pqr_request.data.hpos = 16'(hpos + pqr_sample);
    pqr_request.data.vpos = 16'(vpos);
    pqr_request.data.sample = 8'(pqr_sample);
    pqr_request.data.unit = 8'(unit);
    pqr_request.data.qp = 8'(qp);
    if ((unit >= 0) && (unit < MODEL_UNITS_PER_GROUP)) begin
        pqr_request.data.qlevel = 8'(map_qp_to_qlevel(qp, MODEL_UNIT_CTYPE[unit]));
        pqr_request.data.component_depth = 8'(MODEL_CPNT_DEPTH[MODEL_UNIT_CTYPE[unit]]);
    end

    slice_status_valid = !done && !command_pending && !waiting &&
                         (stage == SC_NEXT_SLICE);
    slice_status_payload = '0;
    slice_status_payload.slice_id = slice[15:0];
    slice_status_payload.done = 8'd1;
    slice_status_payload.error = 8'(error);
    slice_status_payload.post_mux_bits = post_mux_bits[31:0];
    status.vld = slice_status_valid;
    status.data = slice_status_payload;
end

always_comb begin
    command_fire = command_pending && !done && selected_command_ready;
    response_fire = waiting && !done && selected_response_valid;
    pqr_fire = pqr_request.vld && pqr_request.rdy;
    // The slice advances only on a real status handshake; valid/payload stay
    // stable while the external channel or host deasserts ready.
    status_fire = slice_status_valid && status.rdy;
end

// subc_sc_reset_slice(), with the new slice supplied explicitly so that the
// nonblocking slice update and xstart/ystart calculation use the same value.
task automatic reset_slice(input logic [31:0] slice_for_position);
    int i;
    begin
        target <= SC_TARGET_PF;
        init_index <= 0;
        hpos <= 0;
        vpos <= 0;
        unit <= 0;
        sample_index <= 0;
        sample_count <= (3 < MODEL_INTERNAL_WIDTH) ? 3 : MODEL_INTERNAL_WIDTH;
        group_count <= 0;
        qp <= 0;
        previous_qp <= 0;
        new_quant <= 0;
        group_bits <= 0;
        packed_rc <= 0;
        packed_predicted <= 0;
        entropy_midpoint <= 0;
        for (i = 0; i < 4; ++i) begin
            rc_units[i] <= 0;
            predicted_units[i] <= 0;
        end
        midpoint_mask <= 0;
        ich_selected <= 0;
        first_flat <= -1;
        force_mpp <= 0;
        buffer_fullness <= 0;
        num_bits_chunk <= 0;
        pixel_count <= 0;
        flat_prev <= 0;
        flat_prev_qp <= 0;
        very_flat <= 0;
        entropy_index <= 0;
        post_mux_bits <= 0;
        error <= 0;
        chunk_count <= 0;
        chunk_sum <= 0;
        chunk_index <= 0;
`ifdef DSCE_ICH_QUEUE
        ich_issue <= 0;
        ich_cursor <= 0;
        ich_phase <= IQ_IDLE;
        ich_slot <= 0;
`endif
`ifdef DSCE_COMMIT_QUEUE
        write_first <= 0;
        write_busy <= 0;
`endif
`ifdef DSCE_RC_QUEUE
        rc_issue <= 0;
        rc_cursor <= 0;
`endif
`ifdef DSCE_GROUP_FRONT
        flat_issue <= 0;
`endif
`ifdef DSCE_GROUP_WRITE
        write_issue <= 0;
`endif
`ifdef DSCE_GROUP_SSP
        ssp_issue <= 0;
`ifdef DSCE_STREAM_SETUP
        setup_wait <= 0;
        setup_send <= 0;
`endif
`endif
        last_hit <= 0;
        last_lookup <= 0;
        for (i = 0; i < 4; ++i) last_pixels[i] <= 0;
`ifdef DSCE_GROUP_ICH
        group_ich <= '0;
`endif
`ifdef DSCE_OVERLAP_PQR
        pqr_active <= 0;
        pqr_sample <= 0;
`endif
        done <= 1'b0;
        waiting <= 1'b0;
        command_pending <= 1'b0;
        xstart <= (slice_for_position % SLICE_GRID_SLICES_PER_LINE) * MODEL_SLICE_WIDTH;
        ystart <= (slice_for_position / SLICE_GRID_SLICES_PER_LINE) * MODEL_SLICE_HEIGHT;
    end
endtask

// subc_sc_step()'s issue(): construct and retain exactly one pending command.
task automatic issue_command(
    input int signed command_target,
    input int signed opcode,
    input int signed next_stage,
    input logic [31:0] arg0,
    input logic [31:0] arg1,
    input logic [31:0] arg2,
    input logic [31:0] arg3
);
    begin
        target <= command_target;
        pending_command.slice_id <= slice[15:0];
        pending_command.group_id <= 16'(group_count);
        pending_command.opcode <= 8'(opcode);
        pending_command.arg0 <= arg0;
        pending_command.arg1 <= arg1;
        pending_command.arg2 <= arg2;
        pending_command.arg3 <= arg3;
        pending_command.last <= 8'd0;
        command_pending <= 1'b1;
        waiting <= 1'b0;
        stage_after <= next_stage;
    end
endtask

// Only the current slice's written prefix is emitted. Resetting the count
// invalidates all old entries, including on a mid-frame reset.
task automatic append_rc_chunk(input int signed value);
    begin
        if (DSC_VBR_ENABLE != 0) begin
            chunk_sizes[chunk_count] <= value;
            chunk_sum <= chunk_sum + value;
        end
        chunk_count <= chunk_count + 1;
    end
endtask

// prepare_chunks().  tail_valid accounts for an RC event accepted in the same
// tick, matching the C code's immediate chunk append before prepare_chunks().
task automatic prepare_chunks(
    input longint signed current_post_mux_bits,
    input int signed count_before_tail,
    input logic tail_valid,
    input int signed tail_value
);
    int signed accumulated;
    int signed effective_count;
    longint signed final_size;
    begin
        effective_count = count_before_tail + (tail_valid ? 1 : 0);
        if (tail_valid) append_rc_chunk(tail_value);
        if (DSC_VBR_ENABLE != 0) begin
            // Nonblocking writes commit after this tick. Include the tail once.
            accumulated = chunk_sum + (tail_valid ? tail_value : 0);
            if (effective_count >= SC_MAX_CHUNKS) return;
            final_size = current_post_mux_bits / 64'd8 - 64'(accumulated);
            chunk_sizes[effective_count] <= int'((final_size > 0) ? final_size : 0);
            chunk_count <= effective_count + 1;
        end else begin
            if (MODEL_SLICE_HEIGHT > SC_MAX_CHUNKS) return;
            chunk_count <= MODEL_SLICE_HEIGHT;
        end
        // reset_slice already cleared the cursor. Only SC_SET_CHUNKS advances it.
    end
endtask

// subc_sc_status_sent().  Advance only after the external status handshake.
task automatic status_sent;
    begin
        slice_index <= SC_SLICE_BITS'(slice + 2);
        if (slice + 2 >= SLICE_GRID_SLICE_COUNT) begin
            stage <= SC_DONE;
        end else begin
            reset_slice(slice + 2);
            stage <= SC_INIT;
        end
    end
endtask

// subc_sc_step().  A command created here is sent on a later tick, just as in
// SliceCtrlUnit::tick(); NEXT_LINE and NEXT_SLICE are the non-command stages.
task automatic step_once;
    begin
        case (stage)
          SC_INIT: begin
            if (slice >= SLICE_GRID_SLICE_COUNT) begin
                stage <= SC_DONE;
                done <= 1'b1;
            end else begin
                issue_command(init_index, 1, SC_INIT, xstart, ystart, 0, 0);
                init_index <= init_index + 1;
                if (init_index + 1 == 13) stage_after <= SC_FETCH_LINE;
                stage <= SC_INIT;
            end
          end
          SC_FETCH_LINE:
            issue_command(SC_TARGET_PF, 2, SC_GROUP_UPDATE, vpos, xstart, ystart, 0);
          SC_GROUP_UPDATE: begin
`ifdef DSCE_GROUP_FRONT
            flat_issue <= 1;
`endif
`ifdef DSCE_ICH_QUEUE
            // Flatness and RC setup are independent of the ICH results.
            ich_issue <= 1;
            ich_cursor <= 0;
            ich_phase <= IQ_UPDATE;
            ich_slot <= 0;
            stage <= SC_FLAT;
`else
`ifdef DSCE_OVERLAP_PQR
            issue_command(SC_TARGET_ICH, 2, SC_ICH_SAMPLE, hpos, vpos,
`else
            issue_command(SC_TARGET_ICH, 2, SC_PQR, hpos, vpos,
`endif
                          (hpos > 0) ? hpos - 1 : 0, ich_selected);
`endif
          end
          SC_ICH_SAMPLE:
            issue_command(SC_TARGET_ICH, 3, SC_ICH_PIXELS,
                          hpos + sample_index, vpos, qp, sample_index);
          SC_ICH_PIXELS:
            issue_command(SC_TARGET_ICH, 4, SC_ICH_A, 0, 0, 0, 0);
          SC_ICH_A:
`ifdef DSCE_GROUP_ICH
            issue_command(SC_TARGET_MODE, 6, SC_FLAT,
                          sample_index, last_hit, last_lookup, last_pixels[0]);
`else
            issue_command(SC_TARGET_MODE, 6, SC_ICH_B,
                          sample_index, last_hit, last_lookup, 0);
`endif
          SC_ICH_B:
            issue_command(SC_TARGET_MODE, 7, SC_ICH_C,
                          sample_index, last_pixels[0], last_pixels[1], 0);
          SC_ICH_C: begin
            issue_command(SC_TARGET_MODE, 8, SC_ENT_ICH,
                          sample_index, last_pixels[2], last_pixels[3], 0);
            entropy_index <= 0;
          end
          SC_ENT_ICH: begin
            issue_command(SC_TARGET_ENT0 + entropy_index, 6, SC_ENT_ICH,
                          sample_index, last_hit, last_lookup, 0);
            entropy_index <= entropy_index + 1;
            if (entropy_index + 1 == MODEL_NUM_SSPS) stage_after <= SC_FLAT;
          end
          SC_FLAT: begin
            issue_command(SC_TARGET_FLAT, 2, SC_RC_APPLY_FLAT,
                          hpos + sample_count - 1, qp, new_quant, qp);
`ifdef DSCE_GROUP_FRONT
            // Reuse the normal response checker, without sending twice.
            command_pending <= 0;
            waiting <= 1;
`endif
          end
          SC_RC_APPLY_FLAT:
            issue_command(SC_TARGET_RC, 10, SC_RC_VIEW, new_quant, flat_prev_qp, 0, 0);
          SC_RC_VIEW:
            issue_command(SC_TARGET_RC, 8, SC_RC_FORCE, 0, 0, 0, 0);
          SC_RC_FORCE:
            issue_command(SC_TARGET_RC, 9, SC_MODE_RC, 0, 0, 0, 0);
          SC_MODE_RC: begin
`ifdef DSCE_STREAM_SETUP
            setup_send <= '1;
`endif
            issue_command(SC_TARGET_MODE, 9, SC_MODE_FLAT,
                          buffer_fullness, num_bits_chunk, pixel_count, 0);
          end
          SC_MODE_FLAT:
`ifdef DSCE_MODE_PACK
            issue_command(SC_TARGET_MODE, 10, SC_MODE_DECIDE, very_flat, vpos, packed_predicted, 0);
`else
            issue_command(SC_TARGET_MODE, 10, SC_MODE_VPOS, very_flat, 0, 0, 0);
          SC_MODE_VPOS:
            issue_command(SC_TARGET_MODE, 11, SC_MODE_PREDICTED, vpos, 0, 0, 0);
          SC_MODE_PREDICTED:
            issue_command(SC_TARGET_MODE, 5, SC_MODE_DECIDE, packed_predicted, 0, 0, 0);
`endif
          SC_MODE_DECIDE:
            issue_command(SC_TARGET_MODE, 2, SC_MUX_BEGIN,
                          hpos + 2, qp, previous_qp, sample_count);
          SC_MUX_BEGIN: begin
`ifdef DSCE_GROUP_WRITE
            // All reconstruction choices are registered at decision.
            // Drain the first (busy) reply at the original commit barrier.
            write_issue <= 1;
`ifdef DSCE_COMMIT_QUEUE
            write_first <= 1;
            write_busy <= 1;
`endif
`endif
`ifdef DSCE_STREAM_SETUP
            stage <= SC_ENTROPY_CODE;
`else
            issue_command(SC_TARGET_MUX, 2, SC_ENTROPY_FLAT, 0, 0, 0, 0);
`endif
            entropy_index <= 0;
            group_bits <= 0;
            packed_rc <= 0;
            packed_predicted <= 0;
            entropy_midpoint <= 0;
            for (int i = 0; i < 4; ++i) begin
                rc_units[i] <= 0;
                predicted_units[i] <= 0;
            end
          end
          SC_ENTROPY_FLAT: begin
            issue_command(SC_TARGET_ENT0 + entropy_index, 7, SC_ENTROPY_FLAT,
`ifdef DSCE_GROUP_ICH
                          flat_prev & 32'hff, (flat_prev >> 8) & 32'hff, 32'(group_ich), 0);
`else
                          flat_prev & 32'hff, (flat_prev >> 8) & 32'hff, 0, 0);
`endif

`ifdef DSCE_GROUP_SSP
            ssp_issue <= 3'b111;
            command_pending <= 0;
            waiting <= 1;
            stage_after <= SC_ENTROPY_CODE;
`else
            entropy_index <= entropy_index + 1;
            if (entropy_index + 1 == MODEL_NUM_SSPS) begin
                stage_after <= SC_ENTROPY_CODE;
                entropy_index <= 0;
            end
`endif
          end
          SC_ENTROPY_CODE: begin
            issue_command(SC_TARGET_ENT0 + entropy_index, 2, SC_ENTROPY_CODE,
                          ((ich_selected << 1) | force_mpp), qp, 0, sample_count);

`ifdef DSCE_GROUP_SSP
            ssp_issue <= 3'b111;
            command_pending <= 0;
            waiting <= 1;
            stage_after <= SC_MUX_END;
`else
            entropy_index <= entropy_index + 1;
            if (entropy_index + 1 == MODEL_NUM_SSPS) stage_after <= SC_MUX_END;
`endif
          end
          SC_MUX_END:
            issue_command(SC_TARGET_MUX, 3, SC_ENTROPY_DETAIL, 0, 0, 0, 0);
          SC_ENTROPY_DETAIL:
            issue_command(SC_TARGET_ENT0, 3, SC_MODE_COMMIT, 0, 0, 0, 0);
          SC_MODE_COMMIT: begin
            issue_command(SC_TARGET_MODE, 3, SC_RC_SET_ENT, 0, 0, 0, 0);
`ifdef DSCE_GROUP_WRITE
            command_pending <= 0;
            waiting <= 1;
`endif
          end
          SC_RC_SET_ENT:
`ifdef DSCE_RC_QUEUE
            begin
                issue_command(SC_TARGET_RC, 5, SC_RC_CREDIT, 0, 0, 0, 0);
                command_pending <= 0;
                waiting <= 1;
            end
`else
            issue_command(SC_TARGET_RC, 5, SC_RC_CREDIT, packed_rc, packed_predicted,
                          midpoint_mask, (ich_selected & 1) | ((first_flat + 1) << 1));
          SC_RC_CREDIT:
            issue_command(SC_TARGET_RC, 2, SC_RC_UPDATE, group_bits, 0, 0, 0);
          SC_RC_UPDATE:
            issue_command(SC_TARGET_RC, 3, SC_RC_EVENT, vpos, sample_count, 0, 0);
`endif
          SC_RC_EVENT:
            issue_command(SC_TARGET_RC, 4, SC_RC_EVENT, 0, 0, 0, 0);
          SC_LINE_OUTPUT:
            issue_command(SC_TARGET_OUTPUT, 2, SC_LINE_ADVANCE, vpos, 0, 0, 0);
          SC_LINE_ADVANCE:
            issue_command(SC_TARGET_LS, 2, SC_BP_LINE, vpos, 0, 0, 0);
          SC_BP_LINE:
`ifdef DSCE_BP_PIPE
            // A prediction map is consumed only by the following line.
            if (vpos + 1 == MODEL_SLICE_HEIGHT) stage <= SC_NEXT_LINE;
            else issue_command(SC_TARGET_BP, 2, SC_NEXT_LINE, 0, 0, 0, 0);
`else
            issue_command(SC_TARGET_BP, 2, SC_NEXT_LINE, 0, 0, 0, 0);
`endif
          SC_NEXT_LINE: begin
            vpos <= vpos + 1;
            if (vpos + 1 < MODEL_SLICE_HEIGHT) begin
                hpos <= 0;
                sample_index <= 0;
                sample_count <= (3 < MODEL_INTERNAL_WIDTH) ? 3 : MODEL_INTERNAL_WIDTH;
                stage <= SC_FETCH_LINE;
            end else begin
                stage <= SC_MUX_DRAIN;
            end
          end
          SC_MUX_DRAIN:
            issue_command(SC_TARGET_MUX, 4, SC_MUX_DRAIN, 0, 0, 0, 0);
          SC_RC_PAD:
            issue_command(SC_TARGET_RC, 7, SC_RC_PAD_EVENT, 0, 0, 0, 0);
          SC_RC_PAD_EVENT:
            issue_command(SC_TARGET_RC, 4, SC_RC_PAD_EVENT, 0, 0, 0, 0);
          SC_SET_CHUNKS: begin
            issue_command(SC_TARGET_MUX, 5, SC_SET_CHUNKS, 32'(chunk_index),
                          (DSC_VBR_ENABLE != 0) ? chunk_sizes[32'(chunk_index)] : DSC_CHUNK_SIZE,
                          slice % SLICE_GRID_SLICES_PER_LINE,
                          slice / SLICE_GRID_SLICES_PER_LINE);
            chunk_index <= chunk_index + 1;
            if (32'(chunk_index) + 1 == (DSC_VBR_ENABLE != 0 ? chunk_count : MODEL_SLICE_HEIGHT)) stage_after <= SC_MUX_EMIT;
          end
          SC_MUX_EMIT:
            issue_command(SC_TARGET_MUX, 6, SC_SLICE_FINALIZE, 0, 0, 0, 0);
          SC_SLICE_FINALIZE:
            issue_command(SC_TARGET_OUTPUT, 3, SC_NEXT_SLICE, post_mux_bits[31:0], 0, 0, 0);
          SC_NEXT_SLICE: begin
            if (status_fire) status_sent();
          end
          SC_DONE: done <= 1'b1;
          default: begin end
        endcase
    end
endtask

// subc_sc_accept(), including retry, error, event and same-tick packing rules.
task automatic accept_response(
    input logic [7:0] response_status,
    input logic [31:0] value0,
    input logic [31:0] value1,
    input logic [31:0] value2
);
    int unsigned slot;
    logic [31:0] predicted;
    logic [31:0] rc_pack, predicted_pack;
    logic append_chunk;
    int signed effective_count;
    begin
`ifdef DSCE_COMMIT_QUEUE
        if (stage == SC_MODE_COMMIT && write_busy) begin
            // Consume exactly the launch acknowledgement. No third poll.
            if (response_status != 1) begin
                error <= 2;
                stage <= SC_DONE;
                done <= 1;
            end else begin
                write_busy <= 0;
                waiting <= 1;
            end
            return;
        end
`endif
        if ((response_status == 1) && (stage != SC_RC_EVENT) &&
            (stage != SC_RC_PAD_EVENT) && (stage != SC_MUX_DRAIN)) begin
            command_pending <= 1'b1;
            waiting <= 1'b0;
            return;
        end
        if (response_status > 1) begin
            error <= {24'd0, response_status};
            stage <= SC_DONE;
            done <= 1'b1;
            waiting <= 1'b0;
            command_pending <= 1'b0;
            return;
        end
        case (stage)
          SC_ICH_PIXELS: begin
            last_pixels[1] <= $signed(value0);
            last_pixels[2] <= $signed(value1);
            last_pixels[3] <= $signed(value2);
          end
          SC_FLAT: begin
            new_quant <= $signed(value0) & 32'hff;
            flat_prev_qp <= ($signed(value0) >>> 8) & 32'hff;
            flat_prev <= value1;
            very_flat <= $signed(value2);
            stage <= SC_RC_APPLY_FLAT;
            return;
          end
          SC_RC_VIEW: begin
            buffer_fullness <= $signed(value0);
            num_bits_chunk <= $signed(value1);
            pixel_count <= $signed(value2);
          end
          SC_RC_FORCE: force_mpp <= $signed(value0);
          SC_MODE_DECIDE: begin
            force_mpp <= $signed(value0);
            ich_selected <= $signed(value1);
          end
          SC_ENTROPY_CODE: begin
            slot = target - SC_TARGET_ENT0;
            if (slot > 3) slot = 3;
            predicted = (value2 >> (slot * 8)) & 32'hff;
`ifdef DSCE_GROUP_SSP
            // Do not cascade the full response mux through a 32-bit adder.
            case (target)
              SC_TARGET_ENT0:     ssp_bits[0] <= $signed(resp_entropy0.data.value0);
              SC_TARGET_ENT0 + 1: ssp_bits[1] <= $signed(resp_entropy1.data.value0);
              SC_TARGET_ENT0 + 2: ssp_bits[2] <= $signed(resp_entropy2.data.value0);
              default: error <= 2;
            endcase
`else
            group_bits <= group_bits + $signed(value0);
`endif
            rc_units[slot] <= (value1 >> (slot * 8)) & 32'hff;
            predicted_units[slot] <= predicted & 32'h7f;
            entropy_midpoint <= entropy_midpoint | (((predicted >> 7) & 1) << slot);
            rc_pack = {rc_units[3][7:0], rc_units[2][7:0],
                       rc_units[1][7:0], rc_units[0][7:0]};
            predicted_pack = {predicted_units[3][7:0], predicted_units[2][7:0],
                              predicted_units[1][7:0], predicted_units[0][7:0]};
            rc_pack[slot * 8 +: 8] = 8'((value1 >> (slot * 8)) & 32'hff);
            predicted_pack[slot * 8 +: 8] = 8'(predicted & 32'h7f);
            packed_rc <= rc_pack;
            packed_predicted <= predicted_pack;
          end
          SC_ENTROPY_DETAIL: begin
`ifdef DSCE_GROUP_SSP
            group_bits <= ssp_bits[0] + ssp_bits[1] + ssp_bits[2];
`endif
`ifdef DSCE_RC_QUEUE
            rc_cursor <= 0;
            rc_issue <= 1;
`endif
            midpoint_mask <= entropy_midpoint;
            first_flat <= $signed(value1);
            ich_selected <= $signed(value2);
          end
          SC_RC_UPDATE: begin
            new_quant <= $signed(value0);
            previous_qp <= qp;
            qp <= $signed(value1);
          end
          SC_RC_EVENT: begin
            if (response_status == 1) begin
                group_count <= group_count + 1;
                if (hpos + 3 < MODEL_INTERNAL_WIDTH) begin
                    hpos <= hpos + 3;
                    sample_index <= 0;
                    sample_count <= (3 < MODEL_INTERNAL_WIDTH - hpos - 3) ?
                                    3 : MODEL_INTERNAL_WIDTH - hpos - 3;
                    stage <= SC_GROUP_UPDATE;
                end else begin
                    stage <= SC_LINE_OUTPUT;
                end
                return;
            end
            if ((resp_rate_control.data.value0 == 1) && (chunk_count < SC_MAX_CHUNKS)) begin
                append_rc_chunk($signed(resp_rate_control.data.value1));
            end
            if ((resp_rate_control.data.value0 >= 3) && (resp_rate_control.data.value0 <= 5)) error <= $signed(resp_rate_control.data.value0);
            stage_after <= SC_RC_EVENT;
            stage <= SC_RC_EVENT;
            return;
          end
          SC_RC_PAD_EVENT: if (DSC_VBR_ENABLE != 0) begin
            append_chunk = (resp_rate_control.data.value0 == 1) && (chunk_count < SC_MAX_CHUNKS);
            effective_count = chunk_count + (append_chunk ? 1 : 0);
            if ((resp_rate_control.data.value0 >= 3) && (resp_rate_control.data.value0 <= 5)) error <= $signed(resp_rate_control.data.value0);
            if (response_status == 1) begin
                if (effective_count < MODEL_SLICE_HEIGHT - 1) begin
                    if (append_chunk) begin
                        append_rc_chunk($signed(resp_rate_control.data.value1));
                    end
                    stage_after <= SC_RC_PAD;
                    stage <= SC_RC_PAD;
                end else begin
                    prepare_chunks(post_mux_bits, chunk_count,
                                   append_chunk, $signed(resp_rate_control.data.value1));
                    stage_after <= SC_SET_CHUNKS;
                    stage <= SC_SET_CHUNKS;
                end
            end else begin
                if (append_chunk) begin
                    append_rc_chunk($signed(resp_rate_control.data.value1));
                end
                stage_after <= SC_RC_PAD_EVENT;
                stage <= SC_RC_PAD_EVENT;
            end
            return;
          end
          SC_MUX_DRAIN: begin
            post_mux_bits <= {{32{resp_substream_mux.data.value1[31]}}, resp_substream_mux.data.value1};
            if (resp_substream_mux.data.value0 != 0) begin
                stage_after <= SC_MUX_DRAIN;
                stage <= SC_MUX_DRAIN;
            end else if ((DSC_VBR_ENABLE != 0) &&
                         (chunk_count < MODEL_SLICE_HEIGHT - 1)) begin
                stage_after <= SC_RC_PAD;
                stage <= SC_RC_PAD;
            end else begin
                prepare_chunks({{32{resp_substream_mux.data.value1[31]}}, resp_substream_mux.data.value1}, chunk_count, 1'b0, 0);
                stage_after <= SC_SET_CHUNKS;
                stage <= SC_SET_CHUNKS;
            end
            return;
          end
          default: begin end
        endcase
`ifdef DSCE_GROUP_SSP
        // Responses remain in their separate FIFOs until selected. A busy
        // response returns above, so only that lane is retried.
        if ((stage == SC_ENTROPY_FLAT || stage == SC_ENTROPY_CODE) &&
            target < SC_TARGET_ENT0 + 2) begin
            target <= target + 1;
            waiting <= 1;
            return;
        end
`endif
`ifdef DSCE_RC_QUEUE
        // Validate every response against the expected tag and opcode.
        // Only the first event poll is speculative. Further events use
        // SC_RC_EVENT's ordinary one-at-a-time drain, including errors.
        if (stage == SC_RC_SET_ENT || stage == SC_RC_CREDIT || stage == SC_RC_UPDATE) begin
            waiting <= 1;
            case (stage)
              SC_RC_SET_ENT: begin stage <= SC_RC_CREDIT; pending_command.opcode <= 2; end
              SC_RC_CREDIT:  begin stage <= SC_RC_UPDATE; pending_command.opcode <= 3; end
              default:       begin stage <= SC_RC_EVENT; pending_command.opcode <= 4; end
            endcase
            return;
        end
`endif
        if (stage == SC_ICH_SAMPLE) begin
            last_hit <= $signed(value0);
            last_lookup <= $signed(value1);
            last_pixels[0] <= $signed(value2);
`ifdef DSCE_GROUP_ICH
            group_ich[sample_index] <= {value0[0],value1[4:0]};
            stage <= SC_ICH_A;
            return;
`endif
        end
`ifdef DSCE_GROUP_ICH
        if (stage == SC_ICH_A) entropy_index <= 0;
        if ((stage == SC_ICH_A) &&
`else
        if ((stage == SC_ENT_ICH) && (entropy_index == MODEL_NUM_SSPS) &&
`endif
            (sample_index + 1 < sample_count)) begin
            sample_index <= sample_index + 1;
`ifdef DSCE_OVERLAP_PQR
            stage <= SC_ICH_SAMPLE;
`else
            unit <= 0;
            stage <= SC_PQR;
`endif
            return;
        end
        stage <= stage_after;
    end
endtask

// SliceCtrlUnit::tick(): synchronous active-low reset, then the same mutually
// exclusive pending/waiting/PQR/step priorities as the C++ shell.
always @(posedge clk) begin
    if (!rst_n) begin
        stage <= SC_INIT;
        stage_after <= SC_INIT;
        slice_index <= SC_SLICE_BITS'(CORE_ID);
        pending_command <= '0;
        reset_slice(CORE_ID);
    end else if (!done) begin
`ifdef DSCE_OVERLAP_PQR
        if (stage == SC_GROUP_UPDATE && !command_pending && !waiting) begin
            pqr_active <= 1;
            pqr_sample <= 0;
            unit <= 0;
        end else if (pqr_fire) begin
`ifdef DSCE_VECTOR_PQR
            pqr_active <= 0;
`else
            if (unit + 1 == MODEL_UNITS_PER_GROUP) begin
                unit <= 0;
                if (pqr_sample + 1 == sample_count) pqr_active <= 0;
                else pqr_sample <= pqr_sample + 1;
            end else unit <= unit + 1;
`endif
        end
`endif
`ifdef DSCE_GROUP_FRONT
        if (flat_issue && cmd_flatness.rdy) flat_issue <= 0;
`endif
`ifdef DSCE_GROUP_WRITE
`ifdef DSCE_COMMIT_QUEUE
        if (write_issue && cmd_mode_commit.rdy) begin
            write_issue <= write_first;
            write_first <= 0;
        end
`else
        if (write_issue && cmd_mode_commit.rdy) write_issue <= 0;
`endif
`endif
`ifdef DSCE_ICH_QUEUE
        // The next lookup can execute while the previous result travels
        // to mode. Only a matching acknowledgement releases the slot.
        if (resp_ich.vld && resp_ich.rdy && ich_phase != IQ_IDLE) begin
            if (resp_ich.data.slice_id != slice[15:0] ||
                resp_ich.data.group_id != group_count[15:0] ||
                resp_ich.data.opcode != (ich_phase == IQ_UPDATE ? 8'd2 : 8'd3) ||
                resp_ich.data.status != 0) begin
                error <= 2;
                done <= 1;
            end else if (ich_phase == IQ_UPDATE) begin
                ich_phase <= IQ_LOOKUP;
            end else begin
                group_ich[ich_slot] <= {resp_ich.data.value0[0], resp_ich.data.value1[4:0]};
                last_hit <= resp_ich.data.value0;
                last_lookup <= resp_ich.data.value1;
                last_pixels[0] <= resp_ich.data.value2;
                ich_phase <= IQ_SEND;
            end
        end
        if (ich_phase == IQ_SEND && cmd_mode_commit.rdy) ich_phase <= IQ_ACK;
        if (ich_phase == IQ_ACK && resp_mode_commit.vld) begin
            if (resp_mode_commit.data.slice_id != slice[15:0] ||
                resp_mode_commit.data.group_id != group_count[15:0] ||
                resp_mode_commit.data.opcode != 6 || resp_mode_commit.data.status != 0) begin
                error <= 2;
                done <= 1;
            end else if (ich_slot + 1'b1 == sample_count[1:0]) begin
                ich_phase <= IQ_IDLE;
            end else begin
                ich_slot <= ich_slot + 1'b1;
                ich_phase <= IQ_LOOKUP;
            end
        end
        if (ich_issue && cmd_ich.rdy) begin
            ich_issue <= ich_cursor != sample_count[1:0];
            ich_cursor <= ich_cursor + 1'b1;
        end
`endif
`ifdef DSCE_RC_QUEUE
        if (rc_issue && cmd_rate_control.rdy) begin
            rc_issue <= rc_cursor != 3;
            rc_cursor <= rc_cursor + 1'b1;
        end
`endif
`ifdef DSCE_GROUP_SSP
`ifdef DSCE_STREAM_SETUP
        // Each channel is independent under backpressure. Acknowledgements
        // cannot appear until after the command FIFO accepts the request.
        setup_send <= setup_send & ~{cmd_substream_mux.rdy,cmd_entropy2.rdy,cmd_entropy1.rdy,cmd_entropy0.rdy};
        setup_wait <= (setup_wait & ~{resp_substream_mux.vld,resp_entropy2.vld,resp_entropy1.vld,resp_entropy0.vld}) |
                      (setup_send & {cmd_substream_mux.rdy,cmd_entropy2.rdy,cmd_entropy1.rdy,cmd_entropy0.rdy});
        if ((setup_wait[0] && resp_entropy0.vld && setup_bad(resp_entropy0.data,7)) ||
            (setup_wait[1] && resp_entropy1.vld && setup_bad(resp_entropy1.data,7)) ||
            (setup_wait[2] && resp_entropy2.vld && setup_bad(resp_entropy2.data,7)) ||
            (setup_wait[3] && resp_substream_mux.vld && setup_bad(resp_substream_mux.data,2))) begin
            done <= 1;
            error <= 2;
        end
`endif
        ssp_issue <= ssp_issue & ~{cmd_entropy2.rdy,cmd_entropy1.rdy,cmd_entropy0.rdy};
`endif
        if (command_pending) begin
            if (command_fire) begin
                command_pending <= 1'b0;
                waiting <= 1'b1;
            end
        end else if (waiting) begin
            if (response_fire) begin
                if ((selected_response.opcode != pending_command.opcode) ||
                    (selected_response.slice_id != pending_command.slice_id) ||
                    (selected_response.group_id != pending_command.group_id)) begin
                    error <= 2;
                end else begin
                    waiting <= 1'b0;
                    accept_response(selected_response.status, selected_response.value0,
                                    selected_response.value1, selected_response.value2);
                end
            end
`ifdef DSCE_OVERLAP_PQR
`ifdef DSCE_EARLY_FLAT
        // Flatness uses original pixels and writes no PQR payload fields.
        // Hold its registered result until the final PQR request transfers.
        end else if (stage == SC_RC_APPLY_FLAT && pqr_active) begin
`else
        end else if (stage == SC_FLAT && pqr_active) begin
`endif
            // Do not advance group state while the last request is stalled.
`ifdef DSCE_ICH_QUEUE
        end else if (stage == SC_MODE_RC && ich_phase != IQ_IDLE) begin
            // Only the mode setup depends on all ICH samples being accepted.
`ifdef DSCE_STREAM_SETUP
        end else if (stage == SC_MUX_BEGIN && (|setup_send || |setup_wait)) begin
            // Do not launch any syntax until all four destinations are ready.
`endif
`endif
`else
        end else if (stage == SC_PQR) begin
            if (pqr_fire) begin
                if (unit + 1 >= MODEL_UNITS_PER_GROUP) begin
                    // subc_sc_pqr_sent() changes stage before step_once() in the
                    // same C++ tick, so issue ICH_SAMPLE here as one atomic tick.
                    unit <= 0;
                    stage <= SC_ICH_SAMPLE;
                    issue_command(SC_TARGET_ICH, 3, SC_ICH_PIXELS,
                                  hpos + sample_index, vpos, qp, sample_index);
                end else begin
                    unit <= unit + 1;
                end
            end
            // With no legal PQR request, subc_sc_step(SC_PQR) is idle.
`endif
        end else begin
            step_once();
        end
    end
end
