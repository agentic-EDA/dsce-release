//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=frame_input
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_frame_input
module dsce_frame_input
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.src pixel,
    rdy_vld_if.dst task_port,
    rdy_vld_if.dst pixel_in,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --frame_input-implementation
`include "../user/frame_input_impl.svh"
// USER_CODE_END --frame_input-implementation

endmodule: dsce_frame_input
