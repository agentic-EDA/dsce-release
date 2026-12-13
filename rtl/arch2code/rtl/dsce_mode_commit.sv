//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=mode_commit
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_mode_commit
module dsce_mode_commit
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst pqr_result,
    rdy_vld_if.src commit,
    rdy_vld_if.src recon,
    rdy_vld_if.src line_write,
    rdy_vld_if.src left_recon,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --mode-commit-cycle-implementation
`include "../user/mode_commit_impl.svh"
// USER_CODE_END

endmodule: dsce_mode_commit
