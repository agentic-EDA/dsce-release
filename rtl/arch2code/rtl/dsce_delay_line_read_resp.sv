//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=delay_line_read_resp
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_delay_line_read_resp
module dsce_delay_line_read_resp
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
#(
    parameter int unsigned CHANNEL_DEPTH = 32'h0000_0001
)
(
    rdy_vld_if.dst in,
    rdy_vld_if.src out,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --delay_line_read_resp-implementation
`define DSCE_CHANNEL_DATA_T line_read_resp_st
`include "../user/stream_delay_impl.svh"
`undef DSCE_CHANNEL_DATA_T
// USER_CODE_END --delay_line_read_resp-implementation

endmodule: dsce_delay_line_read_resp
