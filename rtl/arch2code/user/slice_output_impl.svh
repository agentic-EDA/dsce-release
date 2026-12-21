// User-owned SliceOutput implementation.  Included inside dsce_slice_output.
// The generated case package is the only source of format and geometry constants.
import dsce_case_config_pkg::*;

localparam int SLICE_OUT_HEIGHT = MODEL_SLICE_HEIGHT;
localparam int SLICE_OUT_WIDTH = MODEL_INTERNAL_WIDTH;
localparam int SLICE_OUT_COMPONENTS = MODEL_NUM_COMPONENTS;
localparam int SLICE_RECON_WIDTH = DSC_NATIVE_422 ? 2 * SLICE_OUT_WIDTH : SLICE_OUT_WIDTH;

logic [15:0] slice_chunk_sizes [0:SLICE_OUT_HEIGHT-1];
logic [31:0] slice_recon_line [0:3][0:SLICE_OUT_WIDTH-1];

// Reconstruction is architectural state but the frozen interface has no recon
// output.  Keep the committed, native-format slice store for a future parent
// read port without inventing one in the generated interface.
/* verilator lint_off UNUSEDSIGNAL */
logic [31:0] slice_recon_store [0:3][0:SLICE_OUT_HEIGHT-1][0:SLICE_RECON_WIDTH-1];
/* verilator lint_on UNUSEDSIGNAL */

module_response_st slice_response;
module_response_st slice_init_response;
module_response_st slice_resp_comb;
module_command_st slice_commit_command;
logic slice_response_pending;
logic slice_status_pending;
logic slice_initialized;
logic slice_completion_finalized;
logic slice_commit_active;
logic [15:0] slice_id_reg;
logic [31:0] slice_xstart, slice_ystart;
logic [31:0] slice_post_mux_bits;
logic [7:0] slice_error;
logic [31:0] slice_compressed_count;
logic [31:0] slice_metadata_count;
logic [31:0] slice_commit_x;
logic [31:0] slice_commit_component;
integer sc_c, sc_x;


function automatic int unsigned slice_count_enabled(input logic [7:0] enable);
    int lane;
    begin
        slice_count_enabled = 0;
        for (lane = 0; lane < 8; ++lane)
            if (enable[lane]) slice_count_enabled = slice_count_enabled + 1;
    end
endfunction

function automatic logic [31:0] slice_vbr_accum_bytes;
    int row;
    begin
        slice_vbr_accum_bytes = 0;
        for (row = 0; row < SLICE_OUT_HEIGHT - 1; ++row)
            slice_vbr_accum_bytes = slice_vbr_accum_bytes + slice_chunk_sizes[row];
    end
endfunction

function automatic logic [31:0] slice_recon_convert(
    input integer component,
    input integer y_value,
    input integer co_value,
    input integer cg_value
);
    integer co, cg, t, r, g, b, half, maximum;
    begin
        if (DSC_CONVERT_RGB == 0) begin
            case (component)
              0: slice_recon_convert = y_value;
              1: slice_recon_convert = co_value;
              default: slice_recon_convert = cg_value;
            endcase
        end else begin
            half = 1 << (DSC_BITS_PER_COMPONENT - 1);
            maximum = (1 << DSC_BITS_PER_COMPONENT) - 1;
            if (DSC_BITS_PER_COMPONENT == 16) begin
                co = (co_value - half) <<< 1;
                cg = (cg_value - half) <<< 1;
            end else begin
                co = co_value - 2 * half;
                cg = cg_value - 2 * half;
            end
            t = y_value - (cg >>> 1);
            g = cg + t;
            b = t - (co >>> 1);
            r = co + b;
            case (component)
              0: slice_recon_convert = r < 0 ? 0 : (r > maximum ? maximum : r);
              1: slice_recon_convert = g < 0 ? 0 : (g > maximum ? maximum : g);
              default: slice_recon_convert = b < 0 ? 0 : (b > maximum ? maximum : b);
            endcase
        end
    end
endfunction

function automatic module_response_st slice_make_response(
    input module_command_st request,
    input logic [31:0] value0,
    input logic [31:0] value1,
    input logic [31:0] value2,
    input logic [7:0] response_status
);
    module_response_st result;
    begin
        result = '0;
        result.slice_id = request.slice_id;
        result.group_id = request.group_id;
        result.opcode = request.opcode;
        result.status = response_status;
        result.value0 = value0;
        result.value1 = value1;
        result.value2 = value2;
        slice_make_response = result;
    end
endfunction

// Chronon drains chunk/metadata before it handles the command, so a chunk or
// metadata accepted on the command tick is visible to the retry response.
logic [31:0] slice_compressed_eff;
logic [31:0] slice_metadata_eff;

always_comb begin
    chunk.rdy = rst_n;
    metadata.rdy = rst_n;
    recon.rdy = rst_n;
    cmd.rdy = rst_n && !slice_response_pending && !slice_commit_active;
    slice_compressed_eff = slice_compressed_count +
                           ((chunk.vld && chunk.rdy) ?
                            slice_count_enabled(chunk.data.byte_enable) : 32'd0);
    slice_metadata_eff = slice_metadata_count +
                         ((metadata.vld && metadata.rdy) ? 32'd1 : 32'd0);

    resp.vld = rst_n && (slice_response_pending ||
                         (cmd.vld && cmd.rdy && cmd.data.opcode <= 8'd3));
    slice_init_response = slice_make_response(cmd.data, 0, 0, 0, slice_status_pending ? 1 : 0);
    slice_resp_comb = slice_make_response(cmd.data, 0, 0, 0, 2);
    if (cmd.data.opcode == 8'd1) begin
        slice_resp_comb = slice_make_response(cmd.data, 0, 0, 0,
                                              slice_status_pending ? 1 : 0);
    end else if (cmd.data.opcode == 8'd2) begin
        slice_resp_comb = slice_make_response(cmd.data, 0, 0, 0, 0);
    end else if (cmd.data.opcode == 8'd3) begin
        if (slice_completion_finalized) begin
            if (cmd.data.slice_id == slice_id_reg && cmd.data.arg0 == slice_post_mux_bits)
                slice_resp_comb = slice_make_response(cmd.data, SLICE_OUT_HEIGHT,
                                                      slice_post_mux_bits, 0, 0);
            else if (slice_status_pending)
                slice_resp_comb = slice_make_response(cmd.data, 0, 0, 0, 1);
        end else if (slice_compressed_eff < ((cmd.data.arg0 + 7) >> 3) ||
                     slice_metadata_eff < SLICE_OUT_HEIGHT) begin
            slice_resp_comb = slice_make_response(cmd.data, slice_compressed_eff,
                                                  slice_metadata_eff, 0, 1);
        end else begin
            slice_resp_comb = slice_make_response(cmd.data, SLICE_OUT_HEIGHT,
                                                  cmd.data.arg0, 0, 0);
        end
    end
    resp.data = slice_response_pending ? slice_response : slice_resp_comb;

    status.vld = rst_n && slice_status_pending;
    status.data = '0;
    status.data.slice_id = slice_id_reg;
    status.data.done = 8'd1;
    status.data.error = slice_error;
    status.data.post_mux_bits = slice_post_mux_bits;
end

// Synchronous active-low reset.  RAM contents are deliberately not reset;
// counters and valid state prevent consumption of stale entries.
always_ff @(posedge clk) begin
    if (!rst_n) begin
        slice_response <= '0;
        slice_commit_command <= '0;
        slice_response_pending <= 1'b0;
        slice_status_pending <= 1'b0;
        slice_initialized <= 1'b0;
        slice_completion_finalized <= 1'b0;
        slice_commit_active <= 1'b0;
        slice_id_reg <= '0;
        slice_xstart <= '0;
        slice_ystart <= '0;
        slice_post_mux_bits <= '0;
        slice_error <= '0;
        slice_compressed_count <= '0;
        slice_metadata_count <= '0;
        slice_commit_x <= '0;
        slice_commit_component <= '0;
    end else begin
        if (resp.vld && resp.rdy) slice_response_pending <= 1'b0;
        if (status.vld && status.rdy) slice_status_pending <= 1'b0;

        if (chunk.vld && chunk.rdy)
            slice_compressed_count <= slice_compressed_count +
                                      slice_count_enabled(chunk.data.byte_enable);

        if (metadata.vld && metadata.rdy) begin
            if (slice_metadata_count < SLICE_OUT_HEIGHT) begin
                slice_chunk_sizes[slice_metadata_count] <= metadata.data.size;
                slice_metadata_count <= slice_metadata_count + 1;
            end else begin
                // The C model has an unbounded vector.  The hardware bound is
                // explicit: excess metadata is an error, never silent aliasing.
                slice_error <= 8'd2;
                slice_metadata_count <= slice_metadata_count + 1;
            end
        end

        if (recon.vld && recon.rdy) begin
            if (recon.data.component < 4 && recon.data.x < SLICE_OUT_WIDTH)
                slice_recon_line[recon.data.component][recon.data.x] <= recon.data.sample;
        end

        if (slice_commit_active) begin
            // One component/sample is committed per cycle.  Native 4:2:2
            // places components 0/3 in alternating luma positions and 1/2 in
            // chroma planes, exactly as subc_slice_write_recon_line().
            if (slice_commit_command.arg0 < SLICE_OUT_HEIGHT &&
                slice_ystart + slice_commit_command.arg0 < DSC_PIC_HEIGHT) begin
                if (DSC_NATIVE_422) begin
                    if ((slice_xstart >> 1) + slice_commit_x < (DSC_PIC_WIDTH >> 1)) begin
                        case (slice_commit_component)
                          0: slice_recon_store[0][slice_commit_command.arg0][2*slice_commit_x] <=
                                 slice_recon_convert(0, slice_recon_line[0][slice_commit_x],
                                                     slice_recon_line[1][slice_commit_x],
                                                     slice_recon_line[2][slice_commit_x]);
                          1: slice_recon_store[1][slice_commit_command.arg0][slice_commit_x] <=
                                 slice_recon_convert(1, slice_recon_line[0][slice_commit_x],
                                                     slice_recon_line[1][slice_commit_x],
                                                     slice_recon_line[2][slice_commit_x]);
                          2: slice_recon_store[2][slice_commit_command.arg0][slice_commit_x] <=
                                 slice_recon_convert(2, slice_recon_line[0][slice_commit_x],
                                                     slice_recon_line[1][slice_commit_x],
                                                     slice_recon_line[2][slice_commit_x]);
                          3: slice_recon_store[0][slice_commit_command.arg0][2*slice_commit_x+1] <=
                                 slice_recon_line[3][slice_commit_x];
                          default: slice_error <= 8'd2;
                        endcase
                    end
                end else if (DSC_NATIVE_420) begin
                    if ((slice_xstart >> 1) + slice_commit_x < (DSC_PIC_WIDTH >> 1))
                        slice_recon_store[slice_commit_component][slice_commit_command.arg0]
                                         [slice_commit_x] <=
                            slice_recon_convert(slice_commit_component,
                                slice_recon_line[0][slice_commit_x],
                                slice_recon_line[1][slice_commit_x],
                                slice_recon_line[2][slice_commit_x]);
                end else begin
                    if (slice_xstart + slice_commit_x < DSC_PIC_WIDTH)
                        slice_recon_store[slice_commit_component][slice_commit_command.arg0]
                                         [slice_commit_x] <=
                            slice_recon_convert(slice_commit_component,
                                slice_recon_line[0][slice_commit_x],
                                slice_recon_line[1][slice_commit_x],
                                slice_recon_line[2][slice_commit_x]);
                end
            end

            if (slice_commit_component + 1 >= SLICE_OUT_COMPONENTS) begin
                slice_commit_component <= 0;
                if (slice_commit_x + 1 >= SLICE_OUT_WIDTH) begin
                    slice_commit_active <= 1'b0;
                    slice_response <= slice_make_response(slice_commit_command, 0, 0, 0, 0);
                    slice_response_pending <= 1'b1;
                end else begin
                    slice_commit_x <= slice_commit_x + 1;
                end
            end else begin
                slice_commit_component <= slice_commit_component + 1;
            end
        end

        if (cmd.vld && cmd.rdy) begin
            // Defaults are overwritten by each accepted command below.
            slice_response <= slice_make_response(cmd.data, 0, 0, 0, 2);
            slice_response_pending <= 1'b1;

            if (cmd.data.opcode == 1) begin
                if (slice_status_pending) begin
                    slice_response <= slice_make_response(cmd.data, 0, 0, 0, 1);
                end else begin
                    slice_response <= slice_make_response(cmd.data, 0, 0, 0, 0);
                    slice_id_reg <= cmd.data.slice_id;
                    slice_xstart <= cmd.data.arg0;
                    slice_ystart <= cmd.data.arg1;
                    slice_post_mux_bits <= 0;
                    slice_error <= 0;
                    slice_compressed_count <= 0;
                    slice_metadata_count <= 0;
                    slice_status_pending <= 1'b0;
                    slice_initialized <= 1'b1;
                    slice_completion_finalized <= 1'b0;
                    slice_response_pending <= !resp.rdy;
                end
            end else if (!slice_initialized) begin
                slice_response <= slice_make_response(cmd.data, 0, 0, 0, 2);
            end else if (cmd.data.opcode == 2) begin
                slice_commit_command <= cmd.data;
                slice_commit_x <= 0;
                slice_commit_component <= 0;
                slice_commit_active <= 1'b0;
                // Only the simulation wrapper observes the private image array.
                // Keep recon handshakes and the response in the synthesized circuit.
`ifndef DSCE_NO_RECON_PROBE
                for (sc_c = 0; sc_c < SLICE_OUT_COMPONENTS; ++sc_c) begin
                    for (sc_x = 0; sc_x < SLICE_OUT_WIDTH; ++sc_x) begin
                        if (DSC_NATIVE_422) begin
                            if ((cmd.data.arg0 < SLICE_OUT_HEIGHT) &&
                                (slice_ystart + cmd.data.arg0 < DSC_PIC_HEIGHT) &&
                                ((slice_xstart >> 1) + sc_x < (DSC_PIC_WIDTH >> 1))) begin
                                case (sc_c)
                                  0: slice_recon_store[0][cmd.data.arg0][2*sc_x] <=
                                         slice_recon_convert(0, slice_recon_line[0][sc_x],
                                             slice_recon_line[1][sc_x], slice_recon_line[2][sc_x]);
                                  1: slice_recon_store[1][cmd.data.arg0][sc_x] <=
                                         slice_recon_convert(1, slice_recon_line[0][sc_x],
                                             slice_recon_line[1][sc_x], slice_recon_line[2][sc_x]);
                                  2: slice_recon_store[2][cmd.data.arg0][sc_x] <=
                                         slice_recon_convert(2, slice_recon_line[0][sc_x],
                                             slice_recon_line[1][sc_x], slice_recon_line[2][sc_x]);
                                  3: slice_recon_store[0][cmd.data.arg0][2*sc_x+1] <=
                                         slice_recon_line[3][sc_x];
                                  default: begin end
                                endcase
                            end
                        end else if (DSC_NATIVE_420) begin
                            if ((cmd.data.arg0 < SLICE_OUT_HEIGHT) &&
                                (slice_ystart + cmd.data.arg0 < DSC_PIC_HEIGHT) &&
                                ((slice_xstart >> 1) + sc_x < (DSC_PIC_WIDTH >> 1)))
                                slice_recon_store[sc_c][cmd.data.arg0][sc_x] <=
                                    slice_recon_convert(sc_c, slice_recon_line[0][sc_x],
                                        slice_recon_line[1][sc_x], slice_recon_line[2][sc_x]);
                        end else begin
                            if ((cmd.data.arg0 < SLICE_OUT_HEIGHT) &&
                                (slice_ystart + cmd.data.arg0 < DSC_PIC_HEIGHT) &&
                                (slice_xstart + sc_x < DSC_PIC_WIDTH))
                                slice_recon_store[sc_c][cmd.data.arg0][sc_x] <=
                                    slice_recon_convert(sc_c, slice_recon_line[0][sc_x],
                                        slice_recon_line[1][sc_x], slice_recon_line[2][sc_x]);
                        end
                    end
                end
`endif
                slice_response <= slice_make_response(cmd.data, 0, 0, 0, 0);
                slice_response_pending <= !resp.rdy;
            end else if (cmd.data.opcode == 3) begin
                if (slice_completion_finalized) begin
                    if (cmd.data.slice_id == slice_id_reg &&
                        cmd.data.arg0 == slice_post_mux_bits) begin
                        slice_response <= slice_make_response(
                            cmd.data, SLICE_OUT_HEIGHT, slice_post_mux_bits, 0, 0);
                    end else if (slice_status_pending) begin
                        slice_response <= slice_make_response(cmd.data, 0, 0, 0, 1);
                    end else begin
                        slice_response <= slice_make_response(cmd.data, 0, 0, 0, 2);
                    end
                end else if (slice_compressed_eff < ((cmd.data.arg0 + 7) >> 3) ||
                             slice_metadata_eff < SLICE_OUT_HEIGHT) begin
                    slice_response <= slice_make_response(
                        cmd.data, slice_compressed_eff, slice_metadata_eff, 0, 1);
                end else begin
                    if (DSC_VBR_ENABLE) begin
                        if ((cmd.data.arg0 >> 3) > slice_vbr_accum_bytes())
                            slice_chunk_sizes[SLICE_OUT_HEIGHT-1] <=
                                (cmd.data.arg0 >> 3) - slice_vbr_accum_bytes();
                        else
                            slice_chunk_sizes[SLICE_OUT_HEIGHT-1] <= 0;
                    end
                    slice_post_mux_bits <= cmd.data.arg0;
                    slice_completion_finalized <= 1'b1;
                    slice_status_pending <= 1'b1;
                    slice_response <= slice_make_response(
                        cmd.data, SLICE_OUT_HEIGHT, cmd.data.arg0, 0, 0);
                end
            end
            if (resp.rdy) slice_response_pending <= 1'b0;
            else slice_response_pending <= 1'b1;
        end
    end
end
