// Assign successive 8-line bands to workers in raster order. Each worker
// owns three 640-pixel stripes. A slow stripe cannot stall another's input,
// and a completed band remains private until its turn on the output.
localparam int WORKERS = `DSCE_BAND_WORKERS;
localparam int SLOT_BITS = WORKERS > 1 ? $clog2(WORKERS) : 1;
typedef logic [SLOT_BITS-1:0] slot_t;
function automatic slot_t successor(input slot_t slot);
    return slot == slot_t'(WORKERS-1) ? '0 : slot+1'b1;
endfunction
slot_t producer, consumer;
logic [10:0] wr_x, wr_y;
wire [WORKERS-1:0] writable, readable, failed;
wire [63:0] band_word [0:WORKERS-1];
wire [2:0] active_pairs = {columns>4,columns>2,1'b1};
wire configure = config_vld && config_rdy;
wire running = state == HEADER || state == LOAD || state == DRAIN;
assign pixel_rdy = rst_n && running && 16'(wr_y)<height && writable[producer];
wire push = pixel_vld && pixel_rdy;
wire end_row = 16'(wr_x)+1 == width;
wire publish = push && end_row && (wr_y[2:0]==7 || 16'(wr_y)+1 == height);
wire release_band = state == DRAIN && dsc_rdy && word_x == 39 && col+1 == columns && row==7;
wire [9:0] output_addr = 10'(row)*80 + 10'(col[0])*40 + 10'(word_x);
wire [63:0] drain_word = band_word[consumer];
wire [1:0] wr_pair = wr_x < 640 ? 0 : wr_x < 1280 ? 1 : 2;
wire [12:0] wr_addr = 13'(wr_y[2:0])*640 + 13'(wr_x) - 13'(wr_pair)*640;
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
            end else wr_x <= wr_x + 1'b1;
        end
        if (publish) producer <= successor(producer);
        if (release_band) consumer <= successor(consumer);
    end
end

wire [2:0] fetching [0:WORKERS-1];
wire [WORKERS-1:0] read_active;
for (genvar s=0; s<WORKERS; ++s) begin : workers
    typedef enum logic [1:0] {EMPTY, PREFETCH, COMPUTE, READY} phase_t;
    phase_t phase;
    logic write_bank, read_bank;
    logic [1:0] full;
    logic [2:0] last [0:1];
    wire [2:0] finished, errors;
    wire [63:0] payload_word [0:2];
    wire selected = producer == slot_t'(s);
    wire retire = release_band && consumer==slot_t'(s);
    assign writable[s] = !full[write_bank];
    assign readable[s] = phase == READY;
    assign failed[s] = |errors;
    assign band_word[s] = payload_word[col[2:1]];
    assign read_active[s] = |fetching[s];
    always_ff @(posedge clk) begin
        if (!rst_n || configure) begin
            phase <= EMPTY;
            write_bank <= 0;
            read_bank <= 0;
            full <= 0;
        end else begin
            if (publish && selected) begin
                full[write_bank] <= 1;
                last[write_bank] <= wr_y[2:0];
                write_bank <= !write_bank;
            end
            case (phase)
                EMPTY: if (full[read_bank] && running) phase <= PREFETCH;
                PREFETCH: phase <= COMPUTE;
                COMPUTE: if (&finished) begin
                    full[read_bank] <= 0;
                    read_bank <= !read_bank;
                    phase <= READY;
                end
                READY: if (retire) phase <= EMPTY;
            endcase
        end
    end

    for (genvar p=0; p<3; ++p) begin : stripes
        logic [9:0] pos, words;
        logic [2:0] y;
        logic [1:0] part;
        logic [4:0] skip;
        logic feeding, done, error_flag;
        logic in_ready, out_valid, complete;
        chunk_st beat;
        status_st completion;
        pixel_sample_st sample;
        wire active = active_pairs[p];
        wire start = phase == PREFETCH && active;
        wire run = phase == COMPUTE && active && !done;
        wire advance = run && feeding && in_ready;
        wire row_end = pos == 639;
        wire fetch = start || (advance && part==2 && !(row_end && y==7));
        wire [2:0] next_y = start ? 0 : y + 3'(row_end);
        wire [9:0] next_x = start || row_end ? 0 : pos+1'b1;
        wire [15:0] stripe_width = width - 16'(p*640);
        wire [9:0] clipped = 16'(next_x)<stripe_width ? next_x : 10'(stripe_width-1);
        wire [12:0] addr = 13'(next_y)*640 + 13'(clipped);
        wire [23:0] held [0:1];
        wire [23:0] pixel = held[read_bank];
        assign fetching[s][p] = fetch;
        assign finished[p] = !active || done;
        assign errors[p] = error_flag;
        for (genvar b=0; b<2; ++b) begin : banks
            logic [23:0] source [0:5119];
            logic [23:0] data;
            always_ff @(posedge clk) begin
                if (push && selected && write_bank==b && wr_pair==p) source[wr_addr] <= pixel_sample;
                else if (fetch && read_bank==b) data <= source[addr];
            end
            assign held[b] = data;
        end
        always_comb begin
            sample = '0;
            case (part)
                0: sample.sample = 16'(pixel[23:16]);
                1: sample.sample = 16'(pixel[15:8]);
                default: sample.sample = 16'(pixel[7:0]);
            endcase
            if (y > last[read_bank]) sample.sample = 16'd128;
        end
        dsce_frame_synth_top engine(
            .clk, .rst_n(rst_n && run),
            .pixel_in_vld(feeding && run), .pixel_in_data(sample), .pixel_in_rdy(in_ready),
            .config_write_vld(1'b0), .config_write_data('0), .config_write_rdy(),
            .dsc_out_vld(out_valid), .dsc_out_rdy(1'b1), .dsc_out_data(beat),
            .frame_status_vld(complete), .frame_status_rdy(1'b1), .frame_status_data(completion),
            .slice_status_c0_vld(), .slice_status_c0_data(), .slice_status_c0_rdy(1'b1),
            .slice_status_c1_vld(), .slice_status_c1_data(), .slice_status_c1_rdy(1'b1));

        // One writer per payload bank. Ignore the internal file header.
        // The output counter visits only real columns, dropping odd padding.
        logic [63:0] payload [0:639];
        wire [9:0] dest = 10'(beat.y[2:0])*80 + 10'(beat.x[0])*40 + 10'(words%40);
        assign payload_word[p] = payload[output_addr];
        always_ff @(posedge clk) begin
            if (!rst_n || configure || phase == PREFETCH) begin
                pos <= 0;
                y <= 0;
                part <= 0;
                feeding <= 1;
                done <= 0;
                error_flag <= 0;
                skip <= 17;
                words <= 0;
            end else if (run) begin
                if (advance) begin
                    if (part != 2) part <= part + 1'b1;
                    else begin
                        part <= 0;
                        if (!row_end) pos <= pos+1'b1;
                        else begin
                            pos <= 0;
                            if (y==7) feeding <= 0;
                            else y <= y+1'b1;
                        end
                    end
                end
                if (out_valid) begin
                    if (skip!=0) skip <= skip-1'b1;
                    else begin
                        payload[dest] <= beat.data;
                        words <= words+1'b1;
                    end
                end
                if (complete) begin
                    done <= 1;
                    error_flag <= completion.error!=0 || completion.done==0 || words!=640 || feeding;
                end
            end
        end
`ifdef DSCE_INPUT_PROBE
        always_ff @(posedge clk) if (rst_n && fetch) begin
            assert (addr < 5120 && full[read_bank]);
            if (push && selected) assert (read_bank!=write_bank);
        end
`endif
    end
end
`ifdef DSCE_INPUT_PROBE
int simultaneous;
always_ff @(posedge clk) begin
    if (!rst_n || configure) simultaneous <= 0;
    else begin
        if (push) assert (wr_addr < 5120);
        if (push && |read_active) simultaneous <= simultaneous + 1;
        if (state==DRAIN) assert (readable[consumer] && output_addr<640);
        if (status_vld && status_rdy && !status_error)
            $display("RGB24 %0dx%0d simultaneous_reads_writes=%0d",width,height,simultaneous);
    end
end
`endif
