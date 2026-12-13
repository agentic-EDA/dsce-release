//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=slice_output
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_slice_output
module dsce_slice_output
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst recon,
    rdy_vld_if.dst chunk,
    rdy_vld_if.dst metadata,
    rdy_vld_if.src status,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --slice-output-cycle-implementation
`include "../user/slice_output_impl.svh"
// USER_CODE_END

endmodule: dsce_slice_output
