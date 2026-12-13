//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=frame_output
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_frame_output
module dsce_frame_output
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
#(
    parameter int unsigned STALL_MODULUS = 32'h0000_0000,
    parameter int unsigned STALL_SEED = 32'h0000_0000
)
(
    rdy_vld_if.dst chunk_c0,
    rdy_vld_if.dst metadata_c0,
    rdy_vld_if.dst status_c0,
    rdy_vld_if.dst chunk_c1,
    rdy_vld_if.dst metadata_c1,
    rdy_vld_if.dst status_c1,
    rdy_vld_if.dst task_port,
    rdy_vld_if.src dsc_out,
    rdy_vld_if.src status,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --frame-output-cycle-implementation
`include "../user/frame_output_impl.svh"
// USER_CODE_END

endmodule: dsce_frame_output
