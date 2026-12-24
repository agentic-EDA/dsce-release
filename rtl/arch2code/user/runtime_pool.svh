// Separate row pools for the three horizontal stripes. Each bank holds one
// complete stripe row. A (worker, line) tag is unique while live, including
// when the producer comes round to the next band before draining this one.
localparam int POOL = `DSCE_INPUT_POOL;
if (POOL < 1 || POOL > 20) $error("Input pool depth must be 1..20");
wire [2:0] pool_space;
wire [2:0] pool_request [0:WORKERS-1], pool_release [0:WORKERS-1];
wire [2:0] pool_ready [0:WORKERS-1], pool_last [0:WORKERS-1];
wire [2:0] pool_y [0:WORKERS-1][0:2];
wire [9:0] pool_col [0:WORKERS-1][0:2];
wire [23:0] pool_pixel [0:WORKERS-1][0:2];

for (genvar p=0; p<3; ++p) begin : pools
    logic [POOL-1:0] valid, last, reserved;
    // Each comparator has local flops for its own tag. Keep the packed
    // fields static so synthesis never builds a multiport metadata RAM.
    logic [POOL-1:0][SLOT_BITS-1:0] owner;
    logic [POOL-1:0][2:0] line;
    wire [POOL-1:0] occupied_tag, rd, wr, pop;
    wire [23:0] q [0:POOL-1];
    wire [POOL-1:0] free_bank = ~valid;
    wire [POOL-1:0] choice = wr_col == 0 ? free_bank & (~free_bank + 1'b1) : reserved;
    wire writing = push && wr_pair == p;
    wire commit_row = end_row || wr_col == 639;
    // The raster source cannot switch stripes partway through a row.
    // Once chosen, retain the same bank across all pixel-valid gaps.
    assign pool_space[p] = wr_col != 0 || ((|free_bank) && !(|occupied_tag));
    always_ff @(posedge clk)
        if (writing && wr_col == 0) reserved <= choice;

    for (genvar b=0; b<POOL; ++b) begin : banks
        wire [9:0] addr = wr[b] ? wr_col : pool_col[owner[b]][p];
        assign occupied_tag[b] = valid[b] && owner[b] == producer && line[b] == wr_y[2:0];
        assign wr[b] = writing && choice[b];
        wire targeted = valid[b] && pool_y[owner[b]][p] == line[b];
        assign rd[b] = targeted && pool_request[owner[b]][p];
        assign pop[b] = targeted && pool_release[owner[b]][p];
`ifdef DSCE_R6
        dsce_row_1rw #(.DEPTH(640)) memory(.clk,.wr(wr[b]),.rd(rd[b]),.addr,.din(pixel_sample),.q(q[b]));
`else
        logic [23:0] source [0:639];
        logic [23:0] data;
        always_ff @(posedge clk) begin
            if (wr[b]) source[addr] <= pixel_sample;
            else if (rd[b]) data <= source[addr];
        end
        assign q[b] = data;
`endif
        always_ff @(posedge clk) begin
            if (!rst_n || configure) valid[b] <= 0;
            else if (wr[b] && commit_row) begin
                valid[b] <= 1;
                owner[b] <= producer;
                line[b] <= wr_y[2:0];
                last[b] <= end_frame;
            end else if (pop[b]) valid[b] <= 0;
        end
`ifdef DSCE_INPUT_PROBE
        always_ff @(posedge clk) if (rst_n) begin
            if (wr[b]) assert (!valid[b] && !rd[b] && addr < 640);
            if (rd[b]) assert (valid[b] && !pop[b] && addr < 640);
        end
`endif
    end
    for (genvar s=0; s<WORKERS; ++s) begin : readers
        wire [POOL-1:0] hit;
        for (genvar b=0; b<POOL; ++b)
            assign hit[b] = valid[b] && owner[b] == slot_t'(s) && line[b] == pool_y[s][p];
        assign pool_ready[s][p] = |hit;
        assign pool_last[s][p] = |(hit & last);
        logic [23:0] pixel;
        always_comb begin
            pixel = 0;
            for (int b=0; b<POOL; ++b)
                pixel |= {24{hit[b]}} & q[b];
        end
        assign pool_pixel[s][p] = pixel;
`ifdef DSCE_INPUT_PROBE
        always_ff @(posedge clk) if (rst_n && !configure) begin
            assert ($onehot0(hit));
            if (pool_request[s][p] || pool_release[s][p]) assert ($onehot(hit));
        end
`endif
    end
`ifdef DSCE_INPUT_PROBE
    always_ff @(posedge clk) if (rst_n && writing)
        assert ($onehot(choice) && !(|occupied_tag));
`endif
end
