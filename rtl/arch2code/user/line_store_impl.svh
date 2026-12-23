`ifdef DSCE_ROW_HISTORY
`include "../user/line_store_rows.svh"
`else
// A line commit publishes all padded samples in one tick. Standalone
// addresses retain the entire ABI range. Only committed previous-line
// planes have data, and only within the padded line.
import dsce_case_config_pkg::*;

// Frame producers address one padded line. Preserve standalone ABI probes.
`ifdef DSCE_COMPACT_LINE_STORE
localparam int unsigned LS_CAPACITY = MODEL_INTERNAL_WIDTH + 15;
`else
localparam int unsigned LS_CAPACITY = 4111;
`endif
localparam int unsigned LS_PADDING_LEFT = 5;
localparam int unsigned LS_PADDING_RIGHT = 10;
localparam int unsigned LS_NUM_COMPONENTS = MODEL_NUM_COMPONENTS;
localparam logic [15:0] LS_CAPACITY_ADDR = 16'(LS_CAPACITY);
localparam logic [12:0] LS_LBUF_WIDTH = 13'(MODEL_INTERNAL_WIDTH + LS_PADDING_LEFT + LS_PADDING_RIGHT);
localparam logic [12:0] LS_LAST_SRC = 13'(MODEL_INTERNAL_WIDTH + LS_PADDING_LEFT - 1);

// A compact commit observes all samples at once. Use independent
// register lanes instead of describing a 99-read memory. The standalone
// ABI retains its larger sparse store. Negative writes are rejected.
`ifdef DSCE_BAND_STREAM
// Writes go to the page opposite the last published sample. Committing
// changes only the per-address page bits, including a same-edge write.
// Unwritten columns keep their old value through a partial line commit.
localparam int LS_WORDS = 4 * LS_CAPACITY;
localparam int LS_RAW_BITS = DSC_BITS_PER_COMPONENT == 16 ? 16 : DSC_BITS_PER_COMPONENT + 1;
`ifdef DSCE_VECTOR_PQR
// Separate declarations prevent a frontend from inferring 3 x (670*9).
logic [8:0] ls_y  [0:2*LS_CAPACITY-1];
logic [8:0] ls_co [0:2*LS_CAPACITY-1];
logic [8:0] ls_cg [0:2*LS_CAPACITY-1];
if (LS_RAW_BITS != 9 || DSC_LINEBUF_DEPTH < 9 || LS_NUM_COMPONENTS != 3)
    initial $error("Vector store requires three planes and lossless 9-bit line storage");
`else
logic [LS_RAW_BITS-1:0] ls_pages [0:2*LS_WORDS-1];
`endif
logic [LS_WORDS-1:0] ls_live, ls_published, ls_snapshot_valid;
`elsif DSCE_COMPACT_LINE_STORE
logic [4*LS_CAPACITY-1:0][30:0] curr_mem;
`else
logic [30:0] curr_mem [0:4*LS_CAPACITY-1];
`endif
// A committed sample is clamped to LINEBUF_DEPTH then shifted back by
// max(component_depth - LINEBUF_DEPTH, 0). Current writes retain their ABI.
function automatic int ls_prev_bits();
    int bits;
    bits = DSC_LINEBUF_DEPTH;
    for (int c = 0; c < LS_NUM_COMPONENTS; ++c)
        if (MODEL_CPNT_DEPTH[c] > bits) bits = MODEL_CPNT_DEPTH[c];
    return bits;
endfunction
localparam int LS_PREV_BITS = ls_prev_bits();
// Edge padding repeats existing samples. Clamp on read, so only the
// visible columns have to be committed to previous-line storage.
typedef logic [MODEL_INTERNAL_WIDTH-1:0][LS_PREV_BITS-1:0] ls_row_t;
wire ls_row_t prev_mem [0:3];
function automatic int ls_visible_column(input int address);
    if (address < LS_PADDING_LEFT) return 0;
    if (address > LS_LAST_SRC) return MODEL_INTERNAL_WIDTH - 1;
    return address - LS_PADDING_LEFT;
endfunction
logic [4*LS_CAPACITY-1:0] curr_valid;
logic [3:0] prev_valid;

logic pqr_pending, ich_pending, bp_pending;
line_read_resp_st pqr_response, ich_response, bp_response;
logic response_pending;
module_response_st command_response;
module_response_st init_response;
module_response_st commit_response_comb;

`ifdef DSCE_BAND_STREAM
wire ls_write_legal = write.vld && write.rdy && write.data.component < 4 &&
                      write.data.address < LS_CAPACITY_ADDR && !write.data.sample[31];
wire [31:0] ls_wr = int'(write.data.component) * LS_CAPACITY + int'(write.data.address);
`ifdef DSCE_VECTOR_PQR
wire [31:0] ls_page_wr = 2*int'(write.data.address) + int'(!ls_published[ls_wr]);
`endif
logic [1:0] ls_commit_dst [0:3];
always_comb begin
    for (int c = 0; c < 4; c++) ls_commit_dst[c] = 2'(c);
    commit_response_comb = '0;
    commit_response_comb.slice_id = cmd.data.slice_id;
    commit_response_comb.group_id = cmd.data.group_id;
    commit_response_comb.opcode = cmd.data.opcode;
    commit_response_comb.value0 = LS_NUM_COMPONENTS * int'(LS_LBUF_WIDTH);
end
always_ff @(posedge clk) begin
    if (!rst_n || (cmd.vld && cmd.rdy && cmd.data.opcode == 1)) begin
        ls_published <= '0;
        ls_live <= '0;
        ls_snapshot_valid <= '0;
    end else begin
        if (ls_write_legal) begin
`ifdef DSCE_VECTOR_PQR
            case (write.data.component)
                0: ls_y[ls_page_wr]  <= write.data.sample[8:0];
                1: ls_co[ls_page_wr] <= write.data.sample[8:0];
                2: ls_cg[ls_page_wr] <= write.data.sample[8:0];
                default: ;
            endcase
`else
            ls_pages[2*ls_wr + int'(!ls_published[ls_wr])] <= LS_RAW_BITS'(write.data.sample);
`endif
`ifdef VERILATOR
            assert (32'(LS_RAW_BITS'(write.data.sample)) == write.data.sample);
`endif
            ls_live[ls_wr] <= !ls_published[ls_wr];
        end
        if (cmd.vld && cmd.rdy && cmd.data.opcode == 2) begin
            ls_published <= ls_live;
            ls_snapshot_valid <= curr_valid;
            if (ls_write_legal) begin
                ls_published[ls_wr] <= !ls_published[ls_wr];
                ls_snapshot_valid[ls_wr] <= 1'b1;
            end
        end
    end
end
`ifndef DSCE_VECTOR_PQR
function automatic logic [31:0] ls_current(input int key);
    return 32'(ls_pages[2*key + int'(ls_live[key])]);
endfunction
function automatic logic [31:0] ls_previous(input int c, col);
    int key, shift;
    logic [31:0] raw, rounded;
    key = c * LS_CAPACITY + LS_PADDING_LEFT + col;
    raw = ls_snapshot_valid[key] ? 32'(ls_pages[2*key + int'(ls_published[key])]) :
          32'd1 << (MODEL_CPNT_DEPTH[c] - 1);
    shift = MODEL_CPNT_DEPTH[c] > DSC_LINEBUF_DEPTH ? MODEL_CPNT_DEPTH[c] - DSC_LINEBUF_DEPTH : 0;
    rounded = (raw + (shift == 0 ? 0 : 32'd1 << (shift-1))) >> shift;
    if (rounded >= (32'd1 << DSC_LINEBUF_DEPTH)) rounded = (32'd1 << DSC_LINEBUF_DEPTH) - 1;
    return rounded << shift;
endfunction
`endif
`else
integer ls_c, ls_i, ls_shift;
logic [31:0] ls_scaled, ls_round, ls_limit;
integer ls_wval;

// One-tick emulation of subc_line_store_commit_line(), as Chronon's handle()
// executes it: round/clamp every component entry, publish the response, and
// commit prev_mem/prev_valid in the same accepting tick.  The commit source
// index covers the real sample window (reads of padding replicate the edge
// sample), and a LineWrite accepted on the same tick is already visible to
// the commit, matching Chronon's write.tryReceive() ordering.
ls_row_t ls_commit_store [0:3];
logic [1:0] ls_commit_dst [0:3];
integer ls_commit_writes;
integer ls_commit_src;
logic ls_write_legal;

always_comb begin
    ls_shift = 0;
    ls_round = 32'd0;
    ls_limit = 32'd0;
    ls_commit_src = 0;
    ls_wval = 0;
    ls_scaled = 32'd0;
    commit_response_comb = '0;
    ls_write_legal = write.vld && write.rdy &&
                     (write.data.component < 4) &&
                     (write.data.address < LS_CAPACITY_ADDR) &&
                     !write.data.sample[31];
    ls_commit_writes = 0;
    for (ls_c = 0; ls_c < 4; ++ls_c) begin
        ls_commit_dst[ls_c] = 2'(ls_c);
        for (ls_i = 0; ls_i < MODEL_INTERNAL_WIDTH; ++ls_i)
            ls_commit_store[ls_c][ls_i] = '0;
    end
    if (cmd.vld && cmd.rdy && (cmd.data.opcode == 8'd2)) begin
        for (ls_c = 0; ls_c < LS_NUM_COMPONENTS; ++ls_c) begin
            ls_shift = MODEL_CPNT_DEPTH[ls_c] - DSC_LINEBUF_DEPTH;
            if (ls_shift < 0) ls_shift = 0;
            ls_round = ls_shift == 0 ? 32'd0 : (32'd1 << (ls_shift - 1));
            ls_limit = (32'd1 << DSC_LINEBUF_DEPTH) - 1;
            if ((DSC_NATIVE_420 != 0) && (ls_c == LS_NUM_COMPONENTS - 1))
                ls_commit_dst[ls_c] = 2'(ls_c + cmd.data.arg0[0]);
            else
                ls_commit_dst[ls_c] = 2'(ls_c);
            // The response counts logical writes including both padded edges.
            ls_commit_writes = ls_commit_writes + int'(LS_LBUF_WIDTH);
            for (ls_i = 0; ls_i < MODEL_INTERNAL_WIDTH; ++ls_i) begin
                ls_commit_src = ls_i + LS_PADDING_LEFT;
                ls_wval = curr_valid[ls_c*LS_CAPACITY + ls_commit_src] ?
                          int'({1'b0,curr_mem[ls_c*LS_CAPACITY + ls_commit_src]}) :
                          (1 << (MODEL_CPNT_DEPTH[ls_c] - 1));
                if (ls_write_legal && (write.data.component == ls_c) &&
                    (write.data.address == ls_commit_src))
                    ls_wval = $signed(write.data.sample);
                ls_scaled = (ls_wval + ls_round) >> ls_shift;
                if ($signed(ls_scaled) > $signed(ls_limit)) ls_scaled = ls_limit;
                ls_commit_store[ls_c][ls_i] = LS_PREV_BITS'(ls_scaled << ls_shift);
            end
        end
    end
    commit_response_comb = '0;
    commit_response_comb.slice_id = cmd.data.slice_id;
    commit_response_comb.group_id = cmd.data.group_id;
    commit_response_comb.opcode = cmd.data.opcode;
    commit_response_comb.value0 = ls_commit_writes;
    // The diagnostic checksum is computed only by the sub-C differential driver.
end

// Commit eight visible columns per bank in parallel. The final bank
// has exactly the remaining columns, including for partial slice widths.
localparam int LS_LANES = 8;
for (genvar b = 0; b < MODEL_INTERNAL_WIDTH; b += LS_LANES) begin : prev_bank
    localparam int N = MODEL_INTERNAL_WIDTH-b < LS_LANES ? MODEL_INTERNAL_WIDTH-b : LS_LANES;
    logic [N-1:0][LS_PREV_BITS-1:0] samples [0:3];
    always_ff @(posedge clk)
        if (rst_n && cmd.vld && cmd.rdy && cmd.data.opcode == 8'd2)
            for (int c = 0; c < LS_NUM_COMPONENTS; ++c)
                samples[ls_commit_dst[c]] <= ls_commit_store[c][b +: N];
    for (genvar c = 0; c < 4; ++c) begin : component
        assign prev_mem[c][b +: N] = samples[c];
    end
end

function automatic logic [31:0] ls_current(input int key);
    return {1'b0, curr_mem[key]};
endfunction
function automatic logic [31:0] ls_previous(input int c, col);
    return 32'(prev_mem[c][col]);
endfunction
`endif

integer init_cpnt;

`ifdef DSCE_VECTOR_PQR
// Address the selected page once per client. At 8/9/9 bits and line
// depth 9, the scalar previous-line rounding and saturation are identities.
function automatic logic [8:0] ls_plane(input line_read_req_st req, input int c);
    int addr, key, page_addr;
    logic [8:0] value;
    logic prev;
    if (c >= 3 || req.address >= LS_CAPACITY_ADDR) return 0;
    prev = req.tag[0];
    addr = prev ? LS_PADDING_LEFT + ls_visible_column(int'(req.address)) : int'(req.address);
    key = c*LS_CAPACITY + addr;
    page_addr = 2*addr + (prev ? int'(ls_published[key]) : int'(ls_live[key]));
    case (c)
        0: value = ls_y[page_addr];
        1: value = ls_co[page_addr];
        default: value = ls_cg[page_addr];
    endcase
    if (prev && !prev_valid[c]) return 9'd1 << (MODEL_CPNT_DEPTH[3]-1);
    if (!prev && ls_write_legal && int'(write.data.component)==c && req.address==write.data.address)
        return write.data.sample[8:0];
    if (!(prev ? ls_snapshot_valid[key] : curr_valid[key]))
        return 9'd1 << (MODEL_CPNT_DEPTH[c]-1);
    return value;
endfunction
// The row-end predictor and ICH share the second read port. If both
// request a sample, hold the BP command until the ICH request clears.
wire line_read_req_st aux_req = req_ich.vld ? req_ich.data : req_bp.data;
wire [31:0] aux_sample = 32'(ls_plane(aux_req, int'(aux_req.component)));
`else
// A reset valid bit denotes the C++ reset value without resetting the data RAM.
// LineStoreUnit's nested reset loop leaves every prev plane at component 3's
// midpoint; curr uses its own component depth.  Illegal reads return zero.
function automatic logic [31:0] ls_read_value(input line_read_req_st request);
    logic [31:0] value;
    logic write_legal;
    begin
        value = 32'd0;
        write_legal = write.vld && write.rdy && write.data.component < 4 &&
                      write.data.address < LS_CAPACITY_ADDR && !write.data.sample[31];
        if (request.component < 4 && request.address < LS_CAPACITY_ADDR) begin
            if (!request.tag[0]) begin
                if (curr_valid[request.component[1:0]*LS_CAPACITY + int'(request.address[12:0])])
                    value = ls_current(int'(request.component)*LS_CAPACITY + int'(request.address));
                else
                    value = 32'd1 << (MODEL_CPNT_DEPTH[request.component[1:0]] - 1);
            end else begin
                if (prev_valid[request.component[1:0]] && request.address < 16'(LS_LBUF_WIDTH))
                    value = ls_previous(int'(request.component), ls_visible_column(int'(request.address)));
                else
                    value = 32'd1 << (MODEL_CPNT_DEPTH[3] - 1);
            end
        end
        // Chronon orders write.tryReceive() before all three read services.
        if (write_legal && !request.tag[0] &&
            request.component == write.data.component &&
            request.address == write.data.address)
            value = write.data.sample;
        ls_read_value = value;
    end
endfunction
`endif

always_comb begin
    write.rdy = rst_n;
    req_pqr.rdy = !pqr_pending;
`ifdef DSCE_ICH_PIPE
    req_ich.rdy = !ich_pending || resp_ich.rdy;
`else
    req_ich.rdy = !ich_pending;
`endif
`ifdef DSCE_BP_PIPE
    req_bp.rdy = !bp_pending || resp_bp.rdy;
`else
    req_bp.rdy = !bp_pending;
`endif
`ifdef DSCE_VECTOR_PQR
    if (req_ich.vld) req_bp.rdy = 0;
`endif
    resp_pqr.vld = pqr_pending;
    resp_ich.vld = ich_pending;
    resp_bp.vld = bp_pending;
    resp_pqr.data = pqr_response;
    resp_ich.data = ich_response;
    resp_bp.data = bp_response;
    cmd.rdy = !response_pending;
    init_response = '0;
    init_response.slice_id = cmd.data.slice_id;
    init_response.group_id = cmd.data.group_id;
    init_response.opcode = cmd.data.opcode;
    resp.vld = response_pending ||
               (cmd.vld && cmd.rdy &&
                ((cmd.data.opcode == 8'd1) || (cmd.data.opcode == 8'd2)));
    resp.data = response_pending ? command_response :
                ((cmd.vld && cmd.rdy && (cmd.data.opcode == 8'd2)) ?
                 commit_response_comb : init_response);
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        pqr_pending <= 1'b0;
        ich_pending <= 1'b0;
        bp_pending <= 1'b0;
        response_pending <= 1'b0;
        pqr_response <= '0;
        ich_response <= '0;
        bp_response <= '0;
        command_response <= '0;
        for (int c = 0; c < 4; ++c) curr_valid[c*LS_CAPACITY +: LS_CAPACITY] <= '0;
        prev_valid <= '0;
    end else begin
        // 1. Current-line write.
        if (write.vld && write.rdy && write.data.component < 4 &&
            write.data.address < LS_CAPACITY_ADDR && !write.data.sample[31]) begin
`ifndef DSCE_BAND_STREAM
            curr_mem[write.data.component[1:0]*LS_CAPACITY + int'(write.data.address[12:0])] <= write.data.sample[30:0];
`endif
            curr_valid[write.data.component[1:0]*LS_CAPACITY + int'(write.data.address[12:0])] <= 1'b1;
        end

        // Independent one-entry slots. Pipelined clients may replace a
        // consumed response immediately. Other clients retain Chronon timing.
        if (pqr_pending) begin
            if (resp_pqr.rdy)
                pqr_pending <= 1'b0;
        end else if (req_pqr.vld && req_pqr.rdy) begin
            pqr_response <= '0;
            pqr_response.slice_id <= req_pqr.data.slice_id;
            pqr_response.tag <= req_pqr.data.tag;
`ifdef DSCE_VECTOR_PQR
            pqr_response.sample <= {5'd0, ls_plane(req_pqr.data,2), ls_plane(req_pqr.data,1), ls_plane(req_pqr.data,0)};
`else
            pqr_response.sample <= ls_read_value(req_pqr.data);
`endif
            pqr_pending <= 1'b1;
        end
`ifdef DSCE_ICH_PIPE
        // Retire and refill the response slot on the same edge.
        if (resp_ich.rdy) ich_pending <= 0;
        if (req_ich.vld && req_ich.rdy) begin
`else
        if (ich_pending) begin
            if (resp_ich.rdy)
                ich_pending <= 1'b0;
        end else if (req_ich.vld && req_ich.rdy) begin
`endif
            ich_response <= '0;
            ich_response.slice_id <= req_ich.data.slice_id;
            ich_response.tag <= req_ich.data.tag;
`ifdef DSCE_VECTOR_PQR
            ich_response.sample <= aux_sample;
`else
            ich_response.sample <= ls_read_value(req_ich.data);
`endif
            ich_pending <= 1'b1;
        end
`ifdef DSCE_BP_PIPE
        // Retire and refill the response slot on the same edge.
        if (resp_bp.rdy) bp_pending <= 0;
        if (req_bp.vld && req_bp.rdy) begin
`else
        if (bp_pending) begin
            if (resp_bp.rdy)
                bp_pending <= 1'b0;
        end else if (req_bp.vld && req_bp.rdy) begin
`endif
            bp_response <= '0;
            bp_response.slice_id <= req_bp.data.slice_id;
            bp_response.tag <= req_bp.data.tag;
`ifdef DSCE_VECTOR_PQR
            bp_response.sample <= aux_sample;
`else
            bp_response.sample <= ls_read_value(req_bp.data);
`endif
            bp_pending <= 1'b1;
        end

        // 3. Command handling.  opcode 2 commits the complete line in the
        // accepting tick, matching subc_line_store_commit_line().
        if (response_pending) begin
            if (resp.rdy)
                response_pending <= 1'b0;
        end else if (cmd.vld && cmd.rdy) begin
            command_response <= '0;
            command_response.slice_id <= cmd.data.slice_id;
            command_response.group_id <= cmd.data.group_id;
            command_response.opcode <= cmd.data.opcode;
            if (cmd.data.opcode == 1) begin
                // Slice initialization affects storage only; pending reads keep
                // their already captured responses, as in LineStoreUnit::reset.
                for (int c = 0; c < 4; ++c) curr_valid[c*LS_CAPACITY +: LS_CAPACITY] <= '0;
                prev_valid <= '0;
                response_pending <= !resp.rdy;
            end else if (cmd.data.opcode == 2) begin
                command_response <= commit_response_comb;
                for (init_cpnt = 0; init_cpnt < LS_NUM_COMPONENTS; ++init_cpnt) begin
                    prev_valid[ls_commit_dst[init_cpnt]] <= 1'b1;
                end
                response_pending <= !resp.rdy;
            end else begin
                command_response.status <= 8'd2;
                response_pending <= 1'b1;
            end
        end
    end
end

`ifdef DSCE_COMPACT_LINE_STORE
`ifdef VERILATOR
always @(posedge clk) if (rst_n) begin
    if (write.vld && write.rdy) assert (write.data.address < LS_CAPACITY_ADDR);
    if (req_bp.vld && req_bp.rdy) assert (req_bp.data.address < LS_CAPACITY_ADDR);
    if (req_ich.vld && req_ich.rdy) assert (req_ich.data.address < LS_CAPACITY_ADDR);
    if (req_pqr.vld && req_pqr.rdy) assert (req_pqr.data.address < LS_CAPACITY_ADDR);
end
`endif
`endif
`endif
