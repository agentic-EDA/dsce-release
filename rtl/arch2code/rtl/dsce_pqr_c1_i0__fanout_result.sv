//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=pqr_c1_i0__fanout_result
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_pqr_c1_i0__fanout_result
module dsce_pqr_c1_i0__fanout_result
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.dst in,
    rdy_vld_if.src out_0_pqr_result_if,
    rdy_vld_if.src out_1_pqr_result_if,
    rdy_vld_if.src out_2_pqr_result_if,
    rdy_vld_if.src out_3_pqr_result_if,
    rdy_vld_if.src out_4_pqr_result_if,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --pqr_c1_i0__fanout_result-implementation
`include "../user/pqr_c1_i0__fanout_result_impl.svh"
// USER_CODE_END --pqr_c1_i0__fanout_result-implementation

endmodule: dsce_pqr_c1_i0__fanout_result
