// Case-fixed configuration source.  PPS byte 1 is the PPS identifier emitted
// by ConfigUnit; the geometry fields use the same validated case package.
import dsce_case_config_pkg::*;

logic geometry_sent;
config_word_st config_response_data;

always_comb begin
    config_response_data = '0;
    config_response_data.config_id = PPS_BYTES[1];
    config_response_data.field_index = 8'd0;
    config_response_data.data = {DSC_PIC_HEIGHT[15:0], DSC_PIC_WIDTH[15:0]};
    config_read_response.vld = !geometry_sent;
    config_read_response.data = config_response_data;
    config_write.rdy = 1'b1;
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        geometry_sent <= 1'b0;
    end else if (config_read_response.vld && config_read_response.rdy) begin
        geometry_sent <= 1'b1;
    end
end
