// Stream one row at a time into each horizontal pair. With interleaved
// workers, multiple slots overlap the next rows with encoding the current band.
// Each slot has one owner, independent of the engine consuming other rows.
localparam int WORKERS = `DSCE_BAND_WORKERS;
`ifdef DSCE_ROW_PREFETCH
localparam int ROWS = WORKERS == 1 ? 1 : 5;
`else
localparam int ROWS = WORKERS == 1 ? 1 : 4;
`endif
localparam int SLOT_BITS = WORKERS > 1 ? $clog2(WORKERS) : 1;
typedef logic [SLOT_BITS-1:0] slot_t;
function automatic slot_t successor(input slot_t slot);
    return slot == slot_t'(WORKERS-1) ? '0 : slot+1'b1;
endfunction
slot_t producer, consumer;
logic [10:0] wr_x, wr_y;
wire [WORKERS-1:0] writable, readable, drained, failed, read_active;
wire [63:0] band_word [0:WORKERS-1];
wire [2:0] active_pairs = {columns>4,columns>2,1'b1};
wire configure = rst_n && config_vld && config_rdy;
wire running = state == HEADER || state == LOAD || state == DRAIN || state == ENCODE;
wire [1:0] wr_pair = wr_x < 640 ? 0 : wr_x < 1280 ? 1 : 2;
wire [9:0] wr_col = 10'(wr_x - 11'(wr_pair)*11'd640);
wire end_row = 16'(wr_x)+1 == width;
wire end_frame = 16'(wr_y)+1 == height;
wire retire = state == ENCODE && drained[consumer];
wire [63:0] drain_word = band_word[consumer];
assign pixel_rdy = running && 16'(wr_y)<height && writable[producer];
wire push = rst_n && pixel_vld && pixel_rdy;
always_ff @(posedge clk) begin
    if (!rst_n || configure) begin
        producer <= 0;
        consumer <= 0;
        wr_x <= 0;
        wr_y <= 0;
    end else begin
        if (push) begin
            if (end_row) begin
                wr_x <= 0;
                wr_y <= wr_y + 1'b1;
                if (wr_y[2:0]==7) producer <= successor(producer);
            end else wr_x <= wr_x + 1'b1;
        end
        if (retire) consumer <= successor(consumer);
    end
end

`ifdef DSCE_INPUT_POOL
`include "../user/runtime_pool.svh"
`endif
for (genvar s=0; s<WORKERS; ++s) begin : workers
    wire [2:0] finished, errors, space, available, fetching;
    wire [63:0] words_out [0:2];
    wire selected = producer == slot_t'(s);
    wire release_worker = retire && consumer==slot_t'(s);
    assign writable[s] = space[wr_pair];
    assign readable[s] = available[col[2:1]];
    assign drained[s] = &finished;
    assign failed[s] = |errors;
    assign band_word[s] = words_out[col[2:1]];
    assign read_active[s] = |fetching;

    for (genvar p=0; p<3; ++p) begin : stripes
        logic [9:0] pos, words;
        logic [2:0] y;
        logic [1:0] part;
        logic [4:0] skip;
        logic feeding, done, error_flag, padding, buffered;
        logic in_ready, out_valid, complete;
        chunk_st beat;
        status_st completion;
        pixel_sample_st sample;
        wire active = active_pairs[p];
        wire run = running && active && !done;
        wire input_valid = run && feeding && (buffered || padding);
        wire advance = input_valid && in_ready;
        wire consumed = advance && part==2;
        wire row_end = consumed && pos==639;
        wire store = push && selected && wr_pair==p;
        wire [15:0] stripe_width = width - 16'(p*640);
        wire [9:0] next_col = buffered ? pos+1'b1 : pos;
        wire [9:0] clipped = 16'(next_col)<stripe_width ? next_col : 10'(stripe_width-1);
`ifdef DSCE_INPUT_POOL
        assign pool_y[s][p] = y;
        assign pool_col[s][p] = clipped;
        assign pool_release[s][p] = row_end && !padding;
        wire [23:0] pixel = pool_pixel[s][p];
        wire fetch = run && feeding && !padding && pool_ready[s][p] &&
                     (!buffered || (consumed && pos!=639));
        assign pool_request[s][p] = fetch;
        assign space[p] = pool_space[p];
        wire is_last = pool_last[s][p];
`else
        localparam int INDEX_BITS = ROWS == 1 ? 1 : $clog2(ROWS);
        // A band always starts at slot zero. Each slot is reused
        // at most once before the next band in a multi-worker setup.
        function automatic logic [INDEX_BITS-1:0] slot_for(input logic [2:0] line);
            if (ROWS==1) return '0;
            if (int'(line) >= ROWS) return INDEX_BITS'(int'(line)-ROWS);
            return INDEX_BITS'(line);
        endfunction
        wire [INDEX_BITS-1:0] write_slot = slot_for(wr_y[2:0]);
        wire [INDEX_BITS-1:0] read_slot = slot_for(y);
        logic [ROWS-1:0] full, final_row;
        wire [23:0] q [0:ROWS-1];
        wire [23:0] pixel = q[read_slot];
        wire fetch = run && feeding && !padding && full[read_slot] &&
                     (!buffered || (consumed && pos!=639));
        assign space[p] = !full[write_slot];

        for (genvar b=0; b<ROWS; ++b) begin : banks
            wire wr = store && write_slot==b;
            wire rd = fetch && read_slot==b;
            wire [9:0] addr = wr ? wr_col : clipped;
`ifdef DSCE_R6
            dsce_row_1rw #(.DEPTH(640)) memory(.clk,.wr,.rd,.addr,.din(pixel_sample),.q(q[b]));
`else
            logic [23:0] source [0:639];
            logic [23:0] data;
            always_ff @(posedge clk) begin
                if (wr) source[addr] <= pixel_sample;
                else if (rd) data <= source[addr];
            end
            assign q[b] = data;
`endif
            always_ff @(posedge clk) begin
                if (!rst_n || configure) begin
                    full[b] <= 0;
                    final_row[b] <= 0;
                end else if (wr && (end_row || wr_col==639)) begin
                    full[b] <= 1;
                    final_row[b] <= end_frame;
                end else if (row_end && !padding && read_slot==b) full[b] <= 0;
            end
`ifdef DSCE_INPUT_PROBE
            always_ff @(posedge clk) if (rst_n) begin
                if (wr) assert (!full[b] && !rd && addr < 640);
                if (rd) assert (full[b] && addr < 640);
            end
`endif
        end
        wire is_last = final_row[read_slot];
`endif
        assign fetching[p] = fetch;
        assign finished[p] = !active || done;
        assign errors[p] = error_flag;
        always_comb begin
            sample = '0;
            case (part)
                0: sample.sample = 16'(pixel[23:16]);
                1: sample.sample = 16'(pixel[15:8]);
                default: sample.sample = 16'(pixel[7:0]);
            endcase
            if (padding) sample.sample = 16'd128;
        end

        // The pair already emits two 40-word chunks per row. Forward
        // directly, holding off other pairs, and discard only private
        // headers and the padded right slice of an odd final pair.
        wire hidden = skip!=0 || (columns==3'(p*2+1) && beat.x[0]);
        wire chosen = consumer==slot_t'(s) && col[2:1]==p;
        wire out_ready = hidden || (state==DRAIN && chosen && dsc_rdy);
        assign available[p] = run && out_valid && !hidden;
        assign words_out[p] = beat.data;
        dsce_frame_synth_top engine(
            .clk, .rst_n(rst_n && run),
            .pixel_in_vld(input_valid), .pixel_in_data(sample), .pixel_in_rdy(in_ready),
            .config_write_vld(1'b0), .config_write_data('0), .config_write_rdy(),
            .dsc_out_vld(out_valid), .dsc_out_rdy(out_ready), .dsc_out_data(beat),
            .frame_status_vld(complete), .frame_status_rdy(1'b1), .frame_status_data(completion),
            .slice_status_c0_vld(), .slice_status_c0_data(), .slice_status_c0_rdy(1'b1),
            .slice_status_c1_vld(), .slice_status_c1_data(), .slice_status_c1_rdy(1'b1));
        always_ff @(posedge clk) begin
            if (!rst_n || configure || release_worker) begin
                pos <= 0;
                y <= 0;
                part <= 0;
                feeding <= 1;
                done <= 0;
                error_flag <= 0;
                skip <= 17;
                words <= 0;
                padding <= 0;
                buffered <= 0;
            end else if (run) begin
                if (fetch) buffered <= 1;
                if (advance) begin
                    if (part != 2) part <= part + 1'b1;
                    else begin
                        part <= 0;
                        if (!row_end) pos <= pos+1'b1;
                        else begin
                            pos <= 0;
                            buffered <= 0;
                            if (is_last) padding <= 1;
                            if (y==7) feeding <= 0;
                            else y <= y+1'b1;
                        end
                    end
                end
                if (out_valid && out_ready) begin
                    if (skip!=0) skip <= skip-1'b1;
                    else words <= words+1'b1;
                end
                if (complete) begin
                    done <= 1;
                    error_flag <= completion.error!=0 || completion.done==0 || words!=640 || feeding;
                end
            end
        end
`ifdef DSCE_INPUT_PROBE
        always_ff @(posedge clk) if (rst_n && run && out_valid && out_ready && !hidden)
            assert (beat.x[0]==col[0] && beat.y==16'(row) && words%40==10'(word_x));
`endif
    end
end
`ifdef DSCE_INPUT_PROBE
int simultaneous;
always_ff @(posedge clk) begin
    if (!rst_n || configure) simultaneous <= 0;
    else begin
        if (push && |read_active) simultaneous <= simultaneous + 1;
        if (status_vld && status_rdy && !status_error)
            $display("RGB24 %0dx%0d simultaneous_reads_writes=%0d",width,height,simultaneous);
    end
end
`endif
