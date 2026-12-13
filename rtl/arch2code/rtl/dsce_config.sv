//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=config
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_config
module dsce_config
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    rdy_vld_if.src config_read_response,
    rdy_vld_if.dst config_write,
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module

// Instances
// GENERATED_CODE_END

// USER_CODE_BEGIN --config-implementation
`include "../user/config_impl.svh"
// USER_CODE_END --config-implementation

endmodule: dsce_config
