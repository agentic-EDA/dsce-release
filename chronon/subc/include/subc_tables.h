/* DSCE v2 core sub-C: read-only quantisation tables.
 *
 * Values copied verbatim from functional_c/dsc_algorithm_state.c:51-62,
 * which carries them unchanged from the frozen VESA DSC reference
 * (dsc_codec.c). These are algorithm ROM, not writable state; the core
 * sub-C contract forbids writable globals, and every table consumer either
 * uses these const arrays or receives an explicit const table pointer.
 */
#ifndef DSCE_V2_SUBC_TABLES_H
#define DSCE_V2_SUBC_TABLES_H

#ifdef __cplusplus
extern "C" {
#endif

/* QuantDivisor / QuantOffset, functional_c/dsc_algorithm_state.c:51-52.
 * Index domain: qlevel 0..16. */
extern const int subc_quant_divisor[17];
extern const int subc_quant_offset[17];

typedef struct {
    const int *luma;    /* qlevel table for luma-like components (cpnt%3==0, cpnt==3, native_420 cpnt==1) */
    const int *chroma;  /* qlevel table for chroma components */
    int entries;        /* number of QP entries (16/20/24/28/32 for 8/10/12/14/16 bpc) */
} subc_quant_table_set_t;

/* Returns the QP->qlevel table set for a legal bit depth (8/10/12/14/16),
 * or NULL for any other value. Source tables:
 * functional_c/dsc_algorithm_state.c:53-62. */
const subc_quant_table_set_t *subc_quant_tables_for_bpc(int bits_per_component);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_TABLES_H */
