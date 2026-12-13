//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=line_store
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_line_store
module dsce_line_store
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst write,
    rdy_vld_if.dst req_pqr,
    rdy_vld_if.src resp_pqr,
    rdy_vld_if.dst req_ich,
    rdy_vld_if.src resp_ich,
    rdy_vld_if.dst req_bp,
    rdy_vld_if.src resp_bp,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --line-store-cycle-implementation
`include "../user/line_store_impl.svh"
// USER_CODE_END

endmodule: dsce_line_store
