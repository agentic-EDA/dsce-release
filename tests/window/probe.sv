import dsce_dsce_frame_package::*;
module probe(input logic clk,rst_n,pixel_vld,ready,input logic [7:0] sample,
    output logic pixel_rdy,valid,done,failed,output logic [63:0] data,
    output logic [7:0] keep,last, output int prev_reads, flat_reads, ich_busy, flat_busy);
pixel_sample_st pixel;
chunk_st beat;
status_st status;
always_comb begin
    pixel='0;
    pixel.sample=16'(sample);
end
dsce_frame_synth_top u(.clk,.rst_n,.pixel_in_vld(pixel_vld),.pixel_in_data(pixel),.pixel_in_rdy(pixel_rdy),
    .config_write_vld(1'b0),.config_write_data('0),.config_write_rdy(),
    .dsc_out_vld(valid),.dsc_out_rdy(ready),.dsc_out_data(beat),
    .frame_status_vld(done),.frame_status_data(status),.frame_status_rdy(1'b1),
    .slice_status_c0_vld(),.slice_status_c0_data(),.slice_status_c0_rdy(1'b1),
    .slice_status_c1_vld(),.slice_status_c1_data(),.slice_status_c1_rdy(1'b1));
assign data=beat.data;
assign keep=beat.byte_enable;
assign last=beat.last;
assign failed=status.error!=0 || status.done==0;
always_ff @(posedge clk)
    if(!rst_n) begin
        prev_reads<=0; flat_reads<=0; ich_busy<=0; flat_busy<=0;
    end else begin
        if(u.dut.line_req_1.vld && u.dut.line_req_1.rdy &&
           u.dut.line_req_1.data.tag==1) prev_reads<=prev_reads+1;
        if(u.dut.orig_req_2.vld && u.dut.orig_req_2.rdy)
            flat_reads<=flat_reads+1;
        if(!u.dut.cmd_ich_0__channel.rdy) ich_busy<=ich_busy+1;
        if(u.dut.flatness_c0_i0.flat_active) flat_busy<=flat_busy+1;
    end
endmodule
