//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=pixel_frontend
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_pixel_frontend
module dsce_pixel_frontend
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
#(
    parameter int unsigned CORE_ID = 32'h0000_0000
)
(
    rdy_vld_if.dst pixel,
    rdy_vld_if.dst orig_req_pqr,
    rdy_vld_if.src orig_resp_pqr,
    rdy_vld_if.dst orig_req_ich,
    rdy_vld_if.src orig_resp_ich,
    rdy_vld_if.dst orig_req_flat,
    rdy_vld_if.src orig_resp_flat,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --pixel_frontend-implementation
`include "../user/pixel_frontend_impl.svh"
// USER_CODE_END --pixel_frontend-implementation

endmodule: dsce_pixel_frontend
