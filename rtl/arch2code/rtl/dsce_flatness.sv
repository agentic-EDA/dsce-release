//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=flatness
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_flatness
module dsce_flatness
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst qp,
    rdy_vld_if.src orig_req,
    rdy_vld_if.dst orig_resp,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --flatness-cycle-implementation
`include "../user/flatness_impl.svh"
// USER_CODE_END

endmodule: dsce_flatness
