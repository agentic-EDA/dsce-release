//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=block_prediction
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_block_prediction
module dsce_block_prediction
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.src pred_map,
    rdy_vld_if.src line_req,
    rdy_vld_if.dst line_resp,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --block-prediction-cycle-implementation
`include "../user/block_prediction_impl.svh"
// USER_CODE_END

endmodule: dsce_block_prediction
