// Fixed-frame, synthesizable counterpart of PixelFrontendUnit.  The raw frame
// is supplied entirely through pixel; conversion is performed once, after all
// width*height*3 samples have arrived, and original-line reads are then served
// independently on the three pending response ports.
import dsce_case_config_pkg::*;

localparam int PF_WIDTH = DSC_PIC_WIDTH;
localparam int PF_HEIGHT = DSC_PIC_HEIGHT;
localparam int PF_FRAME_PIXELS = PF_WIDTH * PF_HEIGHT;
localparam int PF_EXPECTED = PF_FRAME_PIXELS * 3;
localparam int PF_PACKED_WIDTH = DSC_NATIVE_420 ? PF_WIDTH / 2 : PF_WIDTH;
localparam int PF_LINE_SAMPLES = MODEL_INTERNAL_WIDTH + DERIVED_PADDING_LEFT + DERIVED_PADDING_RIGHT;
localparam int PF_ORIG_CAPACITY = 4111;
localparam logic [2:0] PF_IDLE = 3'd0;
localparam logic [2:0] PF_CONVERT = 3'd1;
localparam logic [2:0] PF_POPULATE = 3'd2;

// int storage preserves the signed YCoCg chroma range as well as 16bpc YUV.
int pf_raw [0:2][0:PF_FRAME_PIXELS-1];
int pf_prepared [0:2][0:PF_FRAME_PIXELS-1];
int pf_orig [0:3][0:PF_ORIG_CAPACITY-1];

logic [2:0] pf_state;
module_command_st pf_command;
module_response_st pf_response;
module_response_st pf_response_comb;
logic pf_response_pending;
logic pf_response_comb_valid;
logic pf_is_prepared;
int pf_received;
int pf_convert_component;
int pf_convert_x;
int pf_convert_y;
int pf_populate_component;
int pf_populate_index;

line_read_resp_st pf_pqr_response;
line_read_resp_st pf_ich_response;
line_read_resp_st pf_flat_response;
logic pf_pqr_pending;
logic pf_ich_pending;
logic pf_flat_pending;
logic pf_pixel_write;
integer pf_reset_component;
integer pf_reset_index;
integer pf_reset_x, pf_reset_y;

function automatic int pf_clamp(input int value, input int low, input int high);
    if (value < low) return low;
    if (value > high) return high;
    return value;
endfunction

function automatic int pf_raw_at(input int component, input int row, input int col);
    if (component < 0 || component > 2 || row < 0 || row >= PF_HEIGHT || col < 0 || col >= PF_WIDTH)
        return 0;
    return pf_raw[component][row * PF_WIDTH + col];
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
    int r;
    int g;
    int b;
    int co;
    int cg;
    int temporary;
    int y;
    int half;
    r = pf_raw_at(0, row, col);
    g = pf_raw_at(1, row, col);
    b = pf_raw_at(2, row, col);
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

// One output sample per CONVERT cycle.  native420 packing occurs after all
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

function automatic int pf_conversion_width(input int component);
    if (DSC_NATIVE_420 != 0) return PF_WIDTH / 2;
    // simple422 is upsampled back to full-width 4:4:4 before encoding; only
    // native422 keeps a half-width chroma plane in the prepared picture.
    if (DSC_CONVERT_RGB == 0 && DSC_NATIVE_422 != 0 && component != 0)
        return PF_WIDTH / 2;
    return PF_WIDTH;
endfunction

function automatic int pf_prepared_at(input int component, input int row, input int col);
    if (component < 0 || component > 2 || row < 0 || row >= PF_HEIGHT
        || col < 0 || col >= PF_PACKED_WIDTH)
        return 0;
    return pf_prepared[component][row * PF_PACKED_WIDTH + col];
endfunction

// PopulateOrigLine() for one component/index.  The explicit command argument
// lets the same-cycle acceptance path use cmd.data instead of the stale
// pf_command register that only updates at the next clock edge.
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

function automatic int pf_orig_value(input int component, input int index);
    return pf_orig_value_cmd(pf_command, component, index);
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
    pixel.rdy = 1'b1;
    pf_pixel_write = pixel.vld && pixel.data.x < PF_WIDTH && pixel.data.y < PF_HEIGHT
                     && pixel.data.component < 3;

    cmd.rdy = (pf_state == PF_IDLE) && !pf_response_pending;
    pf_response_comb = pf_make_response(cmd.data, 8'd2, 32'd0, 32'd0);
    pf_response_comb_valid = 1'b0;
    if ((pf_state == PF_IDLE) && cmd.vld && !pf_response_pending) begin
        case (cmd.data.opcode)
          8'd1: begin
            pf_response_comb = pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
            pf_response_comb_valid = 1'b1;
          end
          8'd2: begin
            if (!pf_is_prepared && (pf_received + (pf_pixel_write ? 1 : 0) != PF_EXPECTED)) begin
                pf_response_comb = pf_make_response(cmd.data, 8'd1,
                    pf_received + (pf_pixel_write ? 1 : 0), PF_EXPECTED);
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

    orig_req_pqr.rdy = (pf_state == PF_IDLE) && !pf_pqr_pending;
    orig_req_ich.rdy = (pf_state == PF_IDLE) && !pf_ich_pending;
    orig_req_flat.rdy = (pf_state == PF_IDLE) && !pf_flat_pending;
    orig_resp_pqr.vld = pf_pqr_pending;
    orig_resp_ich.vld = pf_ich_pending;
    orig_resp_flat.vld = pf_flat_pending;
    orig_resp_pqr.data = pf_pqr_response;
    orig_resp_ich.data = pf_ich_response;
    orig_resp_flat.data = pf_flat_response;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        pf_state <= PF_IDLE;
        pf_command <= '0;
        pf_response <= '0;
        pf_response_pending <= 1'b0;
        pf_is_prepared <= 1'b0;
        pf_received <= 0;
        pf_convert_component <= 0;
        pf_convert_x <= 0;
        pf_convert_y <= 0;
        pf_populate_component <= 0;
        pf_populate_index <= 0;
        pf_pqr_response <= '0;
        pf_ich_response <= '0;
        pf_flat_response <= '0;
        pf_pqr_pending <= 1'b0;
        pf_ich_pending <= 1'b0;
        pf_flat_pending <= 1'b0;
        for (pf_reset_component = 0; pf_reset_component < 4; ++pf_reset_component)
            for (pf_reset_index = 0; pf_reset_index < PF_ORIG_CAPACITY; ++pf_reset_index)
                pf_orig[pf_reset_component][pf_reset_index] <= 0;
    end else begin
        if (pf_pixel_write) begin
            pf_raw[pixel.data.component][pixel.data.y * PF_WIDTH + pixel.data.x] <= pixel.data.sample;
            pf_received <= pf_received + 1;
        end

        if (pf_pqr_pending && orig_resp_pqr.rdy) pf_pqr_pending <= 1'b0;
        if (pf_ich_pending && orig_resp_ich.rdy) pf_ich_pending <= 1'b0;
        if (pf_flat_pending && orig_resp_flat.rdy) pf_flat_pending <= 1'b0;
        if (orig_req_pqr.vld && orig_req_pqr.rdy) begin
            pf_pqr_response <= '0;
            pf_pqr_response.slice_id <= orig_req_pqr.data.slice_id;
            pf_pqr_response.tag <= orig_req_pqr.data.tag;
            if (orig_req_pqr.data.component < 4 && orig_req_pqr.data.address < PF_LINE_SAMPLES)
                pf_pqr_response.sample <= pf_orig[orig_req_pqr.data.component][orig_req_pqr.data.address];
            pf_pqr_pending <= 1'b1;
        end
        if (orig_req_ich.vld && orig_req_ich.rdy) begin
            pf_ich_response <= '0;
            pf_ich_response.slice_id <= orig_req_ich.data.slice_id;
            pf_ich_response.tag <= orig_req_ich.data.tag;
            if (orig_req_ich.data.component < 4 && orig_req_ich.data.address < PF_LINE_SAMPLES)
                pf_ich_response.sample <= pf_orig[orig_req_ich.data.component][orig_req_ich.data.address];
            pf_ich_pending <= 1'b1;
        end
        if (orig_req_flat.vld && orig_req_flat.rdy) begin
            pf_flat_response <= '0;
            pf_flat_response.slice_id <= orig_req_flat.data.slice_id;
            pf_flat_response.tag <= orig_req_flat.data.tag;
            if (orig_req_flat.data.component < 4 && orig_req_flat.data.address < PF_LINE_SAMPLES)
                pf_flat_response.sample <= pf_orig[orig_req_flat.data.component][orig_req_flat.data.address];
            pf_flat_pending <= 1'b1;
        end

        if (pf_response_pending && resp.rdy) pf_response_pending <= 1'b0;
        case (pf_state)
          PF_IDLE: begin
            if (cmd.vld && cmd.rdy) begin
                pf_command <= cmd.data;
                if (cmd.data.opcode == 8'd1) begin
                    for (pf_reset_component = 0; pf_reset_component < 4; ++pf_reset_component)
                        for (pf_reset_index = 0; pf_reset_index < PF_ORIG_CAPACITY; ++pf_reset_index)
                            pf_orig[pf_reset_component][pf_reset_index] <= 0;
                    pf_response <= pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
                    pf_response_pending <= !resp.rdy;
                end else if (cmd.data.opcode == 8'd2) begin
                    if (!pf_is_prepared && (pf_received + (pf_pixel_write ? 1 : 0) != PF_EXPECTED)) begin
                        pf_response <= pf_make_response(cmd.data, 8'd1,
                            pf_received + (pf_pixel_write ? 1 : 0), PF_EXPECTED);
                        pf_response_pending <= !resp.rdy;
                    end else begin
                        pf_is_prepared <= 1'b1;
                        if (!pf_is_prepared) begin
                            for (pf_reset_component = 0; pf_reset_component < 3; ++pf_reset_component)
                                for (pf_reset_y = 0; pf_reset_y < PF_HEIGHT; ++pf_reset_y)
                                    for (pf_reset_x = 0; pf_reset_x < PF_PACKED_WIDTH; ++pf_reset_x)
                                        if (pf_reset_x < pf_conversion_width(pf_reset_component))
                                            pf_prepared[pf_reset_component][pf_reset_y * PF_PACKED_WIDTH + pf_reset_x]
                                                <= pf_converted_at(pf_reset_component, pf_reset_y, pf_reset_x);
                        end
                        for (pf_reset_component = 0; pf_reset_component < MODEL_NUM_COMPONENTS; ++pf_reset_component)
                            for (pf_reset_index = 0; pf_reset_index < MODEL_INTERNAL_WIDTH + DERIVED_PADDING_RIGHT;
                                 ++pf_reset_index)
                                pf_orig[pf_reset_component][pf_reset_index + DERIVED_PADDING_LEFT]
                                    <= pf_orig_value_cmd(cmd.data, pf_reset_component, pf_reset_index);
                        pf_response <= pf_make_response(cmd.data, 8'd0, 32'd0, 32'd0);
                        pf_response_pending <= !resp.rdy;
                        pf_state <= PF_IDLE;
                    end
                end else begin
                    pf_response <= pf_make_response(cmd.data, 8'd2, 32'd0, 32'd0);
                    pf_response_pending <= !resp.rdy;
                end
            end
          end
          PF_CONVERT: begin
            pf_prepared[pf_convert_component][pf_convert_y * PF_PACKED_WIDTH + pf_convert_x]
                <= pf_converted_at(pf_convert_component, pf_convert_y, pf_convert_x);
            if (pf_convert_x + 1 == pf_conversion_width(pf_convert_component)) begin
                pf_convert_x <= 0;
                if (pf_convert_component == 2) begin
                    pf_convert_component <= 0;
                    if (pf_convert_y + 1 == PF_HEIGHT) begin
                        pf_convert_y <= 0;
                        pf_populate_component <= 0;
                        pf_populate_index <= 0;
                        pf_state <= PF_POPULATE;
                    end else begin
                        pf_convert_y <= pf_convert_y + 1;
                    end
                end else begin
                    pf_convert_component <= pf_convert_component + 1;
                end
            end else begin
                pf_convert_x <= pf_convert_x + 1;
            end
          end
          default: begin // PF_POPULATE
            pf_orig[pf_populate_component][pf_populate_index + DERIVED_PADDING_LEFT]
                <= pf_orig_value(pf_populate_component, pf_populate_index);
            if (pf_populate_index + 1 == MODEL_INTERNAL_WIDTH + DERIVED_PADDING_RIGHT) begin
                pf_populate_index <= 0;
                if (pf_populate_component + 1 == MODEL_NUM_COMPONENTS) begin
                    pf_populate_component <= 0;
                    pf_response <= pf_make_response(pf_command, 8'd0, 32'd0, 32'd0);
                    pf_response_pending <= 1'b1;
                    pf_state <= PF_IDLE;
                end else begin
                    pf_populate_component <= pf_populate_component + 1;
                end
            end else begin
                pf_populate_index <= pf_populate_index + 1;
            end
          end
        endcase
    end
end
