//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=frame_input__fanout_pixel
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_frame_input__fanout_pixel
module dsce_frame_input__fanout_pixel
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst in,
    rdy_vld_if.src out_0_pixel_sample_if,
    rdy_vld_if.src out_1_pixel_sample_if,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --frame_input__fanout_pixel-implementation
`include "../user/frame_input__fanout_pixel_impl.svh"
// USER_CODE_END --frame_input__fanout_pixel-implementation

endmodule: dsce_frame_input__fanout_pixel
