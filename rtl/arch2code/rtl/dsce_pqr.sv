//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=pqr
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_pqr
module dsce_pqr
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst request,
    rdy_vld_if.src result,
    rdy_vld_if.dst left_recon,
    rdy_vld_if.dst pred_map,
    rdy_vld_if.src line_req,
    rdy_vld_if.dst line_resp,
    rdy_vld_if.src orig_req,
    rdy_vld_if.dst orig_resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --pqr-cycle-implementation
`include "../user/pqr_impl.svh"
// USER_CODE_END

endmodule: dsce_pqr
