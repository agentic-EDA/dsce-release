//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=ich
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_ich
module dsce_ich
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst commit,
    rdy_vld_if.src line_req,
    rdy_vld_if.dst line_resp,
    rdy_vld_if.src orig_req,
    rdy_vld_if.dst orig_resp,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --ich-cycle-implementation
`include "../user/ich_impl.svh"
// USER_CODE_END

endmodule: dsce_ich
