// External samples replace the Chronon PPM file source.  The accepted stream
// is RGB component-interleaved raster order; coordinates and slice numbering
// are regenerated exactly as FrameInputUnit does from its linear index.
import dsce_case_config_pkg::*;

// Only an accepted component advances the raster.  The terminal row
// (y == height) holds ready/valid low until synchronous reset.
logic [1:0] frame_input_component;
logic [15:0] frame_input_x, frame_input_y;
logic frame_input_active;
pixel_sample_st frame_input_pixel_data;

always_comb begin
    frame_input_active = (int'(frame_input_y) < SLICE_GRID_PIC_HEIGHT);

    pixel_in.rdy = frame_input_active && pixel.rdy;
    pixel.vld = frame_input_active && pixel_in.vld;
    frame_input_pixel_data = '0;
    frame_input_pixel_data.slice_id = ((int'(frame_input_y) / SLICE_GRID_SLICE_HEIGHT) * SLICE_GRID_SLICES_PER_LINE)
                          + (int'(frame_input_x) / SLICE_GRID_SLICE_WIDTH);
    frame_input_pixel_data.x = frame_input_x[15:0];
    frame_input_pixel_data.y = frame_input_y[15:0];
    frame_input_pixel_data.component = {6'd0, frame_input_component};
    frame_input_pixel_data.sample = pixel_in.data.sample;
    pixel.data = frame_input_pixel_data;
    task_port.rdy = 1'b1;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        frame_input_component <= 0;
        frame_input_x <= 0;
        frame_input_y <= 0;
    end else if (pixel.vld && pixel.rdy) begin
        if (frame_input_component != 2) begin
            frame_input_component <= frame_input_component + 1'b1;
        end else begin
            frame_input_component <= 0;
            if (int'(frame_input_x) == SLICE_GRID_PIC_WIDTH - 1) begin
                frame_input_x <= 0;
                frame_input_y <= frame_input_y + 1'b1;
            end else begin
                frame_input_x <= frame_input_x + 1'b1;
            end
        end
    end
end
