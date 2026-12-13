//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=verif_host
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_verif_host
module dsce_verif_host
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.src pixel_in,
    rdy_vld_if.src config_write,
    rdy_vld_if.dst dsc_out,
    rdy_vld_if.dst frame_status,
    rdy_vld_if.dst slice_status_c0,
    rdy_vld_if.dst slice_status_c1,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

endmodule: dsce_verif_host
