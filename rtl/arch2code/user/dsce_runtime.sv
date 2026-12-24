// Runtime RGB888 CBR frame adapter. One accepted configuration owns all
// storage until its completion handshake. No frame reset is required.
import dsce_dsce_frame_package::*;
module dsce_runtime(
    input logic clk, rst_n,
    input logic config_vld, output logic config_rdy,
    input logic [31:0] config_data, // {height, width}
    input logic [7:0] config_id,
    input logic pixel_vld, output logic pixel_rdy,
`ifdef DSCE_RGB24
    input logic [23:0] pixel_sample,
`else
    input logic [7:0] pixel_sample,
`endif
    output logic dsc_vld, input logic dsc_rdy,
    output logic [63:0] dsc_data, output logic [7:0] dsc_keep,
    output logic dsc_last, status_vld, status_error, input logic status_rdy
);
import dsce_case_config_pkg::*;
if (DSC_PIC_WIDTH != 640 || DSC_PIC_HEIGHT != 8 || MODEL_SLICE_WIDTH != 320 ||
    MODEL_SLICE_HEIGHT != 8 || DSC_BITS_PER_COMPONENT != 8 || DSC_BITS_PER_PIXEL != 128 ||
    DSC_CHUNK_SIZE != 320 || DSC_VBR_ENABLE != 0 || DSC_CONVERT_RGB != 1 ||
    DSC_SIMPLE_422 != 0 || DSC_NATIVE_422 != 0 || DSC_NATIVE_420 != 0) begin : bad_package
    $error("Expected a 640x8 RGB888 8bpp CBR pair of 320x8 slices");
end
typedef enum logic [2:0] {IDLE, HEADER, LOAD, START, ENCODE, DRAIN, DONE} state_t;
state_t state;
logic [15:0] width, height;
logic [7:0] identifier;
logic [2:0] columns, col;
logic [15:0] band_y;
logic [2:0] row;
logic [5:0] word_x;
wire [15:0] w = config_data[15:0], h = config_data[31:16];
wire [2:0] ncols = (w <= 640) ? 2 : (w <= 960) ? 3 : (w <= 1280) ? 4 : (w <= 1600) ? 5 : 6;
wire last_band = band_y + 8 >= height;
logic [4:0] header_idx;
`ifdef DSCE_BAND_WORKERS
`ifdef DSCE_ROW_STREAM
`include "../user/runtime_rows.svh"
`else
`include "../user/runtime_stripes.svh"
`endif
`else
logic [1:0] pair_idx, component;
logic [10:0] x;
logic [4:0] skip;
logic [9:0] result_words;
`ifndef DSCE_RGB24
logic [7:0] source [0:46079];
`endif
logic [63:0] payload [0:1919];
logic feeding;
chunk_st beat;
status_st completion;
pixel_sample_st sample;
logic in_ready, out_valid, complete;
`ifndef DSCE_RGB24
wire [15:0] src_x = state == LOAD ? 16'(x) : 16'(pair_idx)*640 + 16'(x);
wire [15:0] clipped_x = src_x < width ? src_x : width-1;
wire [15:0] addr = 16'(row)*5760 + clipped_x*3 + 16'(component);
`endif
wire [2:0] dest_col = {pair_idx,beat.x[0]};
wire [10:0] wr = 11'(beat.y[2:0])*240 + 11'(dest_col)*40 + 11'(result_words % 40);
wire [10:0] rd = 11'(row)*240 + 11'(col)*40 + 11'(word_x);
`ifndef DSCE_RGB24
wire last_row = band_y + 16'(row) + 1 == height;
`endif
wire end_pair = 4'({pair_idx,1'b0}) + 2 >= 4'(columns);
`ifdef DSCE_RGB24
`include "../user/rgb24_bands.svh"
`else
always_comb begin
    sample = '0;
    sample.sample = band_y + 16'(row) >= height ? 16'd128 : 16'(source[addr]);
end

`endif
// Each slice is independently initialized. Only the inner engine sees
// reset between pairs. Neither input storage nor output slots are cleared.
dsce_frame_synth_top engine(
    .clk, .rst_n(rst_n && state == ENCODE),
    .pixel_in_vld(feeding && state == ENCODE), .pixel_in_data(sample), .pixel_in_rdy(in_ready),
    .config_write_vld(1'b0), .config_write_data('0), .config_write_rdy(),
    .dsc_out_vld(out_valid), .dsc_out_rdy(1'b1), .dsc_out_data(beat),
    .frame_status_vld(complete), .frame_status_rdy(1'b1), .frame_status_data(completion),
    .slice_status_c0_vld(), .slice_status_c0_data(), .slice_status_c0_rdy(1'b1),
    .slice_status_c1_vld(), .slice_status_c1_data(), .slice_status_c1_rdy(1'b1));

wire [63:0] drain_word = payload[rd];
`endif

function automatic logic [7:0] header_byte(input int i);
    case (i)
        0: return "D";
        1: return "S";
        2: return "C";
        3: return "F";
        5: return identifier;
        10: return height[15:8];
        11: return height[7:0];
        12: return width[15:8];
        13: return width[7:0];
        default: return i < 132 ? PPS_BYTES[i-4] : 8'd0;
    endcase
endfunction

// The row scheduler uses synchronous reset. Both sides ignore transfers
// on a reset edge. The registered state returns to IDLE on that edge,
// allowing a configuration on the first edge after reset is released.
`ifdef DSCE_ROW_STREAM
assign config_rdy = state == IDLE;
assign status_vld = state == DONE;
assign dsc_vld = state == HEADER || (state == DRAIN && readable[consumer]);
`else
assign config_rdy = rst_n && state == IDLE;
`ifndef DSCE_RGB24
assign pixel_rdy = rst_n && state == LOAD;
`endif
assign status_vld = rst_n && state == DONE;
assign dsc_vld = rst_n && (state == HEADER || state == DRAIN);
`endif
assign dsc_last = state == DRAIN && last_band && row == 7 && col+1 == columns && word_x == 39;
assign dsc_keep = state == HEADER && header_idx == 16 ? 8'h0f : 8'hff;
always_comb begin
    dsc_data = drain_word;
    if (state == HEADER)
        for (int i=0; i<8; i++) dsc_data[8*i+:8] = header_byte(int'(header_idx)*8+i);
end
always_ff @(posedge clk) begin
    if (!rst_n) begin
        state <= IDLE;
        status_error <= 0;
`ifndef DSCE_BAND_WORKERS
        feeding <= 0;
`endif
        col <= 0;
        word_x <= 0;
        row <= 0;
`ifdef DSCE_BAND_WORKERS
    end else if (running && |failed) begin
        state <= DONE;
        status_error <= 1;
`endif
    end else case (state)
        IDLE: if (config_vld) begin
            width <= w;
            height <= h;
            columns <= ncols;
            identifier <= config_id;
            band_y <= 0;
            header_idx <= 0;
            row <= 0;
`ifndef DSCE_BAND_WORKERS
            component <= 0;
            x <= 0;
`endif
            status_error <= 0;
            if (w < 640 || w > 1920 || h < 480 || h > 1080) begin
                status_error <= 1;
                state <= DONE;
            end else state <= HEADER;
        end
        HEADER: if (dsc_rdy) begin
            if (header_idx == 16) state <= LOAD;
            else header_idx <= header_idx + 1'b1;
        end
`ifdef DSCE_BAND_WORKERS
        LOAD: if (readable[consumer]) state <= DRAIN;
`ifdef DSCE_ROW_STREAM
        // Drain hidden padding and wait for every internal status before
        // releasing the worker, including on the final partial band.
        ENCODE: if (retire) begin
            band_y <= band_y + 8;
            state <= last_band ? DONE : LOAD;
        end
`endif
`else
`ifdef DSCE_RGB24
        LOAD: if (full[rd_bank]) begin
            pair_idx <= 0;
            state <= START;
        end
`else
        LOAD: if (pixel_vld) begin
            source[addr] <= pixel_sample;
            if (component != 2) component <= component + 1'b1;
            else begin
                component <= 0;
                if (16'(x)+1 < width) x <= x + 1'b1;
                else begin
                    x <= 0;
                    if (row == 7 || last_row) begin
                        pair_idx <= 0;
                        state <= START;
                    end else row <= row + 1'b1;
                end
            end
        end
`endif
        START: begin
            state <= ENCODE;
            feeding <= 1;
            skip <= 17;
            result_words <= 0;
            row <= 0;
            x <= 0;
            component <= 0;
        end
        ENCODE: begin
            if (feeding && in_ready) begin
                if (component != 2) component <= component + 1'b1;
                else begin
                    component <= 0;
                    if (x != 639) x <= x + 1'b1;
                    else begin
                        x <= 0;
                        if (row == 7) feeding <= 0;
                        else row <= row + 1'b1;
                    end
                end
            end
            if (out_valid) begin
                if (skip != 0) skip <= skip - 1'b1;
                else begin
                    if (dest_col < columns) payload[wr] <= beat.data;
                    result_words <= result_words + 1'b1;
                end
            end
            if (complete) begin
                if (completion.error != 0 || completion.done == 0 || result_words != 640 || feeding) begin
                    status_error <= 1;
                    state <= DONE;
                end else if (end_pair) begin
                    row <= 0;
                    word_x <= 0;
                    col <= 0;
                    state <= DRAIN;
                end else begin
                    pair_idx <= pair_idx + 1'b1;
                    state <= START;
                end
            end
        end
`endif
        DRAIN: if (dsc_vld && dsc_rdy) begin
            if (word_x != 39) word_x <= word_x + 1'b1;
            else begin
                word_x <= 0;
                if (col + 1 < columns) col <= col + 1'b1;
                else begin
                    col <= 0;
                    if (row != 7) row <= row + 1'b1;
                    else begin
                        row <= 0;
`ifdef DSCE_ROW_STREAM
                        state <= ENCODE;
`else
                        band_y <= band_y + 8;
                        state <= last_band ? DONE : LOAD;
`endif
                    end
                end
            end
        end
        DONE: if (status_rdy) state <= IDLE;
        default: state <= IDLE;
    endcase
end
endmodule
