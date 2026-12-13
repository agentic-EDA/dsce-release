// User-owned FrameOutput implementation.  Included inside dsce_frame_output.
// STALL_MODULUS is an arch2code block parameter, not a format configuration bit.
import dsce_case_config_pkg::*;

localparam int FRAME_SLICE_COUNT = SLICE_GRID_SLICE_COUNT;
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
logic [7:0] frame_slice_buffers [0:FRAME_SLICE_COUNT-1][0:FRAME_MAX_SLICE_BYTES-1];
logic [15:0] frame_chunk_sizes [0:FRAME_SLICE_COUNT-1][0:FRAME_ROWS-1];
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
logic [31:0] frame_out_offset;
logic [31:0] frame_out_chunk_bytes;
logic [31:0] frame_out_total_bytes;
logic [31:0] frame_out_beat_bytes;

function automatic int unsigned frame_count_enabled(input logic [7:0] enable);
    int lane;
    begin
        frame_count_enabled = 0;
        for (lane = 0; lane < 8; ++lane)
            if (enable[lane]) frame_count_enabled = frame_count_enabled + 1;
    end
endfunction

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
            frame_payload_byte = frame_chunk_sizes[frame_out_slice][frame_out_y][15:8];
        end else if (DSC_VBR_ENABLE && index == 1) begin
            frame_payload_byte = frame_chunk_sizes[frame_out_slice][frame_out_y][7:0];
        end else begin
            payload_index = index - (DSC_VBR_ENABLE ? 2 : 0);
            frame_payload_byte = frame_slice_buffers[frame_out_slice]
                [frame_read_offsets[frame_out_slice] + payload_index];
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
            frame_out_slice <= frame_out_band * FRAME_COLUMNS;
            if (frame_out_y + 1 < FRAME_ROWS) begin
                frame_out_y <= frame_out_y + 1;
            end else begin
                frame_out_y <= 0;
                if (frame_out_band + 1 < FRAME_BANDS) begin
                    frame_out_band <= frame_out_band + 1;
                    frame_out_slice <= (frame_out_band + 1) * FRAME_COLUMNS;
                end else begin
                    frame_state <= FRAME_DONE;
                    frame_status_pending <= 1'b1;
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
    chunk_c0.rdy = rst_n && frame_receive_enable && frame_state == FRAME_COLLECT;
    chunk_c1.rdy = rst_n && frame_receive_enable && frame_state == FRAME_COLLECT;
    metadata_c0.rdy = rst_n && frame_receive_enable && frame_state == FRAME_COLLECT;
    metadata_c1.rdy = rst_n && frame_receive_enable && frame_state == FRAME_COLLECT;
    status_c0.rdy = rst_n && frame_receive_enable && frame_state == FRAME_COLLECT;
    status_c1.rdy = rst_n && frame_receive_enable && frame_state == FRAME_COLLECT;

    frame_out_chunk_bytes = DSC_VBR_ENABLE ?
                            frame_chunk_sizes[frame_out_slice][frame_out_y] : DSC_CHUNK_SIZE;
    frame_out_total_bytes = frame_out_chunk_bytes + (DSC_VBR_ENABLE ? 2 : 0);
    if (frame_state == FRAME_HEADER) begin
        frame_out_beat_bytes = (FRAME_HEADER_BYTES - frame_out_offset > 8) ?
                               8 : FRAME_HEADER_BYTES - frame_out_offset;
    end else if (frame_out_total_bytes > frame_out_offset) begin
        frame_out_beat_bytes = (frame_out_total_bytes - frame_out_offset > 8) ?
                               8 : frame_out_total_bytes - frame_out_offset;
    end else begin
        frame_out_beat_bytes = 0;
    end

    dsc_out.vld = rst_n && (frame_state == FRAME_HEADER ||
                  (frame_state == FRAME_PAYLOAD && frame_out_total_bytes != 0));
    dsc_out.data = '0;
    dsc_out.data.band = frame_state == FRAME_PAYLOAD ? frame_out_band[15:0] : 0;
    dsc_out.data.x = frame_state == FRAME_PAYLOAD ? frame_out_x[15:0] : 0;
    dsc_out.data.y = frame_state == FRAME_PAYLOAD ? frame_out_y[15:0] : 0;
    dsc_out.data.slice_id = frame_state == FRAME_PAYLOAD ? frame_out_slice[15:0] : 0;
    for (int lane = 0; lane < 8; ++lane) begin
        if (lane < frame_out_beat_bytes) begin
            dsc_out.data.byte_enable[lane] = 1'b1;
            if (frame_state == FRAME_HEADER)
                dsc_out.data.data[lane*8 +: 8] = frame_header_byte(frame_out_offset + lane);
            else
                dsc_out.data.data[lane*8 +: 8] = frame_payload_byte(frame_out_offset + lane);
        end
    end
    if (frame_state == FRAME_PAYLOAD &&
        frame_out_band + 1 == FRAME_BANDS &&
        frame_out_y + 1 == FRAME_ROWS &&
        frame_out_x + 1 == FRAME_COLUMNS &&
        frame_out_offset + frame_out_beat_bytes == frame_out_total_bytes)
        dsc_out.data.last = 8'd1;

    status.vld = rst_n && frame_status_pending;
    status.data = '0;
    status.data.done = 8'd1;
    status.data.error = frame_error;
end

// Check every condition used by FrameOutputUnit::all_slices_ready().  Any
// mismatch blocks finalization rather than emitting a truncated frame.
always_comb begin : frame_ready_check
    int slice;
    int row;
    int unsigned expected;
    logic sizes_ok;
    frame_all_ready = (frame_error == 0);
    for (slice = 0; slice < FRAME_SLICE_COUNT; ++slice) begin
        expected = 0;
        sizes_ok = 1'b1;
        for (row = 0; row < FRAME_ROWS; ++row) begin
            if (DSC_VBR_ENABLE)
                expected = expected + frame_chunk_sizes[slice][row];
            else if (frame_chunk_sizes[slice][row] != DSC_CHUNK_SIZE)
                sizes_ok = 1'b0;
        end
        if (!DSC_VBR_ENABLE) expected = FRAME_ROWS * DSC_CHUNK_SIZE;
        if (!frame_completed[slice] || !frame_metadata_last[slice] ||
            frame_metadata_counts[slice] != FRAME_ROWS || !sizes_ok ||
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

        // Core 0 is processed before core 1, matching the Chronon tick order.
        if (chunk_c0.vld && chunk_c0.rdy) begin : frame_receive_chunk_c0
            automatic int unsigned offset;
            automatic int unsigned slice;
            slice = chunk_c0.data.slice_id;
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else if (frame_byte_counts[slice] +
                         frame_count_enabled(chunk_c0.data.byte_enable) > FRAME_MAX_SLICE_BYTES) begin
                frame_error <= 8'd2;
            end else begin
                offset = frame_byte_counts[slice];
                for (int lane = 0; lane < 8; ++lane) begin
                    if (chunk_c0.data.byte_enable[lane]) begin
                        frame_slice_buffers[slice][offset] <= chunk_c0.data.data[lane*8 +: 8];
                        offset = offset + 1;
                    end
                end
                frame_byte_counts[slice] <= offset;
                if (chunk_c0.data.last) frame_chunk_last[slice] <= 1'b1;
            end
        end
        if (chunk_c1.vld && chunk_c1.rdy) begin : frame_receive_chunk_c1
            automatic int unsigned offset;
            automatic int unsigned slice;
            automatic int unsigned preceding;
            slice = chunk_c1.data.slice_id;
            preceding = (chunk_c0.vld && chunk_c0.rdy &&
                         chunk_c0.data.slice_id == chunk_c1.data.slice_id) ?
                        frame_count_enabled(chunk_c0.data.byte_enable) : 0;
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else if (frame_byte_counts[slice] + preceding +
                         frame_count_enabled(chunk_c1.data.byte_enable) > FRAME_MAX_SLICE_BYTES) begin
                frame_error <= 8'd2;
            end else begin
                offset = frame_byte_counts[slice] + preceding;
                for (int lane = 0; lane < 8; ++lane) begin
                    if (chunk_c1.data.byte_enable[lane]) begin
                        frame_slice_buffers[slice][offset] <= chunk_c1.data.data[lane*8 +: 8];
                        offset = offset + 1;
                    end
                end
                frame_byte_counts[slice] <= offset;
                if (chunk_c1.data.last) frame_chunk_last[slice] <= 1'b1;
            end
        end

        if (metadata_c0.vld && metadata_c0.rdy) begin : frame_receive_metadata_c0
            automatic int unsigned slice;
            slice = metadata_c0.data.slice_id;
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else if (frame_metadata_counts[slice] >= FRAME_ROWS) begin
                frame_error <= 8'd2;
                frame_metadata_counts[slice] <= frame_metadata_counts[slice] + 1;
            end else begin
                frame_chunk_sizes[slice][frame_metadata_counts[slice]] <= metadata_c0.data.size;
                frame_metadata_counts[slice] <= frame_metadata_counts[slice] + 1;
                if (metadata_c0.data.last) frame_metadata_last[slice] <= 1'b1;
            end
        end
        if (metadata_c1.vld && metadata_c1.rdy) begin : frame_receive_metadata_c1
            automatic int unsigned slice;
            automatic int unsigned row;
            slice = metadata_c1.data.slice_id;
            row = 0;
            if (slice >= FRAME_SLICE_COUNT) begin
                frame_error <= 8'd2;
            end else begin
                row = frame_metadata_counts[slice] +
                      ((metadata_c0.vld && metadata_c0.rdy &&
                        metadata_c0.data.slice_id == metadata_c1.data.slice_id) ? 1 : 0);
                if (row >= FRAME_ROWS) begin
                    frame_error <= 8'd2;
                    frame_metadata_counts[slice] <= row + 1;
                end else begin
                    frame_chunk_sizes[slice][row] <= metadata_c1.data.size;
                    frame_metadata_counts[slice] <= row + 1;
                    if (metadata_c1.data.last) frame_metadata_last[slice] <= 1'b1;
                end
            end
        end

        if (status_c0.vld && status_c0.rdy) begin
            if (status_c0.data.slice_id >= FRAME_SLICE_COUNT ||
                !status_c0.data.done || status_c0.data.error != 0)
                frame_error <= status_c0.data.error != 0 ? status_c0.data.error : 8'd2;
            else
                frame_completed[status_c0.data.slice_id] <= 1'b1;
        end
        if (status_c1.vld && status_c1.rdy) begin
            if (status_c1.data.slice_id >= FRAME_SLICE_COUNT ||
                !status_c1.data.done || status_c1.data.error != 0)
                frame_error <= status_c1.data.error != 0 ? status_c1.data.error : 8'd2;
            else
                frame_completed[status_c1.data.slice_id] <= 1'b1;
        end

        if (frame_state == FRAME_COLLECT && frame_all_ready) begin
            frame_state <= FRAME_HEADER;
            frame_out_band <= 0;
            frame_out_x <= 0;
            frame_out_y <= 0;
            frame_out_slice <= 0;
            frame_out_offset <= 0;
            frame_status_pending <= 1'b0;
            for (int slice = 0; slice < FRAME_SLICE_COUNT; ++slice)
                frame_read_offsets[slice] <= 0;
        end else if (frame_state == FRAME_HEADER && dsc_out.vld && dsc_out.rdy) begin
            if (frame_out_offset + frame_out_beat_bytes == FRAME_HEADER_BYTES) begin
                frame_state <= FRAME_PAYLOAD;
                frame_out_offset <= 0;
            end else begin
                frame_out_offset <= frame_out_offset + frame_out_beat_bytes;
            end
        end else if (frame_state == FRAME_PAYLOAD) begin
            if (frame_out_total_bytes == 0)
                frame_advance_chunk();
            else if (dsc_out.vld && dsc_out.rdy) begin
                if (frame_out_offset + frame_out_beat_bytes == frame_out_total_bytes)
                    frame_advance_chunk();
                else
                    frame_out_offset <= frame_out_offset + frame_out_beat_bytes;
            end
        end
    end
end
