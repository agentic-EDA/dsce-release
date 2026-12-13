/* DSCE v2 core sub-C: read-only quantisation tables (see subc_tables.h).
 *
 * Table bodies copied verbatim from functional_c/dsc_algorithm_state.c:51-62.
 */
#include "subc_tables.h"

const int subc_quant_divisor[17] =
    {1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536};
const int subc_quant_offset[17] =
    {0, 0, 1, 3, 7, 15, 31, 63, 127, 255, 511, 1023, 2047, 4095, 8191, 16383, 32767};

static const int qlevel_luma_8bpc[16] =
    {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 5, 6, 7};
static const int qlevel_chroma_8bpc[16] =
    {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8, 8, 8};
static const int qlevel_luma_10bpc[20] =
    {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 7, 8, 9};
static const int qlevel_chroma_10bpc[20] =
    {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 10, 10, 10};
static const int qlevel_luma_12bpc[24] =
    {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 9, 10, 11};
static const int qlevel_chroma_12bpc[24] =
    {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 12, 12, 12};
static const int qlevel_luma_14bpc[28] =
    {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 11, 12, 13};
static const int qlevel_chroma_14bpc[28] =
    {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 14, 14, 14};
static const int qlevel_luma_16bpc[32] =
    {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 13, 14, 15};
static const int qlevel_chroma_16bpc[32] =
    {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14, 15, 16, 16, 16};

static const subc_quant_table_set_t table_sets[5] = {
    {qlevel_luma_8bpc, qlevel_chroma_8bpc, 16},
    {qlevel_luma_10bpc, qlevel_chroma_10bpc, 20},
    {qlevel_luma_12bpc, qlevel_chroma_12bpc, 24},
    {qlevel_luma_14bpc, qlevel_chroma_14bpc, 28},
    {qlevel_luma_16bpc, qlevel_chroma_16bpc, 32},
};

const subc_quant_table_set_t *subc_quant_tables_for_bpc(int bits_per_component)
{
    switch (bits_per_component) {
    case 8: return &table_sets[0];
    case 10: return &table_sets[1];
    case 12: return &table_sets[2];
    case 14: return &table_sets[3];
    case 16: return &table_sets[4];
    default: return 0;
    }
}
