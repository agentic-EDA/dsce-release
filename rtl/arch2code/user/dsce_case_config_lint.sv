// Static elaboration/lint consumer for a generated dsce_case_config_pkg.sv.
// This top is not a DSCE datapath module and makes no functional-pass claim.
module dsce_case_config_lint (
    output int signed internal_width_o,
    output int signed quant_luma_last_o,
    output int signed rc_last_bpg_offset_o,
    output int signed mux_shifter_bytes_o,
    output int signed slice_count_o,
    output logic [7:0] pps_first_o,
    output logic [7:0] pps_last_o
);
    import dsce_case_config_pkg::*;

    always_comb begin
        internal_width_o = MODEL_INTERNAL_WIDTH;
        quant_luma_last_o = MODEL_QUANT_LUMA[DERIVED_QUANT_TABLE_ENTRIES - 1];
        rc_last_bpg_offset_o = RC_RANGE_BPG_OFFSET[14];
        mux_shifter_bytes_o = MUX_SHIFTER_BYTES;
        slice_count_o = SLICE_GRID_SLICE_COUNT;
        pps_first_o = PPS_BYTES[0];
        pps_last_o = PPS_BYTES[127];
    end
endmodule: dsce_case_config_lint
