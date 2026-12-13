//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=entropy
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_entropy
module dsce_entropy
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
#(
    parameter int unsigned SSP_ID = 32'h0000_0000
)
(
    rdy_vld_if.dst pqr_result,
    rdy_vld_if.src syntax,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --entropy-cycle-implementation
`include "../user/entropy_impl.svh"
// USER_CODE_END

endmodule: dsce_entropy
