//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=config__fanout_config_read_response
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_config__fanout_config_read_response
module dsce_config__fanout_config_read_response
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst in,
    rdy_vld_if.src out_0_config_word_if,
    rdy_vld_if.src out_1_config_word_if,
    rdy_vld_if.src out_2_config_word_if,
    rdy_vld_if.src out_3_config_word_if,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --config__fanout_config_read_response-implementation
`include "../user/config__fanout_config_read_response_impl.svh"
// USER_CODE_END --config__fanout_config_read_response-implementation

endmodule: dsce_config__fanout_config_read_response
