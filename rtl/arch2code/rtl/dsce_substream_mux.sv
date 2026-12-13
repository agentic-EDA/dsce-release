//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=substream_mux
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_substream_mux
module dsce_substream_mux
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst syntax0,
    rdy_vld_if.dst syntax1,
    rdy_vld_if.dst syntax2,
    rdy_vld_if.dst syntax3,
    rdy_vld_if.src chunk,
    rdy_vld_if.src metadata,
    rdy_vld_if.dst cmd,
    rdy_vld_if.src resp,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --substream-mux-cycle-implementation
`include "../user/substream_mux_impl.svh"
// USER_CODE_END

endmodule: dsce_substream_mux
