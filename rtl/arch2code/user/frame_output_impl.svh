// User-owned FrameOutput implementation.  Included inside dsce_frame_output.
// STALL_MODULUS is an arch2code block parameter, not a format configuration bit.
import dsce_case_config_pkg::*;

`ifdef DSCE_BAND_STREAM
localparam bit FRAME_WINDOW = 1;
if (SLICE_GRID_SLICES_PER_LINE != 2 || DSC_VBR_ENABLE != 0) begin : unsupported_band
    $error("DSCE_BAND_STREAM requires two CBR slices per line");
end
`else
localparam bit FRAME_WINDOW = 0;
`endif
localparam int FRAME_SLICE_COUNT = FRAME_WINDOW ? 2 : SLICE_GRID_SLICE_COUNT;
localparam int FRAME_COLUMNS = SLICE_GRID_SLICES_PER_LINE;
localparam int FRAME_BANDS = SLICE_GRID_SLICE_ROWS;
localparam int FRAME_ROWS = MODEL_SLICE_HEIGHT;
localparam int FRAME_MAX_SLICE_BYTES = MUX_POSTMUX_BYTES;
localparam int FRAME_HEADER_BYTES = 132;

typedef enum logic [1:0] {
    FRAME_COLLECT,
    FRAME_HEADER,
    FRAME_PAYLOAD,
    FRAME_DONE
} frame_output_state_t;

frame_output_state_t frame_state;
// Eight consecutive payload bytes always visit distinct banks.
localparam int FRAME_BANK_ROWS = (FRAME_MAX_SLICE_BYTES + 7) / 8;
localparam int FRAME_BANK_DEPTH = ((FRAME_SLICE_COUNT + 1) / 2) * FRAME_BANK_ROWS;
localparam int FRAME_ADDR_BITS = FRAME_BANK_DEPTH > 1 ? $clog2(FRAME_BANK_DEPTH) : 1;
typedef logic [FRAME_ADDR_BITS-1:0] frame_addr_t;
typedef struct packed {
    logic parity;
    logic [7:0] valid;
    frame_addr_t [7:0] addr;
    logic [7:0][7:0] bytes;
} frame_write_t;
frame_write_t frame_wr0, frame_wr1, frame_pending;
wire frame_draining = |frame_pending.valid;
logic [7:0][7:0] frame_rd;
logic [31:0] frame_first_byte;
// CBR only needs a sticky size check. VBR retains one 16-bit size
// per row for emission and accumulates the total as metadata arrives.
logic [15:0] frame_chunk_sizes [0:FRAME_SLICE_COUNT*FRAME_ROWS-1];
logic [31:0] frame_expected [0:FRAME_SLICE_COUNT-1];
logic [FRAME_SLICE_COUNT-1:0] frame_bad_size;
logic [31:0] frame_byte_counts [0:FRAME_SLICE_COUNT-1];
logic [31:0] frame_metadata_counts [0:FRAME_SLICE_COUNT-1];
logic [31:0] frame_read_offsets [0:FRAME_SLICE_COUNT-1];
logic [FRAME_SLICE_COUNT-1:0] frame_completed;
logic [FRAME_SLICE_COUNT-1:0] frame_chunk_last;
logic [FRAME_SLICE_COUNT-1:0] frame_metadata_last;
logic frame_all_ready;
logic frame_status_pending;
logic [7:0] frame_error;
logic [31:0] frame_stall_phase;
logic [15:0] frame_lfsr_state;
logic frame_receive_enable;

logic [31:0] frame_out_band, frame_out_x, frame_out_y, frame_out_slice;
// In stream mode each parity has one payload slot. A faster core may
// already present the following band. Its token must stay in its FIFO.
function automatic logic frame_current(input logic [15:0] id);
    return !FRAME_WINDOW || int'(id[15:1]) == frame_out_band;
endfunction
function automatic int unsigned frame_slot(input logic [15:0] id);
    return FRAME_WINDOW ? int'(id[0]) : int'(id);
endfunction
logic [31:0] frame_out_offset;
logic [31:0] frame_out_chunk_bytes;
logic [31:0] frame_out_total_bytes;
logic [31:0] frame_out_beat_bytes;
logic frame_end_chunk;
chunk_st frame_next_beat, frame_output_q;
logic frame_valid_q;
assign dsc_out.data = frame_output_q;
assign dsc_out.vld = frame_valid_q;
wire frame_slot_free = !frame_valid_q || dsc_out.rdy;

function automatic int unsigned frame_count_enabled(input logic [7:0] enable);
    int lane;
    begin
        frame_count_enabled = 0;
        for (lane = 0; lane < 8; ++lane)
            if (enable[lane]) frame_count_enabled = frame_count_enabled + 1;
    end
endfunction

// Compact sparse byte enables before striping. Each core writes at most
// once per bank, even when the input beat straddles an eight-byte row.
function automatic frame_write_t frame_plan_write(
    input int unsigned slice_id, input logic [7:0] enable, input logic [63:0] data,
    input logic accepted, input int unsigned preceding);
    frame_write_t plan;
    int unsigned offset;
    plan = '0;
    offset = 0;
    if (accepted && slice_id < FRAME_SLICE_COUNT) begin
        plan.parity = slice_id[0];
        offset = frame_byte_counts[slice_id] + preceding;
        if (offset + frame_count_enabled(enable) <= FRAME_MAX_SLICE_BYTES)
            for (int lane = 0; lane < 8; ++lane)
                if (enable[lane]) begin
                    plan.valid[offset[2:0]] = 1'b1;
                    plan.addr[offset[2:0]] = frame_addr_t'((slice_id / 2) * FRAME_BANK_ROWS + offset / 8);
                    plan.bytes[offset[2:0]] = data[lane*8 +: 8];
                    offset++;
                end
    end
    return plan;
endfunction

// Plan both writes from the current state. Apply synchronous reset only
// to the final enables, outside the offset and sparse-byte calculations.
wire frame_collecting = frame_receive_enable && frame_state == FRAME_COLLECT;
wire frame_can_take = !frame_draining && frame_collecting;
logic [31:0] frame_preceding;
assign frame_preceding = (chunk_c0.vld && frame_can_take && frame_current(chunk_c0.data.slice_id) &&
                           chunk_c0.data.slice_id == chunk_c1.data.slice_id) ?
                          frame_count_enabled(chunk_c0.data.byte_enable) : 0;
assign frame_wr0 = frame_plan_write(frame_slot(chunk_c0.data.slice_id), chunk_c0.data.byte_enable,
                                    chunk_c0.data.data, chunk_c0.vld && frame_can_take && frame_current(chunk_c0.data.slice_id), 0);
assign frame_wr1 = frame_plan_write(frame_slot(chunk_c1.data.slice_id), chunk_c1.data.byte_enable,
                                    chunk_c1.data.data, chunk_c1.vld && frame_can_take && frame_current(chunk_c1.data.slice_id), frame_preceding);

// A VBR chunk starts with two size bytes. The first beat therefore reads
// payload bytes 0..5 and the next starts at byte 6.
// Each completed CBR row consumes exactly DSC_CHUNK_SIZE bytes per
// slice. Use its row number directly, without selecting a slice counter.
assign frame_first_byte = DSC_VBR_ENABLE == 0 ? frame_out_y * DSC_CHUNK_SIZE + frame_out_offset :
                          frame_read_offsets[frame_out_slice] + frame_out_offset -
                          ((DSC_VBR_ENABLE != 0 && frame_out_offset != 0) ? 2 : 0);
// Even and odd slices have independent byte banks. Only a same-parity
// overlap needs a second cycle. Retain the already computed byte addresses
// because both accepted beats advance the slice counters immediately.
wire [7:0] frame_conflicts = (frame_wr0.parity == frame_wr1.parity) ?
                             frame_wr0.valid & frame_wr1.valid : 8'b0;
always_ff @(posedge clk) begin
    frame_pending.valid <= rst_n ? frame_conflicts : 8'b0;
    if (|frame_conflicts) begin
        frame_pending.parity <= frame_wr1.parity;
        frame_pending.addr <= frame_wr1.addr;
        frame_pending.bytes <= frame_wr1.bytes;
    end
end

for (genvar bank = 0; bank < 8; ++bank) begin : frame_payload_bank
    wire [31:0] row = frame_first_byte / 8 + ((bank < frame_first_byte[2:0]) ? 1 : 0);
    wire frame_addr_t rd_addr = frame_addr_t'((frame_out_slice / 2) * FRAME_BANK_ROWS + row);
    wire [7:0] bank_rd [0:1];
    assign frame_rd[bank] = (frame_state == FRAME_PAYLOAD && row < FRAME_BANK_ROWS) ?
                            bank_rd[frame_out_slice[0]] : 8'h00;
    for (genvar group = 0; group < 2; ++group) begin : slice_bank
        localparam int DEPTH = ((FRAME_SLICE_COUNT + 1 - group) / 2) * FRAME_BANK_ROWS;
        if (DEPTH > 0) begin : active
            logic [7:0] storage [0:DEPTH-1];
            localparam int AW = DEPTH > 1 ? $clog2(DEPTH) : 1;
            wire replay = frame_pending.valid[bank] && frame_pending.parity == group;
            wire wr0 = frame_wr0.valid[bank] && frame_wr0.parity == group;
            wire wr1 = frame_wr1.valid[bank] && frame_wr1.parity == group;
            wire frame_addr_t addr = replay ? frame_pending.addr[bank] :
                                     wr0 ? frame_wr0.addr[bank] : frame_wr1.addr[bank];
            wire [7:0] data = replay ? frame_pending.bytes[bank] :
                              wr0 ? frame_wr0.bytes[bank] : frame_wr1.bytes[bank];
            assign bank_rd[group] = storage[rd_addr[AW-1:0]];
            always_ff @(posedge clk)
                if (rst_n && (replay || wr0 || wr1)) storage[addr[AW-1:0]] <= data;
        end else begin : empty
            assign bank_rd[group] = '0;
        end
    end
end

function automatic logic [7:0] frame_header_byte(input int unsigned index);
    begin
        case (index)
          0: frame_header_byte = 8'h44; // D
          1: frame_header_byte = 8'h53; // S
          2: frame_header_byte = 8'h43; // C
          3: frame_header_byte = 8'h46; // F
          default: frame_header_byte = PPS_BYTES[index-4];
        endcase
    end
endfunction

function automatic logic [7:0] frame_payload_byte(input int unsigned index);
    int unsigned payload_index;
    begin
        if (DSC_VBR_ENABLE && index == 0) begin
            frame_payload_byte = frame_chunk_sizes[frame_out_slice * FRAME_ROWS + frame_out_y][15:8];
        end else if (DSC_VBR_ENABLE && index == 1) begin
            frame_payload_byte = frame_chunk_sizes[frame_out_slice * FRAME_ROWS + frame_out_y][7:0];
        end else begin
            payload_index = index - (DSC_VBR_ENABLE ? 2 : 0);
            if (DSC_VBR_ENABLE == 0)
                frame_payload_byte = frame_rd[(frame_out_y * DSC_CHUNK_SIZE + payload_index) % 8];
            else
                frame_payload_byte = frame_rd[(frame_read_offsets[frame_out_slice] + payload_index) % 8];
        end
    end
endfunction

// Advance after a chunk's final byte (or directly for an empty CBR chunk).
task automatic frame_advance_chunk;
    begin
        frame_read_offsets[frame_out_slice] <= frame_read_offsets[frame_out_slice] +
                                               frame_out_chunk_bytes;
        frame_out_offset <= 0;
        if (frame_out_x + 1 < FRAME_COLUMNS) begin
            frame_out_x <= frame_out_x + 1;
            frame_out_slice <= frame_out_slice + 1;
        end else begin
            frame_out_x <= 0;
            frame_out_slice <= FRAME_WINDOW ? 0 : frame_out_band * FRAME_COLUMNS;
            if (frame_out_y + 1 < FRAME_ROWS) begin
                frame_out_y <= frame_out_y + 1;
            end else begin
                frame_out_y <= 0;
                if (!FRAME_WINDOW && frame_out_band + 1 < FRAME_BANDS) begin
                    frame_out_band <= frame_out_band + 1;
                    frame_out_slice <= (frame_out_band + 1) * FRAME_COLUMNS;
                end else begin
                    frame_state <= FRAME_DONE;
                    // A nonempty last beat still has to retire from the output slot.
                    if (frame_out_total_bytes == 0) frame_status_pending <= 1'b1;
                end
            end
        end
    end
endtask

// A phase counter is exactly cycle_++ % STALL_MODULUS without a hardware
// divider: phase zero is the stalled receive tick, including the first tick.
always_comb begin
    frame_receive_enable = STALL_SEED != 0 ? frame_lfsr_state[1:0] != 2'b00 :
                           ((STALL_MODULUS == 0) || (frame_stall_phase != 0));

    task_port.rdy = rst_n;
    chunk_c0.rdy = rst_n && frame_can_take && (!chunk_c0.vld || frame_current(chunk_c0.data.slice_id));
    chunk_c1.rdy = rst_n && frame_can_take && (!chunk_c1.vld || frame_current(chunk_c1.data.slice_id));
    metadata_c0.rdy = rst_n && frame_collecting && (!metadata_c0.vld || frame_current(metadata_c0.data.slice_id));
    metadata_c1.rdy = rst_n && frame_collecting && (!metadata_c1.vld || frame_current(metadata_c1.data.slice_id));
    status_c0.rdy = rst_n && frame_collecting && (!status_c0.vld || frame_current(status_c0.data.slice_id));
    status_c1.rdy = rst_n && frame_collecting && (!status_c1.vld || frame_current(status_c1.data.slice_id));

    frame_out_chunk_bytes = DSC_VBR_ENABLE ?
                            frame_chunk_sizes[frame_out_slice * FRAME_ROWS + frame_out_y] : DSC_CHUNK_SIZE;
    frame_out_total_bytes = frame_out_chunk_bytes + (DSC_VBR_ENABLE ? 2 : 0);
    // The cursor addresses the next beat, independent of downstream ready.
    // The first eight header bytes are staged on the COLLECT -> HEADER edge.
    frame_end_chunk = frame_out_offset + 8 >= frame_out_total_bytes;
    if (frame_state != FRAME_PAYLOAD)
        frame_out_beat_bytes = (FRAME_HEADER_BYTES - frame_out_offset > 8) ?
                               8 : FRAME_HEADER_BYTES - frame_out_offset;
    else
        frame_out_beat_bytes = frame_end_chunk ? frame_out_total_bytes - frame_out_offset : 8;

    frame_next_beat = '0;
    if (frame_state == FRAME_PAYLOAD) begin
        frame_next_beat.band = frame_out_band[15:0];
        frame_next_beat.x = frame_out_x[15:0];
        frame_next_beat.y = frame_out_y[15:0];
        frame_next_beat.slice_id = FRAME_WINDOW ? {frame_out_band[14:0], frame_out_slice[0]} :
                                   frame_out_slice[15:0];
        frame_next_beat.last[0] = frame_out_band == FRAME_BANDS - 1 &&
                                 frame_out_y == FRAME_ROWS - 1 &&
                                 frame_out_x == FRAME_COLUMNS - 1 && frame_end_chunk;
    end
    for (int lane = 0; lane < 8; ++lane) begin
        if (lane < frame_out_beat_bytes) begin
            frame_next_beat.byte_enable[lane] = 1'b1;
            if (frame_state == FRAME_PAYLOAD)
                frame_next_beat.data[lane*8 +: 8] = frame_payload_byte(frame_out_offset + lane);
            else
                frame_next_beat.data[lane*8 +: 8] = frame_header_byte(frame_out_offset + lane);
        end
    end

    status.vld = frame_status_pending;
    status.data = '0;
    status.data.done = 8'd1;
    status.data.error = frame_error;
end

// Check every condition used by FrameOutputUnit::all_slices_ready().  Any
// mismatch blocks finalization rather than emitting a truncated frame.
always_comb begin : frame_ready_check
    int slice;
    int unsigned expected;
    frame_all_ready = (frame_error == 0);
    for (slice = 0; slice < FRAME_SLICE_COUNT; ++slice) begin
        expected = DSC_VBR_ENABLE != 0 ? frame_expected[slice] : FRAME_ROWS * DSC_CHUNK_SIZE;
        if (!frame_completed[slice] || !frame_metadata_last[slice] ||
            frame_metadata_counts[slice] != FRAME_ROWS || frame_bad_size[slice] ||
            frame_byte_counts[slice] != expected ||
            (expected != 0 && !frame_chunk_last[slice]))
            frame_all_ready = 1'b0;
    end
end

logic _unused_task_data;
always_comb _unused_task_data = &{1'b0, task_port.data};

always_ff @(posedge clk) begin
    if (!rst_n) begin
        frame_state <= FRAME_COLLECT;
        frame_valid_q <= 1'b0;
        frame_output_q <= '0;
        frame_bad_size <= '0;
        frame_completed <= '0;
        frame_chunk_last <= '0;
        frame_metadata_last <= '0;
        frame_status_pending <= 1'b0;
        frame_error <= 0;
        frame_stall_phase <= 0;
        frame_lfsr_state <= STALL_SEED[15:0];
        frame_out_band <= 0;
        frame_out_x <= 0;
        frame_out_y <= 0;
        frame_out_slice <= 0;
        frame_out_offset <= 0;
        for (int slice = 0; slice < FRAME_SLICE_COUNT; ++slice) begin
            frame_byte_counts[slice] <= 0;
            frame_metadata_counts[slice] <= 0;
            frame_expected[slice] <= 0;
            frame_read_offsets[slice] <= 0;
        end
    end else begin
        if (STALL_SEED != 0)
            frame_lfsr_state <= {frame_lfsr_state[15] ^ frame_lfsr_state[13] ^
                                 frame_lfsr_state[12] ^ frame_lfsr_state[10],
                                 frame_lfsr_state[15:1]};
        if (STALL_MODULUS == 0)
            frame_stall_phase <= 0;
        /* verilator lint_off UNSIGNED */
        // STALL_MODULUS is an elaboration-time parameter; under the no-stall
        // specialization this comparison folds to a constant unsigned test.
        else if (frame_stall_phase + 1 >= STALL_MODULUS)
            frame_stall_phase <= 0;
        /* verilator lint_on UNSIGNED */
        else
            frame_stall_phase <= frame_stall_phase + 1;

        if (status.vld && status.rdy) frame_status_pending <= 1'b0;

        // Reset already dominates these state updates. Keep it off the
        // counting and error paths while masking the external ready signals.
        // Core 0 is processed before core 1, matching the Chronon tick order.
        if (chunk_c0.vld && frame_can_take && frame_current(chunk_c0.data.slice_id)) begin : frame_receive_chunk_c0
            automatic int unsigned offset;
            automatic int unsigned slice;
            slice = frame_slot(chunk_c0.data.slice_id);
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else if (frame_byte_counts[slice] +
                         frame_count_enabled(chunk_c0.data.byte_enable) > FRAME_MAX_SLICE_BYTES) begin
                frame_error <= 8'd2;
            end else begin
                offset = frame_byte_counts[slice] +
                         frame_count_enabled(chunk_c0.data.byte_enable);
                frame_byte_counts[slice] <= offset;
                if (chunk_c0.data.last) frame_chunk_last[slice] <= 1'b1;
            end
        end
        if (chunk_c1.vld && frame_can_take && frame_current(chunk_c1.data.slice_id)) begin : frame_receive_chunk_c1
            automatic int unsigned offset;
            automatic int unsigned slice;
            slice = frame_slot(chunk_c1.data.slice_id);
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else if (frame_byte_counts[slice] + frame_preceding +
                         frame_count_enabled(chunk_c1.data.byte_enable) > FRAME_MAX_SLICE_BYTES) begin
                frame_error <= 8'd2;
            end else begin
                offset = frame_byte_counts[slice] + frame_preceding +
                         frame_count_enabled(chunk_c1.data.byte_enable);
                frame_byte_counts[slice] <= offset;
                if (chunk_c1.data.last) frame_chunk_last[slice] <= 1'b1;
            end
        end

        if (metadata_c0.vld && frame_collecting && frame_current(metadata_c0.data.slice_id)) begin : frame_receive_metadata_c0
            automatic int unsigned slice;
            slice = frame_slot(metadata_c0.data.slice_id);
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else if (frame_metadata_counts[slice] >= FRAME_ROWS) begin
                frame_error <= 8'd2;
                frame_metadata_counts[slice] <= frame_metadata_counts[slice] + 1;
            end else begin
                if (DSC_VBR_ENABLE != 0) begin
                    frame_chunk_sizes[slice * FRAME_ROWS + frame_metadata_counts[slice]] <= metadata_c0.data.size;
                    frame_expected[slice] <= frame_expected[slice] + int'(metadata_c0.data.size);
                end else if (int'(metadata_c0.data.size) != DSC_CHUNK_SIZE)
                    frame_bad_size[slice] <= 1'b1;
                frame_metadata_counts[slice] <= frame_metadata_counts[slice] + 1;
                if (metadata_c0.data.last) frame_metadata_last[slice] <= 1'b1;
            end
        end
        if (metadata_c1.vld && frame_collecting && frame_current(metadata_c1.data.slice_id)) begin : frame_receive_metadata_c1
            automatic int unsigned slice;
            automatic int unsigned row;
            slice = frame_slot(metadata_c1.data.slice_id);
            row = 0;
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else begin
                row = frame_metadata_counts[slice] +
                      ((metadata_c0.vld && frame_collecting && frame_current(metadata_c0.data.slice_id) &&
                        metadata_c0.data.slice_id == metadata_c1.data.slice_id) ? 1 : 0);
                if (row >= FRAME_ROWS) begin
                    frame_error <= 8'd2;
                    frame_metadata_counts[slice] <= row + 1;
                end else begin
                    if (DSC_VBR_ENABLE != 0) begin
                        frame_chunk_sizes[slice * FRAME_ROWS + row] <= metadata_c1.data.size;
                        frame_expected[slice] <= frame_expected[slice] + int'(metadata_c1.data.size) +
                                                ((metadata_c0.vld && frame_collecting && frame_current(metadata_c0.data.slice_id) && frame_slot(metadata_c0.data.slice_id) == slice)
                                                  ? int'(metadata_c0.data.size) : 0);
                    end else if (int'(metadata_c1.data.size) != DSC_CHUNK_SIZE)
                        frame_bad_size[slice] <= 1'b1;
                    frame_metadata_counts[slice] <= row + 1;
                    if (metadata_c1.data.last) frame_metadata_last[slice] <= 1'b1;
                end
            end
        end

        if (status_c0.vld && frame_collecting && frame_current(status_c0.data.slice_id)) begin
            if (frame_slot(status_c0.data.slice_id) >= FRAME_SLICE_COUNT ||
                !status_c0.data.done || status_c0.data.error != 0)
                frame_error <= status_c0.data.error != 0 ? status_c0.data.error : 8'd2;
            else
                frame_completed[frame_slot(status_c0.data.slice_id)] <= 1'b1;
        end
        if (status_c1.vld && frame_collecting && frame_current(status_c1.data.slice_id)) begin
            if (frame_slot(status_c1.data.slice_id) >= FRAME_SLICE_COUNT ||
                !status_c1.data.done || status_c1.data.error != 0)
                frame_error <= status_c1.data.error != 0 ? status_c1.data.error : 8'd2;
            else
                frame_completed[frame_slot(status_c1.data.slice_id)] <= 1'b1;
        end

        if (frame_state == FRAME_COLLECT && !frame_draining && frame_all_ready) begin
            if (FRAME_WINDOW && frame_out_band != 0) begin
                frame_state <= FRAME_PAYLOAD;
            end else begin
                frame_state <= FRAME_HEADER;
                frame_output_q <= frame_next_beat;
                frame_valid_q <= 1'b1;
                frame_out_offset <= 8;
            end
        end else if (frame_slot_free) begin
            // Consume and replace the current beat on the same edge. The
            // cursor and every field of a held beat freeze together on stalls.
            if (frame_state == FRAME_HEADER) begin
                frame_output_q <= frame_next_beat;
                frame_valid_q <= 1'b1;
                if (frame_out_offset + 8 >= FRAME_HEADER_BYTES) begin
                    frame_state <= FRAME_PAYLOAD;
                    frame_out_offset <= 0;
                end else
                    frame_out_offset <= frame_out_offset + 8;
            end else if (frame_state == FRAME_PAYLOAD) begin
                frame_output_q <= frame_next_beat;
                frame_valid_q <= frame_out_total_bytes != 0;
                if (frame_end_chunk)
                    frame_advance_chunk();
                else
                    frame_out_offset <= frame_out_offset + 8;
            end else if (frame_state == FRAME_DONE && frame_valid_q) begin
                frame_valid_q <= 1'b0;
                if (FRAME_WINDOW && frame_out_band + 1 < FRAME_BANDS) begin
                    // Recycle slots only after the last stalled beat retires.
                    frame_state <= FRAME_COLLECT;
                    frame_out_band <= frame_out_band + 1;
                    frame_completed <= '0;
                    frame_chunk_last <= '0;
                    frame_metadata_last <= '0;
                    for (int slot = 0; slot < FRAME_SLICE_COUNT; ++slot) begin
                        frame_byte_counts[slot] <= 0;
                        frame_metadata_counts[slot] <= 0;
                    end
                end else frame_status_pending <= 1'b1;
            end
        end
    end
end
