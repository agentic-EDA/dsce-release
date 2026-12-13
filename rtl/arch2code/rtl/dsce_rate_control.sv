//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=rate_control
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_rate_control
module dsce_rate_control
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.src qp,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --rate-control-cycle-implementation
`include "../user/rate_control_impl.svh"
// USER_CODE_END

endmodule: dsce_rate_control
