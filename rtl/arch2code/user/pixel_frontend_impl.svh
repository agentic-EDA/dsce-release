// Retain source samples until all three read clients finish the line.
import dsce_case_config_pkg::*;

localparam int PF_WIDTH = DSC_PIC_WIDTH;
localparam int PF_HEIGHT = DSC_PIC_HEIGHT;
localparam int PF_FRAME_PIXELS = PF_WIDTH * PF_HEIGHT;
// Wide slices share the three request ports instead of elaborating one
// color conversion circuit per column. The optional stream consumes two
// adjacent, full-width RGB slices in lockstep raster order.
localparam bit PF_DIRECT = MODEL_INTERNAL_WIDTH > 64;
`ifdef DSCE_BAND_STREAM
localparam bit PF_RING = 1;
if (!PF_DIRECT || DSC_CONVERT_RGB == 0 || DSC_NATIVE_420 != 0 || DSC_NATIVE_422 != 0 ||
    DSC_SIMPLE_422 != 0 || PF_WIDTH != 2 * MODEL_SLICE_WIDTH || MODEL_SLICE_WIDTH != MODEL_INTERNAL_WIDTH) begin : unsupported_raster
    $error("DSCE_BAND_STREAM requires two full RGB slices wider than 64 pixels");
end
`else
localparam bit PF_RING = 0;
`endif
localparam int PF_STORE_PIXELS = PF_RING ? 2 * MODEL_SLICE_WIDTH : PF_FRAME_PIXELS;
localparam int PF_EXPECTED = PF_FRAME_PIXELS * 3;
localparam int PF_LINE_SAMPLES = MODEL_INTERNAL_WIDTH + DERIVED_PADDING_LEFT + DERIVED_PADDING_RIGHT;
// slice_ctrl issues RGB fetches at xstart = slice_column * MODEL_SLICE_WIDTH.
// Fetch an RGB slice row in parallel from bounded component banks.
// Keep the scalar layout for chroma filtering and partial slice columns.
localparam bit PF_RGB_ROWS = !PF_DIRECT && DSC_CONVERT_RGB != 0 && DSC_NATIVE_420 == 0 &&
    DSC_NATIVE_422 == 0 && MODEL_INTERNAL_WIDTH == MODEL_SLICE_WIDTH &&
    PF_WIDTH % MODEL_SLICE_WIDTH == 0;
// Fill eight RGB pixels per cycle while ICH reads previous-line taps.
localparam bit PF_STREAM = PF_RGB_ROWS && MODEL_SLICE_WIDTH == 32 &&
    INPUT_BITS_PER_COMPONENT == 8 && PF_HEIGHT % SLICE_GRID_SLICE_HEIGHT == 0;
localparam int PF_BATCH = PF_STREAM ? 8 : MODEL_SLICE_WIDTH;
localparam int PF_WORD_SAMPLES = PF_RGB_ROWS ? 3 * PF_BATCH : 1;
logic [1:0] pf_part;
logic pf_filling;
wire pf_load_row;
localparam int PF_ROW_WORDS = PF_WIDTH / MODEL_SLICE_WIDTH;
localparam int PF_SAMPLE_BITS = INPUT_BITS_PER_COMPONENT;
localparam int PF_WORD_BITS = PF_SAMPLE_BITS * PF_WORD_SAMPLES;
// Reversible chroma has one extra bit, except for the 16-bit rounded path.
localparam int PF_ORIG_BITS = DSC_CONVERT_RGB == 0 ? DSC_BITS_PER_COMPONENT :
    (INPUT_BITS_PER_COMPONENT == 16 ? 16 : INPUT_BITS_PER_COMPONENT + 1);
// The scalar path is used only for unaligned or filtered input.
logic [PF_SAMPLE_BITS-1:0] pf_raw [0:((PF_RGB_ROWS || PF_RING) ? 1 : 3*PF_STORE_PIXELS)-1];
logic [2:0][PF_SAMPLE_BITS-1:0] pf_rgb_pairs [0:(PF_RING ? PF_STORE_PIXELS : 1)-1];
module_command_st pf_line_cmd;
logic pf_line_valid;
logic [31:0] pf_limit;
function automatic int pf_position(input int row, col);
    if (PF_RING) return (row & 1) * MODEL_SLICE_WIDTH + col - CORE_ID * MODEL_SLICE_WIDTH;
    return row * PF_WIDTH + col;
endfunction
wire [PF_WORD_BITS-1:0] pf_rgb_line;
typedef logic [(PF_DIRECT ? 32 : PF_LINE_SAMPLES)-1:0][PF_ORIG_BITS-1:0] pf_row_t;
wire pf_row_t pf_orig [0:3];

module_response_st pf_response;
module_response_st pf_response_comb;
logic pf_response_pending;
logic pf_response_comb_valid;
logic pf_is_prepared;
// frame_input stops at PF_EXPECTED until reset.
logic [$clog2(PF_EXPECTED + 1)-1:0] pf_received;

line_read_resp_st pf_pqr_response;
line_read_resp_st pf_ich_response;
line_read_resp_st pf_flat_response;
logic pf_pqr_pending;
logic pf_ich_pending;
logic pf_flat_pending;
logic pf_pixel_write;
// Select a power-of-two sample count that exactly divides each plane.
// Every write updates a single sample, never a complete slice row.
function automatic int pf_bank_samples();
    for (int n = 8; n > 1; n = n / 2)
        if (n * PF_SAMPLE_BITS <= 64 && MODEL_SLICE_WIDTH % n == 0) return n;
    return 1;
endfunction
`ifdef DSCE_SHARED_ORIG
// A bank holds a complete row of this slice. Its transmit limit permits
// only the opposite bank to be filled while read clients own this row.
logic [2:0] pf_return;
`ifdef DSCE_FLAT_FLOW
// A flatness reply may replace another on the same edge. The SRAM output
// is a second holding slot. If both fill, freeze the tag and all reads.
// Writes do not change the registered data outputs of this 1RW model.
wire pf_hold = pf_return[2] && pf_flat_pending && !orig_resp_flat.rdy;
`else
wire pf_hold = 1'b0;
`endif
line_read_req_st pf_pick, pf_saved;
`ifdef DSCE_DENSE_ORIG
wire [23:0] pf_read_data;
`else
wire [23:0] pf_bank_data [0:1];
logic pf_read_page;
wire [23:0] pf_read_data = pf_bank_data[pf_read_page];
`endif
wire pf_read = (orig_req_pqr.rdy && orig_req_pqr.vld) ||
               (orig_req_ich.rdy && orig_req_ich.vld) ||
               (orig_req_flat.rdy && orig_req_flat.vld);
wire [15:0] pf_x = pf_pick.address - 16'(DERIVED_PADDING_LEFT);
wire [8:0] pf_local = pf_x >= 320 ? 9'd319 : pf_x[8:0];
wire pf_page = pf_line_cmd.arg0[0];
wire pf_store = rst_n && pf_pixel_write && pixel.data.slice_id[0] == CORE_ID[0];
logic [7:0] pf_r, pf_g;
always_ff @(posedge clk) begin
    if (pf_store && pixel.data.component == 0) pf_r <= pixel.data.sample[7:0];
    if (pf_store && pixel.data.component == 1) pf_g <= pixel.data.sample[7:0];
    if (!rst_n) pf_return <= 0;
    else if (!pf_hold) pf_return <= {orig_req_flat.rdy && orig_req_flat.vld,
                       orig_req_ich.rdy && orig_req_ich.vld,
                       orig_req_pqr.rdy && orig_req_pqr.vld};
    if (pf_read) begin
`ifndef DSCE_DENSE_ORIG
        pf_read_page <= pf_page;
`endif
        pf_saved <= pf_pick;
    end
end
`ifdef DSCE_DENSE_ORIG
// Two 320-entry pages share three 256-entry macro rows. Only the B beat
// writes a complete pixel. Reserve that clock for it and arbitrate reads
// on every other clock. A pending response owns its own return register.
wire pf_rgb_write = pf_store && pixel.data.component == 2;
wire pf_port_free = !pf_rgb_write;
wire [9:0] pf_write_addr = 10'(int'(pixel.data.x) - CORE_ID*320)
                           + (pixel.data.y[0] ? 10'd320 : 10'd0);
wire [9:0] pf_src_addr = pf_rgb_write ? pf_write_addr :
                         10'(pf_local) + (pf_page ? 10'd320 : 10'd0);
wire [23:0] pf_rgb = {pixel.data.sample[7:0],pf_g,pf_r};
`ifdef DSCE_R6
dsce_row_1rw #(.DEPTH(640)) original_memory(.clk, .wr(pf_rgb_write), .rd(pf_read),
    .addr(pf_src_addr), .din(pf_rgb), .q(pf_read_data));
`else
logic [23:0] original_pixels [0:639];
logic [23:0] pf_q;
always_ff @(posedge clk) begin
    if (pf_rgb_write) original_pixels[pf_src_addr] <= pf_rgb;
    else if (pf_read) pf_q <= original_pixels[pf_src_addr];
end
assign pf_read_data = pf_q;
`endif
`ifdef VERILATOR
always_ff @(posedge clk) if (rst_n && (pf_rgb_write || pf_read)) begin
    assert (!(pf_rgb_write && pf_read) && pf_src_addr < 640);
    if (pf_read) assert (pf_line_valid);
    if (pf_rgb_write && pf_line_valid) assert (pixel.data.y[0] != pf_page);
end
`endif
`else
wire pf_port_free = 1'b1;
for (genvar b=0; b<2; ++b) begin : row_bank
    wire wr = pf_store && pixel.data.component == 2 && pixel.data.y[0] == b;
    wire rd = pf_read && pf_page == b;
    wire [8:0] addr = wr ? 9'(int'(pixel.data.x) - CORE_ID*320) : pf_local;
    wire [23:0] rgb = {pixel.data.sample[7:0],pf_g,pf_r};
`ifdef DSCE_R6
    dsce_row_1rw #(.DEPTH(320)) memory(.clk, .wr, .rd, .addr, .din(rgb), .q(pf_bank_data[b]));
`else
    logic [23:0] pixels [0:319];
    logic [23:0] q;
    always_ff @(posedge clk) begin
        if (wr) pixels[addr] <= rgb;
        else if (rd) q <= pixels[addr];
    end
    assign pf_bank_data[b] = q;
`endif
`ifdef VERILATOR
    always_ff @(posedge clk) if (rst_n && (wr || rd)) begin
        assert (!(wr && rd) && addr < 320);
        if (rd) assert (pf_line_valid);
    end
`endif
end
`endif
if (!PF_RING || MODEL_SLICE_WIDTH != 320 || PF_WIDTH != 640 || PF_SAMPLE_BITS != 8)
    $error("Shared original rows require the 640x8 RGB engine");
assign pf_rgb_pairs[0] = '0;
assign pf_raw[0] = '0;
assign pf_rgb_line = '0;
`else
if (PF_RGB_ROWS) begin : rgb_store
    assign pf_rgb_pairs[0] = '0;
    assign pf_raw[0] = '0;
    localparam int N = pf_bank_samples();
    // SliceCtrl starts at CORE_ID and visits every second raster slice.
    // Only partition complete bands. Partial bands retain the original addressing.
    localparam int H = SLICE_GRID_SLICE_HEIGHT;
    localparam bit SPLIT = PF_HEIGHT % H == 0 && SLICE_GRID_SLICE_COUNT >= 2;
    localparam int LOCAL_SLICES = (SLICE_GRID_SLICE_COUNT + 1 - CORE_ID) / 2;
    localparam int ROWS = SPLIT ? LOCAL_SLICES * H : PF_ROW_WORDS * PF_HEIGHT;
    localparam int DEPTH = PF_STREAM ? ROWS * 4 : ROWS;
    localparam int BANK_BITS = N * PF_SAMPLE_BITS;
    wire [31:0] sample_pos = int'(pixel.data.component) * PF_BATCH +
                             int'(pixel.data.x) % PF_BATCH;
    localparam int ADDR_BITS = DEPTH > 1 ? $clog2(DEPTH) : 1;
    wire [ADDR_BITS-1:0] read_row = SPLIT ?
        ADDR_BITS'((int'(cmd.data.slice_id) / 2) * H + cmd.data.arg0) :
        ADDR_BITS'((cmd.data.arg2 + cmd.data.arg0) * PF_ROW_WORDS + cmd.data.arg1 / MODEL_SLICE_WIDTH);
    wire [ADDR_BITS-1:0] write_row = SPLIT ?
        ADDR_BITS'((int'(pixel.data.slice_id) / 2) * H + int'(pixel.data.y) % H) :
        ADDR_BITS'(pixel.data.y * PF_ROW_WORDS + int'(pixel.data.x) / MODEL_SLICE_WIDTH);
    logic [ADDR_BITS-1:0] row_base;
    wire [ADDR_BITS-1:0] rd = PF_STREAM ? row_base | ADDR_BITS'(pf_part) : read_row;
    wire [ADDR_BITS-1:0] wr = PF_STREAM ? (write_row << 2) | ADDR_BITS'(pixel.data.x[4:3]) : write_row;
    always_ff @(posedge clk)
        if (pf_load_row) row_base <= read_row << 2;
    wire owned = !SPLIT || pixel.data.slice_id[0] == CORE_ID[0];
    for (genvar i = 0; i < PF_WORD_SAMPLES/N; ++i) begin : plane_bank
        logic [BANK_BITS-1:0] samples [0:DEPTH-1];
        assign pf_rgb_line[i*BANK_BITS +: BANK_BITS] = samples[rd];
        always_ff @(posedge clk)
            if (rst_n && pf_pixel_write && owned && sample_pos/N == i)
                samples[wr][(sample_pos%N)*PF_SAMPLE_BITS +: PF_SAMPLE_BITS]
                    <= pixel.data.sample[PF_SAMPLE_BITS-1:0];
    end
end else if (PF_RING) begin : two_rows
    // The input stream is R, G, B. Publish a complete word on B so each
    // independent consumer reads one pixel, not three component addresses.
    logic [PF_SAMPLE_BITS-1:0] red, green;
    assign pf_raw[0] = '0;
    assign pf_rgb_line = '0;
    always_ff @(posedge clk) begin
        if (rst_n && pf_pixel_write && pixel.data.slice_id[0] == CORE_ID[0]) begin
            case (pixel.data.component)
                0: red <= pixel.data.sample[PF_SAMPLE_BITS-1:0];
                1: green <= pixel.data.sample[PF_SAMPLE_BITS-1:0];
                2: pf_rgb_pairs[pf_position(int'(pixel.data.y), int'(pixel.data.x))] <=
                       {pixel.data.sample[PF_SAMPLE_BITS-1:0], green, red};
                default: ;
            endcase
        end
    end
end else begin : scalar_store
    assign pf_rgb_pairs[0] = '0;
    assign pf_rgb_line = '0;
    always_ff @(posedge clk)
        if (rst_n && pf_pixel_write)
            pf_raw[pixel.data.component * PF_STORE_PIXELS + pf_position(int'(pixel.data.y), int'(pixel.data.x))]
                <= pixel.data.sample[PF_SAMPLE_BITS-1:0];
end
`endif

function automatic int pf_clamp(input int value, input int low, input int high);
    if (value < low) return low;
    if (value > high) return high;
    return value;
endfunction

function automatic int pf_raw_at(input int component, input int row, input int col);
    if (component < 0 || component > 2 || row < 0 || row >= PF_HEIGHT || col < 0 || col >= PF_WIDTH)
        return 0;
    return int'(pf_raw[component * PF_STORE_PIXELS + pf_position(row, col)]);
endfunction

// rgb2yuv() uses the YUV_HD/BT.709 branch in prepare_input_picture().  The
// reference evaluates the decimal coefficients in double and rounds the sum to
// float; the final `+0.5` and truncation then act on that float.  For integer
// RGBA inputs the double intermediate cannot change the float rounding (the
// exact rational is at least 1e-6 away from every float midpoint, while the
// double error is below 1e-12), so the float result is fully determined by
// base = 1000 * value.  This function reproduces that float rounding exactly:
//   e  = floor(log2(base / 1000))
//   q  = round(base * 2^(23-e) / 1000)          (24-bit float significand)
//   out= (q + 2^(22-e)) >> (23-e)               (float + 0.5, truncated)
// It matches the reference float path for 8..16 bpc; the previous thousandth
// floor plus `.499` heuristic did not (12 of 165,888 16bpc samples).
function automatic int pf_rgb_yuv_at(input int component, input int row, input int col);
    int r;
    int g;
    int b;
    int black;
    int half;
    int maximum;
    int result;
    int e;
    longint signed base;
    longint signed scaled;
    longint signed significand;
    r = pf_raw_at(0, row, col);
    g = pf_raw_at(1, row, col);
    b = pf_raw_at(2, row, col);
    black = 16 <<< (INPUT_BITS_PER_COMPONENT - 8);
    half = 128 <<< (INPUT_BITS_PER_COMPONENT - 8);
    maximum = (256 <<< (INPUT_BITS_PER_COMPONENT - 8)) - 1;
    case (component)
      0: base = 183 * r + 614 * g + 62 * b + 1000 * black;
      1: base = -101 * r - 338 * g + 439 * b + 1000 * half;
      default: base = 439 * r - 399 * g - 40 * b + 1000 * half;
    endcase
    if (base <= 0) return 0;
    e = 0;
    for (int k = 1; k <= 23; ++k) begin
        if ((64'sd1000 <<< k) <= base) e = k;
    end
    scaled = base <<< (23 - e);
    // 1000 = 8*125; scaled is a multiple of 8 for e <= 20, so the exact tie
    // case (remainder 500) cannot occur.
    significand = (scaled + 500) / 1000;
    result = int'((significand + (64'sd1 <<< (22 - e))) >>> (23 - e));
    return pf_clamp(result, 0, maximum);
endfunction

// convertbits(): floor(sample*out_max/in_max + rounding).  A longint keeps the
// full 16bpc product and matches the reference double-expression truncation.
function automatic int pf_scale_sample(input int value);
    int in_maximum;
    int out_maximum;
    longint signed numerator;
    if (INPUT_BITS_PER_COMPONENT == DSC_BITS_PER_COMPONENT) return value;
    in_maximum = (1 <<< INPUT_BITS_PER_COMPONENT) - 1;
    out_maximum = (1 <<< DSC_BITS_PER_COMPONENT) - 1;
    numerator = 2 * value * out_maximum;
    if (INPUT_BIT_DEPTH_CONV_ROUNDING != 0) numerator = numerator + in_maximum;
    return numerator / (2 * in_maximum);
endfunction

// Horizontal chroma 3-tap [0.25,0.5,0.25], including edge replication.
function automatic int pf_horizontal_chroma(input int component, input int row, input int col);
    int left;
    int middle;
    int right;
    int left_sample;
    int middle_sample;
    int right_sample;
    left = pf_clamp(2 * col - 1, 0, PF_WIDTH - 1);
    middle = pf_clamp(2 * col, 0, PF_WIDTH - 1);
    right = pf_clamp(2 * col + 1, 0, PF_WIDTH - 1);
    left_sample = pf_rgb_yuv_at(component, row, left);
    middle_sample = pf_rgb_yuv_at(component, row, middle);
    right_sample = pf_rgb_yuv_at(component, row, right);
    return (left_sample + 2 * middle_sample + right_sample) / 4;
endfunction

// native420 applies the vertical filter after the horizontal 422 conversion.
function automatic int pf_vertical_chroma(input int component, input int row, input int col);
    int top;
    int middle;
    int bottom;
    int top_sample;
    int middle_sample;
    int bottom_sample;
    top = pf_clamp(2 * row - 1, 0, PF_HEIGHT - 1);
    middle = pf_clamp(2 * row, 0, PF_HEIGHT - 1);
    bottom = pf_clamp(2 * row + 1, 0, PF_HEIGHT - 1);
    top_sample = pf_horizontal_chroma(component, top, col);
    middle_sample = pf_horizontal_chroma(component, middle, col);
    bottom_sample = pf_horizontal_chroma(component, bottom, col);
    return (top_sample + 2 * middle_sample + bottom_sample) / 4;
endfunction

// simple422to444() after yuv_444_422() and convertbits(), matching the
// reference codec_main.c order.  The filtered half-width samples are scaled
// first; odd full-width columns then average the two adjacent scaled samples.
function automatic int pf_simple422_upsampled_at(input int component, input int row, input int col);
    int left;
    int right;
    left = pf_scale_sample(pf_horizontal_chroma(component, row, col / 2));
    if ((col % 2) != 0 && col < PF_WIDTH - 1) begin
        right = pf_scale_sample(pf_horizontal_chroma(component, row, col / 2 + 1));
        return (left + right) >> 1;
    end
    return left;
endfunction

function automatic int pf_yuv_at(input int component, input int row, input int col);
    int value;
    if (component == 0) begin
        value = pf_rgb_yuv_at(0, row, col);
    end else if (DSC_NATIVE_420 != 0) begin
        value = pf_vertical_chroma(component, row, col);
    end else if (DSC_NATIVE_422 != 0) begin
        // Reference yuv_444_422(): 3-tap [0.25,0.5,0.25] float filter.
        value = pf_horizontal_chroma(component, row, col);
    end else if (DSC_SIMPLE_422 != 0) begin
        // Full-width simple422to444() output; already bit-depth converted.
        return pf_simple422_upsampled_at(component, row, col);
    end else begin
        value = pf_rgb_yuv_at(component, row, col);
    end
    return pf_scale_sample(value);
endfunction

function automatic int pf_ycocg_at(input int component, input int row, input int col);
    logic [2:0][PF_SAMPLE_BITS-1:0] rgb;
    int r;
    int g;
    int b;
    int co;
    int cg;
    int temporary;
    int y;
    int half;
    if (PF_RING) begin
        rgb = pf_rgb_pairs[pf_position(row, col)];
        r = int'(rgb[0]);
        g = int'(rgb[1]);
        b = int'(rgb[2]);
    end else if (PF_RGB_ROWS) begin
        r = int'(pf_rgb_line[PF_SAMPLE_BITS * (col % PF_BATCH) +: PF_SAMPLE_BITS]);
        g = int'(pf_rgb_line[PF_SAMPLE_BITS * (PF_BATCH + col % PF_BATCH) +: PF_SAMPLE_BITS]);
        b = int'(pf_rgb_line[PF_SAMPLE_BITS * (2 * PF_BATCH + col % PF_BATCH) +: PF_SAMPLE_BITS]);
    end else begin
        r = pf_raw_at(0, row, col);
        g = pf_raw_at(1, row, col);
        b = pf_raw_at(2, row, col);
    end
    half = 1 <<< (INPUT_BITS_PER_COMPONENT - 1);
    co = r - b;
    temporary = b + (co >>> 1);
    cg = g - temporary;
    y = temporary + (cg >>> 1);
    if (component == 0) return y;
    if (INPUT_BITS_PER_COMPONENT == 16) begin
        if (component == 1) return ((co + 1) >>> 1) + half > 65535 ? 65535 : ((co + 1) >>> 1) + half;
        return ((cg + 1) >>> 1) + half > 65535 ? 65535 : ((cg + 1) >>> 1) + half;
    end
    if (component == 1) return co + 2 * half;
    return cg + 2 * half;
endfunction

// Native420 packing occurs after all
// color/chroma/bit-depth operations, exactly as prepare_input_picture().
function automatic int pf_converted_at(input int component, input int row, input int col);
    if (DSC_CONVERT_RGB != 0) return pf_ycocg_at(component, row, col);
    if (DSC_NATIVE_420 != 0) begin
        case (component)
          0: return pf_yuv_at(0, row, 2 * col);
          1: return pf_yuv_at(0, row, 2 * col + 1);
          default: return pf_yuv_at((row % 2) == 0 ? 1 : 2, row / 2, col);
        endcase
    end
    return pf_yuv_at(component, row, col);
endfunction

// PopulateOrigLine uses the command accepted on this tick.
function automatic int pf_orig_value_cmd(input module_command_st command,
                                         input int component, input int index);
    int xstart;
    int ystart;
    int vpos;
    int picture_width;
    int last_position;
    int y_index;
    int source_component;
    int source_col;
    xstart = $signed(command.arg1);
    ystart = $signed(command.arg2);
    vpos = $signed(command.arg0);
    if (DSC_NATIVE_420 != 0 || DSC_NATIVE_422 != 0) xstart = xstart >>> 1;
    picture_width = DSC_NATIVE_420 ? PF_WIDTH / 2 : PF_WIDTH;
    if (DSC_NATIVE_422 != 0 && component >= 1 && component <= 2)
        picture_width = picture_width >> 1;
    if (DSC_NATIVE_422 != 0 && (component == 0 || component == 3))
        last_position = (picture_width < (xstart + MODEL_INTERNAL_WIDTH) * 2 ?
                         picture_width : (xstart + MODEL_INTERNAL_WIDTH) * 2) - 1;
    else
        last_position = (picture_width < xstart + MODEL_INTERNAL_WIDTH ?
                         picture_width : xstart + MODEL_INTERNAL_WIDTH) - 1;
    y_index = ystart + vpos;
    if (y_index >= PF_HEIGHT) return 1 <<< (MODEL_CPNT_DEPTH[component] - 1);
    if (y_index > PF_HEIGHT - 1) y_index = PF_HEIGHT - 1;
    if (PF_RGB_ROWS)
        return pf_ycocg_at(component, y_index,
            index < MODEL_INTERNAL_WIDTH ? index : MODEL_INTERNAL_WIDTH - 1);
    source_component = component;
    if (DSC_NATIVE_422 != 0) begin
        case (component)
          0: begin source_component = 0; source_col = (xstart + index) * 2; end
          1: begin source_component = 1; source_col = xstart + index; end
          2: begin source_component = 2; source_col = xstart + index; end
          default: begin source_component = 0; source_col = (xstart + index) * 2 + 1; end
        endcase
    end else begin
        source_col = xstart + index;
    end
    if (source_col > last_position) source_col = last_position;
    return pf_converted_at(source_component, y_index, source_col);
endfunction

// Left padding always reads zero. Only active planes and stored
// columns need storage. Fetch still publishes the entire row at once.
localparam int PF_LANES = 8;
always_ff @(posedge clk) begin
    if (!rst_n || (cmd.vld && cmd.rdy && cmd.data.opcode == 1)) begin
        pf_filling <= 0;
        pf_part <= 0;
    end else if (pf_load_row && PF_STREAM) begin
        pf_filling <= 1;
        pf_part <= 0;
    end else if (pf_filling) begin
        pf_part <= pf_part + 2'd1;
        if (pf_part == 3) pf_filling <= 0;
    end
end
// Fetching row y releases row y-1. Until then the fanout must hold back
// row y+1, even when one core gets ahead of its peer.
wire [31:0] pf_requested_y = cmd.data.arg2 + cmd.data.arg0;
wire [31:0] pf_required = PF_RING ? (pf_requested_y < PF_HEIGHT ?
    (pf_requested_y + 1) * (3 * PF_WIDTH) : PF_EXPECTED) : PF_EXPECTED;
wire pf_has_row = (!PF_RING && pf_is_prepared) ||
    int'(pf_received) + (pf_pixel_write ? 1 : 0) >= pf_required;
assign pf_load_row = cmd.vld && cmd.rdy && cmd.data.opcode == 8'd2 &&
    pf_has_row;
if (PF_DIRECT) begin : direct_reads
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            pf_line_valid <= 0;
            pf_limit <= 2 * 3 * PF_WIDTH;
            pf_line_cmd <= '0;
        end else if (pf_load_row) begin
            pf_line_cmd <= cmd.data;
            pf_line_valid <= 1;
            pf_limit <= (pf_requested_y + 2) * (3 * PF_WIDTH);
        end else if (cmd.vld && cmd.rdy && cmd.data.opcode == 8'd1)
            pf_line_valid <= 0;
    end
    for (genvar c = 0; c < 4; ++c) begin : unused_orig
        assign pf_orig[c] = '0;
    end
end else begin : staged_reads
assign pf_limit = PF_EXPECTED;
assign pf_line_valid = 0;
assign pf_line_cmd = '0;
for (genvar c = 0; c < 4; ++c) begin : plane
    if (c >= MODEL_NUM_COMPONENTS) begin : unused_plane
        assign pf_orig[c] = '0;
    end else begin : active_plane
        assign pf_orig[c][0 +: DERIVED_PADDING_LEFT] = '0;
    end
end
for (genvar b = DERIVED_PADDING_LEFT; b < PF_LINE_SAMPLES; b += PF_LANES) begin : orig_bank
    localparam int N = PF_LINE_SAMPLES-b < PF_LANES ? PF_LINE_SAMPLES-b : PF_LANES;
    logic [N-1:0][PF_ORIG_BITS-1:0] samples [0:MODEL_NUM_COMPONENTS-1];
    for (genvar c = 0; c < MODEL_NUM_COMPONENTS; ++c) begin : component
        logic [N-1:0][PF_ORIG_BITS-1:0] values;
        always_comb begin
            for (int i = 0; i < N; ++i)
                values[i] = PF_ORIG_BITS'(PF_STREAM ?
                    pf_ycocg_at(c, 0, b+i-DERIVED_PADDING_LEFT < 32 ? i : 7) :
                    pf_orig_value_cmd(cmd.data, c, b+i-DERIVED_PADDING_LEFT));
        end
        always_ff @(posedge clk)
            if (!rst_n || (cmd.vld && cmd.rdy && cmd.data.opcode == 8'd1))
                samples[c] <= '0;
            else if (PF_STREAM ? (pf_filling && pf_part == 2'((b-DERIVED_PADDING_LEFT)/8 < 3 ?
                      (b-DERIVED_PADDING_LEFT)/8 : 3)) : pf_load_row)
                samples[c] <= values;
        assign pf_orig[c][b +: N] = samples[c];
    end
end

end

`ifdef DSCE_FLAT_WINDOW
if (!PF_RING || INPUT_BITS_PER_COMPONENT != 8) begin : bad_packed_flat
    $error("packed flatness requires RGB888 in band storage");
end
// b + floor((r-b)/2) = floor((r+b)/2), also for odd negative differences.
// The second lifting step has the same identity. Pack Y, Co+256, Cg+256.
function automatic logic [31:0] pf_flat_word(input line_read_req_st request);
    int col, row;
    logic [2:0][7:0] rgb;
    logic [8:0] rb, gy, co, cg;
    if (!pf_line_valid || request.address < 16'(DERIVED_PADDING_LEFT) ||
        int'(request.address) >= PF_LINE_SAMPLES) return 0;
    col = int'(request.address) - DERIVED_PADDING_LEFT;
    if (col >= MODEL_SLICE_WIDTH) col = MODEL_SLICE_WIDTH - 1;
    row = int'(pf_line_cmd.arg2) + int'(pf_line_cmd.arg0);
    if (row >= PF_HEIGHT) return {5'd0,9'd256,9'd256,9'd128};
`ifdef DSCE_SHARED_ORIG
    rgb = pf_read_data;
`else
    rgb = pf_rgb_pairs[pf_position(row, int'(pf_line_cmd.arg1) + col)];
`endif
    rb = {1'b0,rgb[0]} + {1'b0,rgb[2]};
    gy = {1'b0,rgb[1]} + {1'b0,rb[8:1]};
    co = {1'b1,rgb[0]} - {1'b0,rgb[2]};
    cg = {1'b1,rgb[1]} - {1'b0,rb[8:1]};
    return {5'd0,cg,co,1'b0,gy[8:1]};
endfunction
`endif

function automatic logic [31:0] pf_sample(input line_read_req_st request);
    int component, address;
    component = int'(request.component);
    address = int'(request.address);
    if (component >= MODEL_NUM_COMPONENTS || address >= PF_LINE_SAMPLES ||
        address < DERIVED_PADDING_LEFT) return 0;
    if (PF_DIRECT) begin
        if (!pf_line_valid) return 0;
        return pf_orig_value_cmd(pf_line_cmd, component, address - DERIVED_PADDING_LEFT);
    end
    return 32'(pf_orig[component][address]);
endfunction

function automatic module_response_st pf_make_response(
    input module_command_st command,
    input logic [7:0] status,
    input logic [31:0] value0,
    input logic [31:0] value1
);
    module_response_st result;
    result = '0;
    result.slice_id = command.slice_id;
    result.group_id = command.group_id;
    result.opcode = command.opcode;
    result.status = status;
    result.value0 = value0;
    result.value1 = value1;
    return result;
endfunction

always_comb begin
    pixel.rdy = !PF_RING || int'(pf_received) < pf_limit;
    pf_pixel_write = pixel.vld && pixel.rdy && pixel.data.x < PF_WIDTH && pixel.data.y < PF_HEIGHT
                     && pixel.data.component < 3;

end
always_comb begin
    cmd.rdy = !pf_response_pending && !pf_filling;
    pf_response_comb = pf_make_response(cmd.data, 8'd2, 32'd0, 32'd0);
    pf_response_comb_valid = 1'b0;
    if (cmd.vld && cmd.rdy) begin
        case (cmd.data.opcode)
          8'd1: begin
            pf_response_comb = pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
            pf_response_comb_valid = 1'b1;
          end
          8'd2: begin
            if (!pf_has_row) begin
                pf_response_comb = pf_make_response(cmd.data, 8'd1,
                    int'(pf_received) + (pf_pixel_write ? 1 : 0), pf_required);
                pf_response_comb_valid = 1'b1;
            end else begin
                // Success is returned in the accepting tick, as handle() does
                // in Chronon; the bounded prepare/populate work commits here.
                pf_response_comb = pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
                pf_response_comb_valid = 1'b1;
            end
          end
          default: pf_response_comb_valid = 1'b1;
        endcase
    end
    resp.vld = pf_response_pending || pf_response_comb_valid;
    resp.data = pf_response_pending ? pf_response : pf_response_comb;

`ifdef DSCE_SHARED_ORIG
    // PQR and ICH each need at most three reads before the group can
    // advance. Flatness consumes the remaining slots. Reserve the response
    // register until both the synchronous read and its transfer complete.
    orig_req_pqr.rdy = pf_port_free && !pf_hold && !pf_pqr_pending && !pf_return[0];
    orig_req_ich.rdy = pf_port_free && !pf_hold && !pf_ich_pending && !pf_return[1] &&
                       !(orig_req_pqr.vld && orig_req_pqr.rdy);
`ifdef DSCE_FLAT_FLOW
    orig_req_flat.rdy = pf_port_free && !pf_hold &&
`else
    orig_req_flat.rdy = pf_port_free && !pf_flat_pending && !pf_return[2] &&
`endif
                        !(orig_req_pqr.vld && orig_req_pqr.rdy) &&
                        !(orig_req_ich.vld && orig_req_ich.rdy);
    pf_pick = orig_req_flat.data;
    if (orig_req_ich.vld && orig_req_ich.rdy) pf_pick = orig_req_ich.data;
    if (orig_req_pqr.vld && orig_req_pqr.rdy) pf_pick = orig_req_pqr.data;
`else
    orig_req_pqr.rdy = !pf_pqr_pending && !pf_filling;
    orig_req_ich.rdy = !pf_ich_pending && !pf_filling;
    orig_req_flat.rdy = !pf_flat_pending && !pf_filling;
`endif
    orig_resp_pqr.vld = pf_pqr_pending;
    orig_resp_ich.vld = pf_ich_pending;
    orig_resp_flat.vld = pf_flat_pending;
    orig_resp_pqr.data = pf_pqr_response;
    orig_resp_ich.data = pf_ich_response;
    orig_resp_flat.data = pf_flat_response;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        pf_response <= '0;
        pf_response_pending <= 1'b0;
        pf_is_prepared <= 1'b0;
        pf_received <= 0;
        pf_pqr_response <= '0;
        pf_ich_response <= '0;
        pf_flat_response <= '0;
        pf_pqr_pending <= 1'b0;
        pf_ich_pending <= 1'b0;
        pf_flat_pending <= 1'b0;
    end else begin
        if (pf_pixel_write) pf_received <= pf_received + 1;

        if (pf_pqr_pending && orig_resp_pqr.rdy) pf_pqr_pending <= 1'b0;
        if (pf_ich_pending && orig_resp_ich.rdy) pf_ich_pending <= 1'b0;
        if (pf_flat_pending && orig_resp_flat.rdy) pf_flat_pending <= 1'b0;
`ifdef DSCE_SHARED_ORIG
        if (pf_return[0]) begin
            pf_pqr_response.slice_id <= pf_saved.slice_id;
            pf_pqr_response.tag <= pf_saved.tag;
            pf_pqr_response.sample <= pf_flat_word(pf_saved);
            pf_pqr_pending <= 1;
        end
        if (pf_return[1]) begin
            pf_ich_response.slice_id <= pf_saved.slice_id;
            pf_ich_response.tag <= pf_saved.tag;
            pf_ich_response.sample <= pf_flat_word(pf_saved);
            pf_ich_pending <= 1;
        end
        if (pf_return[2] && !pf_hold) begin
            pf_flat_response.slice_id <= pf_saved.slice_id;
            pf_flat_response.tag <= pf_saved.tag;
            pf_flat_response.sample <= pf_flat_word(pf_saved);
            pf_flat_pending <= 1;
        end
`else
        if (orig_req_pqr.vld && orig_req_pqr.rdy) begin
            pf_pqr_response <= '0;
            pf_pqr_response.slice_id <= orig_req_pqr.data.slice_id;
            pf_pqr_response.tag <= orig_req_pqr.data.tag;
`ifdef DSCE_VECTOR_PQR
            pf_pqr_response.sample <= pf_flat_word(orig_req_pqr.data);
`else
            pf_pqr_response.sample <= pf_sample(orig_req_pqr.data);
`endif
            pf_pqr_pending <= 1'b1;
        end
        if (orig_req_ich.vld && orig_req_ich.rdy) begin
            pf_ich_response <= '0;
            pf_ich_response.slice_id <= orig_req_ich.data.slice_id;
            pf_ich_response.tag <= orig_req_ich.data.tag;
`ifdef DSCE_ICH_PIPE
            pf_ich_response.sample <= pf_flat_word(orig_req_ich.data);
`else
            pf_ich_response.sample <= pf_sample(orig_req_ich.data);
`endif
            pf_ich_pending <= 1'b1;
        end
        if (orig_req_flat.vld && orig_req_flat.rdy) begin
            pf_flat_response <= '0;
            pf_flat_response.slice_id <= orig_req_flat.data.slice_id;
            pf_flat_response.tag <= orig_req_flat.data.tag;
`ifdef DSCE_FLAT_WINDOW
            pf_flat_response.sample <= pf_flat_word(orig_req_flat.data);
`else
            pf_flat_response.sample <= pf_sample(orig_req_flat.data);
`endif
            pf_flat_pending <= 1'b1;
        end
`endif

        if (pf_response_pending && resp.rdy) pf_response_pending <= 1'b0;
        if (cmd.vld && cmd.rdy) begin
            if (cmd.data.opcode == 8'd1) begin
                pf_response <= pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
                pf_response_pending <= !resp.rdy;
            end else if (cmd.data.opcode == 8'd2) begin
                if (!pf_has_row) begin
                    pf_response <= pf_make_response(cmd.data, 8'd1,
                        int'(pf_received) + (pf_pixel_write ? 1 : 0), pf_required);
                    pf_response_pending <= !resp.rdy;
                end else begin
                    pf_is_prepared <= 1'b1;
                    pf_response <= pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
                    pf_response_pending <= !resp.rdy;
                end
            end else begin
                pf_response <= pf_make_response(cmd.data, 8'd2, 32'd0, 32'd0);
                pf_response_pending <= !resp.rdy;
            end
        end
    end
end
