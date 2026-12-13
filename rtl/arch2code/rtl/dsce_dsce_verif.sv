//DSCE v2 contributors

// GENERATED_CODE_PARAM --block=dsce_verif
// GENERATED_CODE_BEGIN --template=moduleInterfacesInstances
//module as defined by block: dsce_dsce_verif
module dsce_dsce_verif
// Generated Import package statement(s)
import dsce_dsce_frame_package::*;
(
    input clk, rst_n
);

    // Interface Instances, needed for between instanced modules inside this module
    rdy_vld_if #(.data_t(pixel_sample_st)) pixel_in();
    rdy_vld_if #(.data_t(config_word_st)) config_write();
    rdy_vld_if #(.data_t(chunk_st)) dsc_out();
    rdy_vld_if #(.data_t(status_st)) frame_status();
    rdy_vld_if #(.data_t(status_st)) slice_status_c0();
    rdy_vld_if #(.data_t(status_st)) slice_status_c1();

// Instances
dsce_dsce_frame #(.STALL_MODULUS(0), .STALL_SEED(0)) dut (
    .pixel_in (pixel_in),
    .config_write (config_write),
    .dsc_out (dsc_out),
    .frame_status (frame_status),
    .slice_status_c0 (slice_status_c0),
    .slice_status_c1 (slice_status_c1),
    .clk (clk),
    .rst_n (rst_n)
);

dsce_verif_host host (
    .pixel_in (pixel_in),
    .config_write (config_write),
    .dsc_out (dsc_out),
    .frame_status (frame_status),
    .slice_status_c0 (slice_status_c0),
    .slice_status_c1 (slice_status_c1),
    .clk (clk),
    .rst_n (rst_n)
);

// GENERATED_CODE_END

endmodule: dsce_dsce_verif
