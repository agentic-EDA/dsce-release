/* DSCE v2 core sub-C: bounded arithmetic leaves (subc_leaf).
 *
 * Pure value-semantics ports of the leaf arithmetic from the functional C
 * baseline. Every configuration, quantisation table and state value the
 * original code read from dsc_cfg_t/dsc_state_t is an explicit parameter
 * here; there are no globals besides the read-only const tables in
 * subc_tables.c, no file I/O and no frame-level entry points. Each function
 * is a single bounded operation that a Chronon C++ unit may evaluate in one
 * tick.
 *
 * Provenance (functional C source -> this file) is recorded per function
 * and machine-checked into reports/G3-subc-core.json.
 */
#ifndef DSCE_V2_SUBC_LEAF_H
#define DSCE_V2_SUBC_LEAF_H

#ifdef __cplusplus
extern "C" {
#endif

/* Port of QuantizeResidual (functional_c/group_p02.c:50-60,
 * reference dsc_codec.c:176-186). Domain: qlevel 0..16, |e| <= 131701. */
int subc_quantize_residual(int e, int qlevel);

/* Port of FindResidualSize (functional_c/group_p01.c:227-258,
 * reference dsc_codec.c:1009-1040). Returns the residual bit size; returns
 * 0 for out-of-range inputs (the reference prints a diagnostic and returns
 * 0; the sub-C contract forbids I/O, so only the value behaviour is kept).
 * Domain: -131702 <= eq <= 131701. */
int subc_find_residual_size(int eq);

/* Port of MapQpToQlevel (functional_c/group_p01.c:175-192,
 * reference dsc_codec.c:152-169). The caller passes the luma/chroma qlevel
 * tables (e.g. from subc_quant_tables_for_bpc) and the per-component bit
 * depths that the original read from dsc_state_t. Domain: qp within the
 * table's entry count. */
int subc_map_qp_to_qlevel(int qp, int cpnt, int native_420, int dsc_version_minor,
                          int luma_bit_depth, int chroma_bit_depth,
                          const int *quant_table_luma, const int *quant_table_chroma);

/* Port of MaxResidualSize (functional_c/group_p01.c:195-202,
 * reference dsc_codec.c:194-201) with the QP->qlevel mapping already
 * resolved by the caller: returns cpnt_bit_depth - qlevel. */
int subc_max_residual_size(int cpnt_bit_depth, int qlevel);

/* Port of SamplePredict (functional_c/group_p02.c:63-138,
 * reference dsc_codec.c:239-314).
 *   prev_line / curr_line : padded reconstructed line arrays; indexing uses
 *     SUBC_PADDING_LEFT exactly like the original (callers must provide at
 *     least (hpos/3)*3 + SUBC_PADDING_LEFT + 4 readable elements and index
 *     SUBC_PADDING_LEFT-2 >= 0).
 *   pred_type             : SUBC_PRED_MAP / SUBC_PRED_LEFT /
 *     SUBC_PRED_BLOCK + bp_offset (0..12).
 *   cpnt_bit_depth        : bit depth of the component being predicted
 *     (original: dsc_state->cpntBitDepth[unitCType[unit]]).
 *   residual0/residual1   : already-quantized residuals of the current unit
 *     (original: dsc_state->quantizedResidual[unit][0..1]). */
int subc_sample_predict(const int *prev_line, const int *curr_line, int hpos,
                        int pred_type, int qlevel, int cpnt_bit_depth,
                        int residual0, int residual1);

/* Port of FindMidpoint (functional_c/group_p02.c:141-149,
 * reference dsc_codec.c:837-845). Domain: left_recon >= 0. */
int subc_find_midpoint(int cpnt_bit_depth, int left_recon, int qlevel);

/* Port of SampToLineBuf (functional_c/group_p05.c:95-108,
 * reference dsc_codec.c:1967-1980). Domain: x >= 0, linebuf_depth >= 1. */
int subc_samp_to_linebuf(int x, int cpnt_bit_depth, int linebuf_depth);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_LEAF_H */
