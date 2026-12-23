// Producer and consumer own opposite banks during overlap. Publish a
// complete band only, including a short final band. Release after all
// horizontal slice pairs have consumed it.
logic [1:0] full;
logic wr_bank, rd_bank;
logic [10:0] wr_x, wr_y;
wire accept_pixel = pixel_vld && pixel_rdy;
wire [13:0] wr_addr = 14'(wr_y[2:0])*1920 + 14'(wr_x);
assign pixel_rdy = rst_n && state != IDLE && state != DONE &&
                   16'(wr_y) < height && !full[wr_bank];
always_ff @(posedge clk) begin
    if (!rst_n || (config_vld && config_rdy)) begin
        full <= 0;
        wr_bank <= 0;
        rd_bank <= 0;
        wr_x <= 0;
        wr_y <= 0;
    end else begin
        if (accept_pixel) begin
            if (16'(wr_x)+1 == width) begin
                wr_x <= 0;
                wr_y <= wr_y + 1'b1;
                if (wr_y[2:0] == 7 || 16'(wr_y)+1 == height) begin
                    full[wr_bank] <= 1;
                    wr_bank <= !wr_bank;
                end
            end else wr_x <= wr_x + 1'b1;
        end
        if (state == ENCODE && complete && end_pair) begin
            full[rd_bank] <= 0;
            rd_bank <= !rd_bank;
        end
    end
end

// Prefetch on START or an accepted blue byte. A blocked engine never
// changes the registered RGB word. Repeat the right edge for padding.
wire row_end = x == 639;
wire [2:0] fetch_row = state == START ? 0 : row + 3'(row_end);
wire [15:0] fetch_x = 16'(pair_idx)*640 +
                      ((state == START || row_end) ? 16'd0 : 16'(x)+16'd1);
wire [15:0] clipped_x = fetch_x < width ? fetch_x : width-1;
wire [13:0] fetch_addr = 14'(fetch_row)*1920 + clipped_x[13:0];
wire fetch = state == START || (state == ENCODE && feeding && in_ready &&
                               component == 2 && !(row_end && row == 7));
wire [23:0] bank_out [0:1];
for (genvar b=0; b<2; ++b) begin : bands
    logic [23:0] source [0:15359];
    logic [23:0] held;
    always_ff @(posedge clk) begin
        if (accept_pixel && wr_bank == b) source[wr_addr] <= pixel_sample;
        else if (fetch && rd_bank == b) held <= source[fetch_addr];
    end
    assign bank_out[b] = held;
end
always_comb begin
    sample = '0;
    case (component)
        0: sample.sample = 16'(bank_out[rd_bank][23:16]);
        1: sample.sample = 16'(bank_out[rd_bank][15:8]);
        default: sample.sample = 16'(bank_out[rd_bank][7:0]);
    endcase
    if (band_y + 16'(row) >= height) sample.sample = 16'd128;
end

`ifdef DSCE_INPUT_PROBE
int simultaneous;
always_ff @(posedge clk) begin
    if (!rst_n || (config_rdy && config_vld)) simultaneous <= 0;
    else begin
        if (fetch) assert (full[rd_bank] && fetch_addr < 15360);
        if (accept_pixel) assert (wr_addr < 15360);
        if (accept_pixel && fetch) begin
            assert (wr_bank != rd_bank);
            simultaneous <= simultaneous + 1;
        end
        if (status_vld && status_rdy && !status_error)
            $display("RGB24 %0dx%0d simultaneous_reads_writes=%0d",width,height,simultaneous);
    end
end
`endif
