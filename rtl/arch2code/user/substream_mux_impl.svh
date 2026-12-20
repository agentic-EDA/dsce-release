// User-owned encoder balance FIFO, funnel shifter and post-mux implementation.
// All storage and loop bounds come from the generated case configuration.
//
// Cycle contract: the Chronon unit drains up to one syntax event per port,
// then handles one command in the same tick.  opcode 4 runs the complete
// ProcessGroupEnc (all SSPs, all mux word bytes, one SE per SSP) inside that
// tick and responds with the post-process post-mux position.  opcode 3 may
// also run ProcessGroupEnc when the group index crosses the reference
// threshold.  This RTL therefore evaluates the whole process combinationally
// on the accepting tick and commits the resulting pointers/data at the edge.
import dsce_case_config_pkg::*;

localparam int MUX_SSPS = dsce_case_config_pkg::MUX_NUM_SSPS;
localparam int MUX_CFG_WORD_SIZE = dsce_case_config_pkg::MUX_WORD_SIZE;
localparam int MUX_WORD_BYTES = MUX_CFG_WORD_SIZE/8;
localparam int MUX_MAX_SE_MACRO = dsce_case_config_pkg::MUX_MAX_SE_SIZE_MACRO;
localparam int MUX_BALANCE_BITS = 8*dsce_case_config_pkg::MUX_BALANCE_BYTES;
localparam int MUX_SHIFTER_BITS = 8*dsce_case_config_pkg::MUX_SHIFTER_BYTES;
localparam int MUX_SE_SIZE_BITS = 8*dsce_case_config_pkg::MUX_SE_SIZE_BYTES;
localparam int MUX_CFG_POSTMUX_BYTES = dsce_case_config_pkg::MUX_POSTMUX_BYTES;
localparam int MUX_POSTMUX_BITS = 8*MUX_CFG_POSTMUX_BYTES;
localparam int MUX_ROWS = dsce_case_config_pkg::SLICE_IO_SLICE_HEIGHT;
localparam int MUX_COLUMNS = (dsce_case_config_pkg::SLICE_GRID_PIC_WIDTH +
                              dsce_case_config_pkg::SLICE_GRID_SLICE_WIDTH-1) /
                             dsce_case_config_pkg::SLICE_GRID_SLICE_WIDTH;
localparam int MUX_MAX_FEED = MUX_SSPS*MUX_WORD_BYTES;
localparam logic [7:0] MUX_ERR_STATE = 8'hfb;

typedef enum logic [1:0] {
    MUX_IDLE, MUX_CHUNK, MUX_METADATA
} mux_state_t;
mux_state_t mux_state;

// Round the physical ring up to complete words. Fullness still limits
// accepted syntax to exactly MUX_BALANCE_BITS. Bit zero drains first.
// A whole number of pairs keeps consecutive words in opposite banks
// even when the ring wraps. The logical fullness limit is unchanged.
localparam int BAL_PAIRS = (MUX_BALANCE_BITS + 127) / 128;
localparam int BAL_WORDS = 2 * BAL_PAIRS;
localparam int BAL_RING = BAL_WORDS * 64;
wire [7:0] se_head[0:MUX_SSPS-1];
logic [63:0] balance_head[0:MUX_SSPS-1];
// Appends are always byte-aligned. The bit count marks the initialized
// prefix, so resetting it also invalidates bytes from the previous slice.
// Consecutive appends occupy distinct banks. Round the burst bound up
// to a power of two so the bank index is just the low address bits.
localparam int PM_SHIFT = $clog2(MUX_MAX_FEED < 8 ? 8 : MUX_MAX_FEED);
localparam int PM_BANKS = 1 << PM_SHIFT;
logic [PM_BANKS-1:0] pm_valid;
logic [PM_BANKS-1:0][7:0] pm_data;
wire [7:0] pm_read [0:PM_BANKS-1];
integer mux_balance_read_ptr[0:3];
integer mux_balance_write_ptr[0:3];
integer mux_balance_fullness[0:3];
integer mux_shifter_read_ptr[0:3];
integer mux_shifter_write_ptr[0:3];
integer mux_shifter_fullness[0:3];
integer mux_se_size_read_ptr[0:3];
integer mux_se_size_write_ptr[0:3];
integer mux_se_size_fullness[0:3];
integer mux_start_fullness[0:3];
integer mux_seen[0:3];
integer mux_expected[0:3];
integer mux_postmux_numbits;
logic signed [7:0] mux_error;
integer mux_se_size_warnings;
integer mux_shifter_underflows;
logic mux_group_open;

logic mux_response_pending;
module_response_st mux_response;
module_response_st mux_init_response;
module_response_st mux_resp_comb;

// Same-tick syntax intake view.  Chronon drains syntax0..syntax3 before it
// handles the command, so the effective FIFO state used by the process must
// include the events accepted on the command tick.
logic [127:0] mux_syn_vec[0:3];
integer mux_syn_len[0:3];
integer mux_syn_full[0:3];
logic mux_syn_overflow;
logic mux_ev_fit[0:3];
integer mux_seen_eff[0:3];
integer mux_expected_eff[0:3];
integer mux_bal_eff[0:3];
logic mux_grp_end_ok;

// Combinationally evaluated ProcessGroupEnc results, committed by the edge.
logic mux_p_group_end;
logic mux_p_process;
logic mux_p_run;
logic mux_p_pending;
integer mux_p_pm_bits;
logic mux_p_pm_write[0:MUX_MAX_FEED-1];
integer mux_p_pm_pos[0:MUX_MAX_FEED-1];
logic [7:0] mux_p_pm_byte[0:MUX_MAX_FEED-1];
logic mux_p_se_wr_valid[0:3];
integer mux_p_se_wr_pos[0:3];
logic [7:0] mux_p_se_wr_byte[0:3];
integer mux_p_bal_rd[0:3];
integer mux_p_bal_full[0:3];
integer mux_p_sh_rd[0:3];
integer mux_p_sh_wr[0:3];
integer mux_p_sh_full[0:3];
integer mux_p_se_rd[0:3];
integer mux_p_se_wr[0:3];
integer mux_p_se_full[0:3];
logic signed [7:0] mux_p_error;
logic signed [7:0] mux_p_group_status;

function automatic integer mux_ptr_add(input integer ptr, input integer count, input integer capacity);
    integer value;
    begin
        value = ptr+count;
        if (value >= capacity) value = value-capacity;
        return value;
    end
endfunction

// The frame connects entropy lane i exclusively to syntax i. Keep the
// standalone module's dynamic routing when that wiring is not guaranteed.
wire syntax_element_st mux_raw [0:3], mux_item [0:3];
assign mux_raw[0] = syntax0.data;
assign mux_raw[1] = syntax1.data;
assign mux_raw[2] = syntax2.data;
assign mux_raw[3] = syntax3.data;
wire [3:0] mux_valid = {syntax3.vld, syntax2.vld, syntax1.vld, syntax0.vld};
for (genvar port = 0; port < 4; ++port) begin : route
`ifdef DSCE_FIXED_SSP
    assign mux_item[port] = '{slice_id: mux_raw[port].slice_id, group_id: mux_raw[port].group_id,
                              ssp: 8'(port), data: mux_raw[port].data, nbits: mux_raw[port].nbits};
`ifdef VERILATOR
    always_ff @(posedge clk)
        if (rst_n && mux_valid[port] && mux_raw[port].ssp != 8'(port))
            $fatal(1, "unexpected syntax substream on port %0d", port);
`endif
`else
    assign mux_item[port] = mux_raw[port];
`endif
end

task automatic mux_intake(input integer port, input syntax_element_st item);
    integer s;
    logic [31:0] d;
    begin
        s = item.ssp[1:0];
        mux_ev_fit[port] = 1'b0;
        if (item.nbits == 8'hff) begin
            mux_expected_eff[s] = item.data;
        end else if (item.nbits <= 32) begin
            mux_seen_eff[s] = mux_seen_eff[s] + 1;
            if (s < MUX_SSPS) begin
                if (int'(item.nbits) <= MUX_BALANCE_BITS - mux_syn_full[s]) begin
                    d = item.data;
                    if (item.nbits < 32) d = d & ((32'd1 << item.nbits) - 1);
                    mux_syn_vec[s] = (mux_syn_vec[s] << item.nbits) | {{96{1'b0}}, d};
                    mux_syn_len[s] = mux_syn_len[s] + item.nbits;
                    mux_syn_full[s] = mux_syn_full[s] + item.nbits;
                    mux_ev_fit[port] = 1'b1;
                end else begin
                    mux_syn_overflow = 1'b1;
                end
            end
        end
    end
endtask

always_comb begin
    integer s;
    for (s = 0; s < 4; ++s) begin
        mux_seen_eff[s] = mux_seen[s];
        mux_expected_eff[s] = mux_expected[s];
        mux_syn_len[s] = 0;
        mux_syn_vec[s] = '0;

        mux_syn_full[s] = mux_balance_fullness[s];
        mux_ev_fit[s] = 1'b0;
    end
    mux_syn_overflow = 1'b0;
    // Synchronous reset already suppresses all commits. Keep its high
    // fanout off the path through syntax intake and ProcessGroupEnc.
    for (int port = 0; port < 4; ++port)
        if (mux_valid[port]) mux_intake(port, mux_item[port]);
    for (s = 0; s < 4; ++s) mux_bal_eff[s] = mux_syn_full[s];
end

always_comb begin
    integer s;
    mux_grp_end_ok = mux_group_open;
    for (s = 0; s < MUX_SSPS; ++s)
        if ((mux_expected_eff[s] < 0) || (mux_seen_eff[s] != mux_expected_eff[s]))
            mux_grp_end_ok = 1'b0;
end

// ---------------------------------------------------------------------------
// Single-tick ProcessGroupEnc model (faithful to subc_mux_process_group and
// the group_end threshold path).  Pointer/fullness scratch values are
// initialised from the registers plus same-tick syntax appends.
// ---------------------------------------------------------------------------
always_comb begin
    integer s, j, b, sz, off;
    integer bal_rd[0:3];
    integer bal_full[0:3];
    integer sh_rd[0:3];
    integer sh_wr[0:3];
    integer sh_full[0:3];
    integer se_rd[0:3];
    integer se_wr[0:3];
    integer se_full[0:3];
    logic [7:0] se_app_byte[0:3];
    integer se_app_pos[0:3];
    logic se_app_ok[0:3];
    logic [7:0] delta;
    integer pm_bits, feed_base, prior_words;
    logic signed [7:0] err;
    integer i;
    integer pm_room, sh_room, completed, posted, consumed;
    logic bitv;

    pm_room = 0;
    sh_room = 0;
    completed = 0;
    posted = 0;
    consumed = 0;
    bitv = 1'b0;
    delta = 8'd0;
    sz = 0;
    off = 0;
    for (i = 0; i < MUX_MAX_FEED; ++i) begin
        mux_p_pm_write[i] = 1'b0;
        mux_p_pm_pos[i] = 0;
        mux_p_pm_byte[i] = 8'd0;
    end

    // Plan the possible group end in parallel with the last syntax intake.
    // A count mismatch selects the retry response and suppresses every
    // planned write via mux_p_run. The intake itself still takes effect.
    mux_p_group_end = (cmd.vld && cmd.rdy) && (cmd.data.opcode == 8'd3);
    mux_p_pending = (mux_se_size_fullness[0] > 0);
    mux_p_process = ((cmd.vld && cmd.rdy) && (cmd.data.opcode == 8'd4) &&
                     mux_p_pending) ||
                    (mux_p_group_end &&
                     (cmd.data.group_id > MUX_CFG_WORD_SIZE + MUX_MAX_SE_MACRO - 3));
    mux_p_run = mux_p_group_end ? mux_grp_end_ok : mux_p_process;

    pm_bits = mux_postmux_numbits;
    feed_base = pm_bits;
    prior_words = 0;
    // group_end reports only its own rc; opcode 4 reports the sticky mux
    // error after processing, exactly as the Chronon handler does.
    err = mux_p_group_end ? 8'sd0 : (mux_syn_overflow ? -8'sd3 : mux_error);

    for (s = 0; s < 4; ++s) begin
        bal_rd[s] = mux_balance_read_ptr[s];
        bal_full[s] = (s < MUX_SSPS) ? mux_syn_full[s] : mux_balance_fullness[s];
        sh_rd[s] = mux_shifter_read_ptr[s];
        sh_wr[s] = mux_shifter_write_ptr[s];
        sh_full[s] = mux_shifter_fullness[s];
        se_rd[s] = mux_se_size_read_ptr[s];
        se_wr[s] = mux_se_size_write_ptr[s];
        se_full[s] = mux_se_size_fullness[s];
        se_app_ok[s] = 1'b0;
        se_app_pos[s] = se_wr[s];
        se_app_byte[s] = 8'd0;
        mux_p_se_wr_valid[s] = 1'b0;
        mux_p_se_wr_pos[s] = se_wr[s];
        mux_p_se_wr_byte[s] = 8'd0;
    end

    // group_end(): append the per-SSP balance delta before any processing.
    if (mux_p_group_end) begin
        for (s = 0; s < MUX_SSPS && err == 0; ++s) begin
            delta = 8'(mux_bal_eff[s] - mux_start_fullness[s]);
            if (se_full[s] + 8 > MUX_SE_SIZE_BITS) begin
                err = -8'sd3;
            end else begin
                se_app_ok[s] = 1'b1;
                se_app_pos[s] = se_wr[s];
                se_app_byte[s] = delta;
                se_wr[s] = mux_ptr_add(se_wr[s], 8, MUX_SE_SIZE_BITS);
                se_full[s] = se_full[s] + 8;
                mux_p_se_wr_valid[s] = 1'b1;
                mux_p_se_wr_pos[s] = se_app_pos[s];
                mux_p_se_wr_byte[s] = delta;
            end
        end
    end

    if (mux_p_process && err == 0) begin
        for (s = 0; s < MUX_SSPS && err == 0; ++s) begin
            if (sh_full[s] < dsce_case_config_pkg::MUX_MAX_SE_SIZE[s]) begin
                // The byte loop drains balance before testing postmux room,
                // then posts before testing shifter room. Include the first
                // failing attempt in precisely the counters it advances.
                // Reaching this SSP implies every earlier refill completed
                // a whole word. Compute its offset independently of errors.
                prior_words = 0;
                for (int prior = 0; prior < s; ++prior)
                    prior_words += int'(mux_shifter_fullness[prior] <
                                        dsce_case_config_pkg::MUX_MAX_SE_SIZE[prior]);
                feed_base = mux_postmux_numbits + prior_words * MUX_CFG_WORD_SIZE;
                pm_room = (MUX_POSTMUX_BITS - feed_base) >> 3;
                // At refill, fullness is strictly below MAX_SE_SIZE.
                // When the entire word always fits, only postmux can limit it.
                if (MUX_SHIFTER_BITS >= dsce_case_config_pkg::MUX_MAX_SE_SIZE[s] - 1 + MUX_CFG_WORD_SIZE)
                    sh_room = MUX_WORD_BYTES;
                else
                    sh_room = (MUX_SHIFTER_BITS - sh_full[s]) >> 3;
                completed = (sh_room < MUX_WORD_BYTES) ? sh_room : MUX_WORD_BYTES;
                if (pm_room < completed) completed = pm_room;
                posted = completed + int'(completed < MUX_WORD_BYTES && pm_room > completed);
                consumed = (completed < MUX_WORD_BYTES) ? (completed + 1)*8 : MUX_CFG_WORD_SIZE;
                if (bal_full[s] < consumed) consumed = bal_full[s];

                // Fixed slots per SSP avoid a dynamic scatter into the write ports.
                for (j = 0; j < MUX_WORD_BYTES; ++j) begin
                    mux_p_pm_write[s*MUX_WORD_BYTES+j] = j < posted;
                    mux_p_pm_pos[s*MUX_WORD_BYTES+j] = feed_base + j*8;
                    for (b = 0; b < 8; ++b) begin
                        off = j*8 + b - mux_balance_fullness[s];
                        if (off < 0)
                            bitv = balance_head[s][j*8+b];
                        else if (off < mux_syn_len[s])
                            bitv = mux_syn_vec[s][mux_syn_len[s]-1-off];
                        else
                            bitv = 1'b0;
                        mux_p_pm_byte[s*MUX_WORD_BYTES+j][7-b] = bitv;
                    end
                end
                bal_rd[s] = mux_ptr_add(bal_rd[s], consumed, BAL_RING);
                bal_full[s] = bal_full[s] - consumed;
                pm_bits = feed_base + posted*8;
                sh_wr[s] = mux_ptr_add(sh_wr[s], completed*8, MUX_SHIFTER_BITS);
                sh_full[s] = sh_full[s] + completed*8;
                if (completed < MUX_WORD_BYTES) err = -8'sd3;
            end
            if (err == 0) begin
                if (se_full[s] < 8) begin
                    err = -8'sd4;
                end else begin
                    if (se_app_ok[s] && se_rd[s] == se_app_pos[s])
                        sz = int'(se_app_byte[s]);
                    else
                        sz = int'(se_head[s]);
                    se_rd[s] = mux_ptr_add(se_rd[s], 8, MUX_SE_SIZE_BITS);
                    se_full[s] = se_full[s] - 8;
                    // A short refill exits above. For a successful
                    // refill the size check is independent of pm_room.
                    if (mux_shifter_fullness[s] +
                        (mux_shifter_fullness[s] < dsce_case_config_pkg::MUX_MAX_SE_SIZE[s]
                         ? MUX_CFG_WORD_SIZE : 0) < sz) begin
                        err = -8'sd4;
                    end else begin
                        sh_rd[s] = mux_ptr_add(sh_rd[s], sz, MUX_SHIFTER_BITS);
                        sh_full[s] = sh_full[s] - sz;
                    end
                end
            end
        end
    end

    mux_p_pm_bits = pm_bits;
    mux_p_group_status = err;
    mux_p_error = (mux_p_group_end && err == 0) ? mux_error : err;
    for (s = 0; s < 4; ++s) begin
        mux_p_bal_rd[s] = bal_rd[s];
        mux_p_bal_full[s] = bal_full[s];
        mux_p_sh_rd[s] = sh_rd[s];
        mux_p_sh_wr[s] = sh_wr[s];
        mux_p_sh_full[s] = sh_full[s];
        mux_p_se_rd[s] = se_rd[s];
        mux_p_se_wr[s] = se_wr[s];
        mux_p_se_full[s] = se_full[s];
    end
end

function automatic logic [7:0] mux_direct_opcode(input logic [7:0] opcode);
    mux_direct_opcode = (opcode == 8'd1) || (opcode == 8'd2) || (opcode == 8'd3) ||
                        (opcode == 8'd4) || (opcode == 8'd5) || (opcode == 8'd6);
endfunction
// For an unsigned 16-bit slice id x, rounding 2^K / columns up
// adds less than x / 2^K <= 1 / columns to the quotient. It cannot
// cross an integer boundary, even for the last column of a row.
function automatic logic [15:0] mux_column(input logic [15:0] id);
    localparam int K = 16 + $clog2(MUX_COLUMNS);
    localparam logic [16:0] RECIP = 17'(((64'd1 << K) - 1) / 64'(MUX_COLUMNS) + 1);
    logic [32:0] product;
    logic [15:0] quotient;
    product = id * RECIP;
    quotient = 16'(product >> K);
    return id - 16'(quotient * MUX_COLUMNS);
endfunction

logic [15:0] mux_slice_id;
integer mux_row_count;
integer mux_row_position[0:MUX_ROWS-1];
integer mux_row_size[0:MUX_ROWS-1];
integer mux_row_band[0:MUX_ROWS-1];
integer mux_total_bytes;
integer mux_chunk_row;
integer mux_chunk_position;
integer mux_chunk_offset;
integer mux_metadata_index;
integer mux_chunk_count;
integer mux_current_row_size;
integer mux_calc_total_bytes;
integer mux_calc_total_chunks;
integer mux_calc_row_size;
integer mux_seq_idx;
integer mux_bit_idx;
integer mux_byte_lane;

function automatic logic [7:0] mux_read_postmux_byte(input integer byte_index);
    return byte_index < (mux_postmux_numbits >> 3) ? pm_read[byte_index % PM_BANKS] : 8'd0;
endfunction

// The posting loop advances pm_bits by exactly the number of bytes
// accepted, including a partial last SSP on an error. A burst spans
// at most two rows; banks below the initial bank use the next row.
// Register the burst before bank selection. Each byte has a unique bank
// within this bounded burst, so parallel one-hot selection needs no priority.
logic [MUX_MAX_FEED-1:0] post_enable;
logic [MUX_MAX_FEED-1:0][PM_SHIFT-1:0] post_dest;
logic [MUX_MAX_FEED-1:0][7:0] post_data;
logic [31:0] post_base;
always_ff @(posedge clk) begin
    post_base <= mux_postmux_numbits;
    for (int i = 0; i < MUX_MAX_FEED; ++i) begin
        post_enable[i] <= rst_n && mux_p_run && mux_p_pm_write[i];
        post_dest[i] <= mux_p_pm_pos[i][PM_SHIFT+2:3];
        post_data[i] <= mux_p_pm_byte[i];
    end
end

always_comb begin
    pm_valid = '0;
    pm_data = '0;
    for (int bank = 0; bank < PM_BANKS; ++bank)
        for (int i = 0; i < MUX_MAX_FEED; ++i)
            if (post_enable[i] && post_dest[i] == PM_SHIFT'(bank)) begin
                pm_valid[bank] = 1'b1;
                pm_data[bank] |= post_data[i];
            end
end

for (genvar bank = 0; bank < PM_BANKS; ++bank) begin : post_bank
    localparam int DEPTH = (MUX_CFG_POSTMUX_BYTES + PM_BANKS-1-bank) / PM_BANKS;
    if (DEPTH > 0) begin : active
        logic [7:0] bytes [0:DEPTH-1];
        wire [31:0] wr = (post_base >> (PM_SHIFT+3)) +
                         (bank < post_base[PM_SHIFT+2:3] ? 1 : 0);
        wire [31:0] rd = (mux_chunk_offset >> PM_SHIFT) +
                         (bank < mux_chunk_offset[PM_SHIFT-1:0] ? 1 : 0);
        // Forward a pending write to preserve the original read latency.
        assign pm_read[bank] = rd >= DEPTH ? 8'd0 :
            (pm_valid[bank] && wr == rd ? pm_data[bank] : bytes[rd]);
        always_ff @(posedge clk)
            if (rst_n && pm_valid[bank] && wr < DEPTH) bytes[wr] <= pm_data[bank];
    end else begin : empty
        assign pm_read[bank] = 8'd0;
    end
end

// Prepare contiguous append masks once per syntax input. The oldest
// bit (the MSB of the valid prefix) maps to the lowest ring address.
wire [31:0] append_bits[0:3], append_mask[0:3];
for (genvar port = 0; port < 4; ++port) begin : syntax_bits
    wire [31:0] reversed;
    for (genvar k = 0; k < 32; ++k) begin : reverse_bits
        assign reversed[k] = mux_item[port].data[31-k];
    end
    assign append_bits[port] = reversed >> (32 - int'(mux_item[port].nbits));
    assign append_mask[port] = 32'hffff_ffff >> (32 - int'(mux_item[port].nbits));
end

// Two consecutive words cover an unaligned append or 48/64-bit drain.
for (genvar bank = 0; bank < MUX_SSPS; bank++) begin : balance_bank
    // Each SSP owns its balance ring and one SE-size FIFO. Never
    // arbitrate accesses between independently draining substreams.
    logic [63:0] even_words [0:BAL_PAIRS-1], odd_words [0:BAL_PAIRS-1];
    logic [7:0] sizes [0:MUX_SE_SIZE_BYTES-1];
    assign se_head[bank] = sizes[mux_se_size_read_ptr[bank] >> 3];
    always_ff @(posedge clk)
        if (rst_n && mux_p_run && mux_p_se_wr_valid[bank])
            sizes[mux_p_se_wr_pos[bank] >> 3] <= mux_p_se_wr_byte[bank];
    wire [31:0] rd = mux_balance_read_ptr[bank] >> 6;
    wire [31:0] wr = mux_balance_write_ptr[bank] >> 6;
    localparam int AW = BAL_PAIRS > 1 ? $clog2(BAL_PAIRS) : 1;
    wire [AW-1:0] rd_odd = AW'(rd >> 1);
    wire [AW-1:0] wr_odd = AW'(wr >> 1);
    wire [AW-1:0] rd_even = rd == BAL_WORDS-1 ? '0 : AW'((rd+1) >> 1);
    wire [AW-1:0] wr_even = wr == BAL_WORDS-1 ? '0 : AW'((wr+1) >> 1);
    wire [63:0] re = even_words[rd_even], ro = odd_words[rd_odd];
    wire [127:0] window = rd[0] ? {re, ro} : {ro, re};
    assign balance_head[bank] = 64'(window >> mux_balance_read_ptr[bank][5:0]);
    logic [31:0] payload, mask;
    always_comb begin
        payload = 0;
        mask = 0;
        for (int port = 0; port < 4; ++port) begin
            if (mux_ev_fit[port] && mux_item[port].ssp == bank) begin
                payload = (payload & ~append_mask[port]) | append_bits[port];
                mask = mask | append_mask[port];
            end
        end
    end
    wire [63:0] we = even_words[wr_even], wo = odd_words[wr_odd];
    wire [127:0] old_pair = wr[0] ? {we, wo} : {wo, we};
    wire [127:0] updated = (old_pair & ~(128'(mask) << mux_balance_write_ptr[bank][5:0])) |
                          (128'(payload) << mux_balance_write_ptr[bank][5:0]);
    always_ff @(posedge clk) begin
        if (rst_n && mux_syn_len[bank] != 0) begin
            even_words[wr_even] <= wr[0] ? updated[127:64] : updated[63:0];
            odd_words[wr_odd] <= wr[0] ? updated[63:0] : updated[127:64];
        end
    end
end

task automatic mux_receive_event(input syntax_element_st item, input logic fits);
    begin
        if (item.ssp < 4) begin
            if (item.nbits == 8'hff) begin
                mux_expected[item.ssp] <= item.data;
            end else if (item.nbits <= 32) begin
                if (item.ssp < MUX_SSPS) begin
                    if (fits) begin
                        mux_balance_write_ptr[item.ssp] <= mux_ptr_add(
                            mux_balance_write_ptr[item.ssp], 32'(item.nbits), BAL_RING);
                        mux_balance_fullness[item.ssp] <= mux_balance_fullness[item.ssp] + item.nbits;
                    end
                    else mux_error <= -8'sd3;
                end
                mux_seen[item.ssp] <= mux_seen[item.ssp]+1;
            end
        end
    end
endtask

task automatic mux_reset_state;
    begin
        mux_state <= MUX_IDLE;
        mux_postmux_numbits <= 0;
        mux_error <= 0;
        mux_se_size_warnings <= 0;
        mux_shifter_underflows <= 0;
        mux_group_open <= 1'b0;
        mux_slice_id <= 0;
        mux_row_count <= 0;
        mux_total_bytes <= 0;
        mux_chunk_row <= 0;
        mux_chunk_position <= 0;
        mux_chunk_offset <= 0;
        mux_metadata_index <= 0;
        for (mux_seq_idx = 0; mux_seq_idx < 4; ++mux_seq_idx) begin
            mux_balance_read_ptr[mux_seq_idx] <= 0;
            mux_balance_write_ptr[mux_seq_idx] <= 0;
            mux_balance_fullness[mux_seq_idx] <= 0;
            mux_shifter_read_ptr[mux_seq_idx] <= 0;
            mux_shifter_write_ptr[mux_seq_idx] <= 0;
            mux_shifter_fullness[mux_seq_idx] <= 0;
            mux_se_size_read_ptr[mux_seq_idx] <= 0;
            mux_se_size_write_ptr[mux_seq_idx] <= 0;
            mux_se_size_fullness[mux_seq_idx] <= 0;
            mux_start_fullness[mux_seq_idx] <= 0;
            mux_seen[mux_seq_idx] <= 0;
            mux_expected[mux_seq_idx] <= -1;
        end
    end
endtask

// One syntax event is accepted per port per cycle, every cycle, exactly as
// Chronon drains its four syntax ports before COMMAND_TICK.
always_comb begin
    syntax0.rdy = rst_n;
    syntax1.rdy = rst_n;
    syntax2.rdy = rst_n;
    syntax3.rdy = rst_n;
end

always_comb begin
    mux_calc_total_bytes = 0;
    mux_calc_total_chunks = 0;
    mux_calc_row_size = 0;
    if (dsce_case_config_pkg::SLICE_IO_VBR_ENABLE == 0) begin
        // CBR metadata has a constant number of beats per completed row.
        mux_calc_total_chunks = mux_row_count * ((dsce_case_config_pkg::SLICE_IO_CHUNK_SIZE + 7)/8);
        mux_calc_total_bytes = dsce_case_config_pkg::SLICE_IO_CHUNK_SIZE*MUX_ROWS;
    end else begin
        for (mux_bit_idx = 0; mux_bit_idx < MUX_ROWS; ++mux_bit_idx) begin
            if (mux_bit_idx < mux_row_count) begin
                mux_calc_row_size = mux_row_size[mux_bit_idx];
                mux_calc_total_chunks = mux_calc_total_chunks+(mux_calc_row_size+7)/8;
                mux_calc_total_bytes = mux_calc_total_bytes+mux_calc_row_size;
            end
        end
    end
end

always_comb begin
    mux_current_row_size = dsce_case_config_pkg::SLICE_IO_VBR_ENABLE != 0 ?
                           mux_row_size[mux_chunk_row] : dsce_case_config_pkg::SLICE_IO_CHUNK_SIZE;
    mux_chunk_count = mux_current_row_size-mux_chunk_position;
    if (mux_chunk_count > 8) mux_chunk_count = 8;
    if (mux_chunk_count > mux_total_bytes-mux_chunk_offset) begin
        mux_chunk_count = mux_total_bytes-mux_chunk_offset;
    end
    if (mux_chunk_count < 0) mux_chunk_count = 0;

    chunk.vld = mux_state == MUX_CHUNK && mux_chunk_offset < mux_total_bytes;
    chunk.data = '0;
    chunk.data.slice_id = mux_slice_id;
    chunk.data.band = mux_row_band[mux_chunk_row];
    chunk.data.x = mux_column(mux_slice_id);
    chunk.data.y = mux_row_position[mux_chunk_row];
    chunk.data.last = mux_chunk_offset+mux_chunk_count >= mux_total_bytes;
    for (mux_byte_lane = 0; mux_byte_lane < 8; ++mux_byte_lane) begin
        if (mux_byte_lane < mux_chunk_count) begin
            chunk.data.data[mux_byte_lane*8 +: 8] = mux_read_postmux_byte(mux_chunk_offset+mux_byte_lane);
            chunk.data.byte_enable[mux_byte_lane] = 1'b1;
        end
    end

    metadata.vld = mux_state == MUX_METADATA && mux_row_count > 0;
    metadata.data = '0;
    metadata.data.slice_id = mux_slice_id;
    metadata.data.size = dsce_case_config_pkg::SLICE_IO_VBR_ENABLE != 0 ?
                         mux_row_size[mux_metadata_index] : dsce_case_config_pkg::SLICE_IO_CHUNK_SIZE;
    metadata.data.post_mux_bits = mux_postmux_numbits;
    metadata.data.last = mux_metadata_index+1 == mux_row_count;

    cmd.rdy = mux_state == MUX_IDLE && !mux_response_pending;
    resp.vld = mux_response_pending ||
               (cmd.vld && cmd.rdy && mux_direct_opcode(cmd.data.opcode));
    mux_init_response = '0;
    mux_init_response.slice_id = cmd.data.slice_id;
    mux_init_response.group_id = cmd.data.group_id;
    mux_init_response.opcode = cmd.data.opcode;
    mux_resp_comb = mux_init_response;
    mux_resp_comb.status = 8'd0;
    case (cmd.data.opcode)
      8'd2: if (mux_group_open) mux_resp_comb.status = MUX_ERR_STATE;
      8'd3: begin
          if (mux_expected_eff[0] < 0 || mux_seen_eff[0] != mux_expected_eff[0]) begin
              mux_resp_comb.status = 8'd1;
              mux_resp_comb.value0 = mux_seen_eff[0];
              mux_resp_comb.value1 = mux_expected_eff[0];
          end else if (MUX_SSPS > 1 && (mux_expected_eff[1] < 0 || mux_seen_eff[1] != mux_expected_eff[1])) begin
              mux_resp_comb.status = 8'd1;
              mux_resp_comb.value0 = mux_seen_eff[1];
              mux_resp_comb.value1 = mux_expected_eff[1];
          end else if (MUX_SSPS > 2 && (mux_expected_eff[2] < 0 || mux_seen_eff[2] != mux_expected_eff[2])) begin
              mux_resp_comb.status = 8'd1;
              mux_resp_comb.value0 = mux_seen_eff[2];
              mux_resp_comb.value1 = mux_expected_eff[2];
          end else if (MUX_SSPS > 3 && (mux_expected_eff[3] < 0 || mux_seen_eff[3] != mux_expected_eff[3])) begin
              mux_resp_comb.status = 8'd1;
              mux_resp_comb.value0 = mux_seen_eff[3];
              mux_resp_comb.value1 = mux_expected_eff[3];
          end else if (!mux_group_open) begin
              mux_resp_comb.status = MUX_ERR_STATE;
          end else begin
              mux_resp_comb.status = mux_p_group_status[7:0];
          end
      end
      8'd4: begin
          mux_resp_comb.value0 = mux_p_pending;
          mux_resp_comb.value1 = mux_p_pm_bits;
          mux_resp_comb.value2 = 0;
          mux_resp_comb.status = mux_p_group_status[7:0];
      end
      8'd5: if (mux_row_count >= MUX_ROWS) mux_resp_comb.status = 8'd2;
      8'd6: begin
          mux_resp_comb.value0 = mux_calc_total_chunks;
          mux_resp_comb.value1 = mux_postmux_numbits;
      end
      default: begin end
    endcase
    resp.data = mux_response_pending ? mux_response : mux_resp_comb;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        mux_response_pending <= 1'b0;
        mux_response <= '0;
        mux_reset_state();
    end else begin
        if (resp.vld && resp.rdy) mux_response_pending <= 1'b0;

        if (syntax0.vld && syntax0.rdy) mux_receive_event(mux_item[0], mux_ev_fit[0]);
        if (syntax1.vld && syntax1.rdy) mux_receive_event(mux_item[1], mux_ev_fit[1]);
        if (syntax2.vld && syntax2.rdy) mux_receive_event(mux_item[2], mux_ev_fit[2]);
        if (syntax3.vld && syntax3.rdy) mux_receive_event(mux_item[3], mux_ev_fit[3]);

        case (mux_state)
            MUX_CHUNK: begin
                if (chunk.vld && chunk.rdy) begin
                    mux_chunk_offset <= mux_chunk_offset+mux_chunk_count;
                    if (mux_chunk_offset+mux_chunk_count >= mux_total_bytes) begin
                        mux_chunk_position <= 0;
                        mux_metadata_index <= 0;
                        mux_state <= MUX_METADATA;
                    end else begin
                        if (mux_chunk_position+mux_chunk_count >= mux_current_row_size) begin
                            mux_chunk_row <= mux_chunk_row+1;
                            mux_chunk_position <= 0;
                        end else begin
                            mux_chunk_position <= mux_chunk_position+mux_chunk_count;
                        end
                    end
                end
            end
            MUX_METADATA: begin
                if (metadata.vld && metadata.rdy) begin
                    if (mux_metadata_index+1 == mux_row_count) begin
                        mux_state <= MUX_IDLE;
                    end else begin
                        mux_metadata_index <= mux_metadata_index+1;
                    end
                end
            end
            default: begin
            end
        endcase

        if (cmd.vld && cmd.rdy) begin
            mux_response <= mux_resp_comb;
            mux_response_pending <= (mux_direct_opcode(cmd.data.opcode)) ? !resp.rdy : 1'b1;
            case (cmd.data.opcode)
                1: begin
                    mux_reset_state();
                end
                2: begin
                    for (mux_seq_idx = 0; mux_seq_idx < 4; ++mux_seq_idx) begin
                        mux_seen[mux_seq_idx] <= 0;
                        mux_expected[mux_seq_idx] <= -1;
                        if (mux_seq_idx < MUX_SSPS) begin
                            mux_start_fullness[mux_seq_idx] <= mux_bal_eff[mux_seq_idx];
                        end
                    end
                    if (!mux_group_open) mux_group_open <= 1'b1;
                end
                3: begin
                    // A failed expected-count check (retry) must keep the
                    // group open, exactly as Chronon's ordering does.
                    if (mux_grp_end_ok) mux_group_open <= 1'b0;
                    if (mux_p_run) begin
                        // Commit the group_end append and the optional
                        // ProcessGroupEnc evaluated on the accepting tick.
                        for (mux_seq_idx = 0; mux_seq_idx < 4; ++mux_seq_idx) begin
                            mux_balance_read_ptr[mux_seq_idx] <= mux_p_bal_rd[mux_seq_idx];
                            mux_balance_fullness[mux_seq_idx] <= mux_p_bal_full[mux_seq_idx];
                            mux_shifter_read_ptr[mux_seq_idx] <= mux_p_sh_rd[mux_seq_idx];
                            mux_shifter_write_ptr[mux_seq_idx] <= mux_p_sh_wr[mux_seq_idx];
                            mux_shifter_fullness[mux_seq_idx] <= mux_p_sh_full[mux_seq_idx];
                            mux_se_size_read_ptr[mux_seq_idx] <= mux_p_se_rd[mux_seq_idx];
                            mux_se_size_write_ptr[mux_seq_idx] <= mux_p_se_wr[mux_seq_idx];
                            mux_se_size_fullness[mux_seq_idx] <= mux_p_se_full[mux_seq_idx];
                        end
                        mux_postmux_numbits <= mux_p_pm_bits;
                        mux_error <= mux_p_error;
                    end
                end
                4: begin
                    if (mux_p_process) begin
                        for (mux_seq_idx = 0; mux_seq_idx < 4; ++mux_seq_idx) begin
                            mux_balance_read_ptr[mux_seq_idx] <= mux_p_bal_rd[mux_seq_idx];
                            mux_balance_fullness[mux_seq_idx] <= mux_p_bal_full[mux_seq_idx];
                            mux_shifter_read_ptr[mux_seq_idx] <= mux_p_sh_rd[mux_seq_idx];
                            mux_shifter_write_ptr[mux_seq_idx] <= mux_p_sh_wr[mux_seq_idx];
                            mux_shifter_fullness[mux_seq_idx] <= mux_p_sh_full[mux_seq_idx];
                            mux_se_size_read_ptr[mux_seq_idx] <= mux_p_se_rd[mux_seq_idx];
                            mux_se_size_write_ptr[mux_seq_idx] <= mux_p_se_wr[mux_seq_idx];
                            mux_se_size_fullness[mux_seq_idx] <= mux_p_se_full[mux_seq_idx];
                        end
                        mux_postmux_numbits <= mux_p_pm_bits;
                        mux_error <= mux_p_error;
                    end
                end
                5: begin
                    mux_slice_id <= cmd.data.slice_id;
                    if (mux_row_count < MUX_ROWS) begin
                        mux_row_position[mux_row_count] <= cmd.data.arg0;
                        mux_row_size[mux_row_count] <= cmd.data.arg1;
                        mux_row_band[mux_row_count] <= cmd.data.arg3;
                        mux_row_count <= mux_row_count+1;
                    end
                end
                6: begin
                    mux_slice_id <= cmd.data.slice_id;
                    mux_total_bytes <= mux_calc_total_bytes;
                    mux_chunk_row <= 0;
                    mux_chunk_position <= 0;
                    mux_chunk_offset <= 0;
                    mux_metadata_index <= 0;
                    if (mux_row_count > 0) begin
                        mux_state <= mux_calc_total_bytes > 0 ? MUX_CHUNK : MUX_METADATA;
                    end
                end
                default: begin
                end
            endcase
        end

    end
end
