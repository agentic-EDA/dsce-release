// Drive the complete active raster. Source coordinates are deliberately invalid.
import dsce_case_config_pkg::*;
import dsce_dsce_frame_package::*;
module raster_test;
    logic clk = 0, rst_n = 0;
    rdy_vld_if #(pixel_sample_st) pixel(), pixel_in();
    rdy_vld_if #(config_word_st) task_port();
    dsce_frame_input dut(.*);

    task automatic tick;
        #1; clk = 1; #1; clk = 0; #1;
    endtask

    initial begin
        int samples, slice;
        samples = 0;
        task_port.data = '0;
        task_port.vld = 0;
        pixel_in.data = '1;
        pixel_in.vld = 0;
        pixel.rdy = 1;
        tick();
        rst_n = 1;
        for (int y = 0; y < DSC_PIC_HEIGHT; y++)
            for (int x = 0; x < DSC_PIC_WIDTH; x++)
                for (int c = 0; c < 3; c++) begin
                    slice = (y / DSC_SLICE_HEIGHT) *
                        ((DSC_PIC_WIDTH + DSC_SLICE_WIDTH - 1) / DSC_SLICE_WIDTH) + x / DSC_SLICE_WIDTH;
                    pixel_in.data.sample = 16'(samples);
                    pixel_in.vld = 1;
                    if (samples % 257 == 0) begin
                        pixel.rdy = 0;
                        #1;
                        if (pixel_in.rdy || !pixel.vld) $fatal(1, "stall handshake");
                        tick();
                        pixel.rdy = 1;
                    end
                    #1;
                    if (!pixel_in.rdy || !pixel.vld || pixel.data.x != 16'(x) ||
                        pixel.data.y != 16'(y) || pixel.data.component != 8'(c) ||
                        pixel.data.slice_id != 16'(slice) || pixel.data.sample != 16'(samples))
                        $fatal(1, "bad raster sample %0d", samples);
                    tick();
                    samples++;
                end
        if (pixel.vld || pixel_in.rdy || slice + 1 != SLICE_GRID_SLICE_COUNT)
            $fatal(1, "wrong frame boundary");
        $display("PASS raster=%0dx%0d samples=%0d slices=%0d", DSC_PIC_WIDTH, DSC_PIC_HEIGHT,
                 samples, slice + 1);
        $finish;
    end
endmodule
