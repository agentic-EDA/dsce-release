// Test-only replacement for a 640x8 engine. Fold RGB into one check byte
// per pixel, and deliberately delay selected bands past their successors.
import dsce_dsce_frame_package::*;
module dsce_frame_synth_top(
    input logic clk, rst_n, pixel_in_vld,
    input pixel_sample_st pixel_in_data, output logic pixel_in_rdy,
    input logic config_write_vld, input config_word_st config_write_data, output logic config_write_rdy,
    output logic dsc_out_vld, output chunk_st dsc_out_data, input logic dsc_out_rdy,
    output logic frame_status_vld, output status_st frame_status_data, input logic frame_status_rdy,
    output logic slice_status_c0_vld, slice_status_c1_vld,
    output status_st slice_status_c0_data, slice_status_c1_data,
    input logic slice_status_c0_rdy, slice_status_c1_rdy
);
int count, beat, age, delay_count;
logic [7:0] fold;
logic [7:0] checks [0:5119];
wire [7:0] value = pixel_in_data.sample[7:0];
assign pixel_in_rdy = rst_n && count < 15360 && age%9 != 5;
assign dsc_out_vld = rst_n && count == 15360 && delay_count == 0 && beat<657;
assign frame_status_vld = rst_n && beat==657;
always_comb begin
    config_write_rdy = 0;
    slice_status_c0_vld = 0;
    slice_status_c1_vld = 0;
    slice_status_c0_data = '0;
    slice_status_c1_data = '0;
    frame_status_data = '0;
    frame_status_data.done = 1;
    dsc_out_data = '0;
    if (beat >= 17 && beat < 657) begin
        dsc_out_data.x = 16'(((beat-17)/40)%2);
        dsc_out_data.y = 16'((beat-17)/80);
        for (int i=0; i<8; ++i)
            dsc_out_data.data[i*8+:8] = checks[(beat-17)*8+i];
    end
end
always_ff @(posedge clk) begin
    if (!rst_n) begin
        count <= 0;
        beat <= 0;
        age <= 0;
        delay_count <= 0;
    end else begin
        age <= age + 1;
        if (pixel_in_rdy && pixel_in_vld) begin
            case (count%3)
                0: fold <= value;
                1: fold <= fold + 8'(value*3);
                2: checks[count/3] <= fold + 8'(value*5);
            endcase
            if (count == 0 && value[1:0] == 0) delay_count <= 48000;
            count <= count+1;
        end
        if (count == 15360 && delay_count>0) delay_count <= delay_count-1;
        if (dsc_out_vld && dsc_out_rdy) beat <= beat+1;
    end
end
endmodule
