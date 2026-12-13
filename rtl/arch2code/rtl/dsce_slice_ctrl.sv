//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=slice_ctrl
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_slice_ctrl
module dsce_slice_ctrl
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
#(
    parameter int unsigned CORE_ID = 32'h0000_0000
)
(
    rdy_vld_if.dst task_port,
    rdy_vld_if.src pqr_request,
    rdy_vld_if.src cmd_pixel_frontend,
    rdy_vld_if.dst resp_pixel_frontend,
    rdy_vld_if.src cmd_line_store,
    rdy_vld_if.dst resp_line_store,
    rdy_vld_if.src cmd_block_prediction,
    rdy_vld_if.dst resp_block_prediction,
    rdy_vld_if.src cmd_flatness,
    rdy_vld_if.dst resp_flatness,
    rdy_vld_if.src cmd_ich,
    rdy_vld_if.dst resp_ich,
    rdy_vld_if.src cmd_mode_commit,
    rdy_vld_if.dst resp_mode_commit,
    rdy_vld_if.src cmd_rate_control,
    rdy_vld_if.dst resp_rate_control,
    rdy_vld_if.src cmd_substream_mux,
    rdy_vld_if.dst resp_substream_mux,
    rdy_vld_if.src cmd_slice_output,
    rdy_vld_if.dst resp_slice_output,
    rdy_vld_if.src cmd_entropy0,
    rdy_vld_if.dst resp_entropy0,
    rdy_vld_if.src cmd_entropy1,
    rdy_vld_if.dst resp_entropy1,
    rdy_vld_if.src cmd_entropy2,
    rdy_vld_if.dst resp_entropy2,
    rdy_vld_if.src cmd_entropy3,
    rdy_vld_if.dst resp_entropy3,
    rdy_vld_if.src status,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --slice-ctrl-cycle-implementation
`include "../user/slice_ctrl_impl.svh"
// USER_CODE_END

endmodule: dsce_slice_ctrl
