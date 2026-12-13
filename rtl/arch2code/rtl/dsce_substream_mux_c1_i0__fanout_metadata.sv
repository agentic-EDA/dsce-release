//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=substream_mux_c1_i0__fanout_metadata
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_substream_mux_c1_i0__fanout_metadata
module dsce_substream_mux_c1_i0__fanout_metadata
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst in,
    rdy_vld_if.src out_0_chunk_metadata_if,
    rdy_vld_if.src out_1_chunk_metadata_if,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --substream_mux_c1_i0__fanout_metadata-implementation
`include "../user/substream_mux_c1_i0__fanout_metadata_impl.svh"
// USER_CODE_END --substream_mux_c1_i0__fanout_metadata-implementation

endmodule: dsce_substream_mux_c1_i0__fanout_metadata
