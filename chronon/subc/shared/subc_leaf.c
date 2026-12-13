/* DSCE v2 core sub-C: bounded arithmetic leaves (see subc_leaf.h).
 *
 * Each function is a statement-level port of the named functional C
 * original; only the state/config plumbing was replaced by explicit
 * parameters. No globals (besides the const tables), no I/O, no allocation.
 */
#include "subc_common.h"
#include "subc_leaf.h"
#include "subc_tables.h"

/* Source: functional_c/group_p02.c:50-60 (QuantizeResidual). */
int subc_quantize_residual(int e, int qlevel)
{
    int eq;

    /* *MODEL NOTE* MN_ENC_QUANTIZATION */
    if (e > 0)
        eq = (e + subc_quant_offset[qlevel]) >> qlevel;
    else
        eq = -((subc_quant_offset[qlevel] - e) >> qlevel);
    return eq;
}

/* Source: functional_c/group_p01.c:227-258 (FindResidualSize). */
int subc_find_residual_size(int eq)
{
    int size_e;

    if (eq == 0) size_e = 0;
    else if (eq >= -1 && eq <= 0) size_e = 1;
    else if (eq >= -2 && eq <= 1) size_e = 2;
    else if (eq >= -4 && eq <= 3) size_e = 3;
    else if (eq >= -8 && eq <= 7) size_e = 4;
    else if (eq >= -16 && eq <= 15) size_e = 5;
    else if (eq >= -32 && eq <= 31) size_e = 6;
    else if (eq >= -64 && eq <= 63) size_e = 7;
    else if (eq >= -128 && eq <= 127) size_e = 8;
    else if (eq >= -256 && eq <= 255) size_e = 9;
    else if (eq >= -512 && eq <= 511) size_e = 10;
    else if (eq >= -1024 && eq <= 1023) size_e = 11;
    else if (eq >= -2048 && eq <= 2047) size_e = 12;
    else if (eq >= -4096 && eq <= 4095) size_e = 13;
    else if (eq >= -8192 && eq <= 8191) size_e = 14;
    else if (eq >= -16384 && eq <= 16383) size_e = 15;
    else if (eq >= -32768 && eq <= 32767) size_e = 16;
    else if (eq >= -65536 && eq <= 65535) size_e = 17;
    else if (eq >= -131702 && eq <= 131701) size_e = 18;
    else
        size_e = 0; /* reference prints a diagnostic and returns 0 */

    return size_e;
}

/* Source: functional_c/group_p01.c:175-192 (MapQpToQlevel). */
int subc_map_qp_to_qlevel(int qp, int cpnt, int native_420, int dsc_version_minor,
                          int luma_bit_depth, int chroma_bit_depth,
                          const int *quant_table_luma, const int *quant_table_chroma)
{
    int qlevel;

    /* *MODEL NOTE* MN_MAP_QP_TO_QLEVEL */
    if ((cpnt % 3) == 0) /* i.e., cpnt = 0, or 3 in native 4:2:2 mode */
        qlevel = quant_table_luma[qp];
    else if (native_420 && cpnt == 1)
        qlevel = quant_table_luma[qp];
    else {
        qlevel = quant_table_chroma[qp];
        if (dsc_version_minor == 2 && luma_bit_depth == chroma_bit_depth)
            qlevel = subc_max_i(0, qlevel - 1); /* QP adjustment for YCbCr mode */
    }

    return qlevel;
}

/* Source: functional_c/group_p01.c:195-202 (MaxResidualSize). */
int subc_max_residual_size(int cpnt_bit_depth, int qlevel)
{
    return cpnt_bit_depth - qlevel;
}

#define SUBC_FILT3(a, b, c) (((a) + 2 * (b) + (c) + 2) >> 2)

/* Source: functional_c/group_p02.c:63-138 (SamplePredict). */
int subc_sample_predict(const int *prev_line, const int *curr_line, int hpos,
                        int pred_type, int qlevel, int cpnt_bit_depth,
                        int residual0, int residual1)
{
    int a, b, c, d, e;
    int filt_b, filt_c, filt_d, filt_e;
    int blend_b, blend_c, blend_d, blend_e;
    int p = 0;
    int bp_offset;
    int diff;
    int h_offset_array_idx;

    h_offset_array_idx = (hpos / SUBC_SAMPLES_PER_UNIT) * SUBC_SAMPLES_PER_UNIT + SUBC_PADDING_LEFT;

    /* organize samples into variable array defined in dsc spec */
    c = prev_line[h_offset_array_idx - 1];
    b = prev_line[h_offset_array_idx];
    d = prev_line[h_offset_array_idx + 1];
    e = prev_line[h_offset_array_idx + 2];
    a = curr_line[h_offset_array_idx - 1];

    filt_c = SUBC_FILT3(prev_line[h_offset_array_idx - 2], prev_line[h_offset_array_idx - 1],
                        prev_line[h_offset_array_idx]);
    filt_b = SUBC_FILT3(prev_line[h_offset_array_idx - 1], prev_line[h_offset_array_idx],
                        prev_line[h_offset_array_idx + 1]);
    filt_d = SUBC_FILT3(prev_line[h_offset_array_idx], prev_line[h_offset_array_idx + 1],
                        prev_line[h_offset_array_idx + 2]);
    filt_e = SUBC_FILT3(prev_line[h_offset_array_idx + 1], prev_line[h_offset_array_idx + 2],
                        prev_line[h_offset_array_idx + 3]);

    switch (pred_type) {
    case SUBC_PRED_MAP: /* MAP prediction */
        /* *MODEL NOTE* MN_MMAP */
        diff = subc_clamp_i(filt_c - c, -(subc_quant_divisor[qlevel] / 2), subc_quant_divisor[qlevel] / 2);
        blend_c = c + diff;
        diff = subc_clamp_i(filt_b - b, -(subc_quant_divisor[qlevel] / 2), subc_quant_divisor[qlevel] / 2);
        blend_b = b + diff;
        diff = subc_clamp_i(filt_d - d, -(subc_quant_divisor[qlevel] / 2), subc_quant_divisor[qlevel] / 2);
        blend_d = d + diff;
        diff = subc_clamp_i(filt_e - e, -(subc_quant_divisor[qlevel] / 2), subc_quant_divisor[qlevel] / 2);
        blend_e = e + diff;

        /* Pixel on line above off the raster to the left gets same value as pixel below (ie., midpoint) */
        if (hpos / SUBC_SAMPLES_PER_UNIT == 0)
            blend_c = a;

        if ((hpos % SUBC_SAMPLES_PER_UNIT) == 0) /* First pixel of group */
            p = subc_clamp_i(a + blend_b - blend_c, subc_min_i(a, blend_b), subc_max_i(a, blend_b));
        else if ((hpos % SUBC_SAMPLES_PER_UNIT) == 1) /* Second pixel of group */
            p = subc_clamp_i(a + blend_d - blend_c + (residual0 * subc_quant_divisor[qlevel]),
                             subc_min_i(subc_min_i(a, blend_b), blend_d),
                             subc_max_i(subc_max_i(a, blend_b), blend_d));
        else /* Third pixel of group */
            p = subc_clamp_i(a + blend_e - blend_c + (residual0 + residual1) * subc_quant_divisor[qlevel],
                             subc_min_i(subc_min_i(a, blend_b), subc_min_i(blend_d, blend_e)),
                             subc_max_i(subc_max_i(a, blend_b), subc_max_i(blend_d, blend_e)));
        break;
    case SUBC_PRED_LEFT:
        p = a; /* First pixel of group */
        if ((hpos % SUBC_SAMPLES_PER_UNIT) == 1) /* Second pixel of group */
            p = subc_clamp_i(a + (residual0 * subc_quant_divisor[qlevel]),
                             0, (1 << cpnt_bit_depth) - 1);
        else if ((hpos % SUBC_SAMPLES_PER_UNIT) == 2) /* Third pixel of group */
            p = subc_clamp_i(a + (residual0 + residual1) * subc_quant_divisor[qlevel],
                             0, (1 << cpnt_bit_depth) - 1);
        break;
    default: /* SUBC_PRED_BLOCK + ofs = BLOCK predictor, starts at -1 */
        /* *MODEL NOTE* MN_BLOCK_PRED */
        bp_offset = pred_type - SUBC_PRED_BLOCK;
        p = curr_line[subc_max_i(hpos + SUBC_PADDING_LEFT - 1 - bp_offset, 0)];
        break;
    }

    return p;
}

/* Source: functional_c/group_p02.c:141-149 (FindMidpoint). */
int subc_find_midpoint(int cpnt_bit_depth, int left_recon, int qlevel)
{
    int range;

    /* *MODEL NOTE* MN_MIDPOINT_PRED */
    range = 1 << cpnt_bit_depth;

    return range / 2 + (left_recon % (1 << qlevel));
}

/* Source: functional_c/group_p05.c:95-108 (SampToLineBuf). */
int subc_samp_to_linebuf(int x, int cpnt_bit_depth, int linebuf_depth)
{
    int shift_amount, round, stored_sample;

    /* *MODEL NOTE* MN_LINE_STORAGE */
    shift_amount = subc_max_i(cpnt_bit_depth - linebuf_depth, 0);
    if (shift_amount > 0)
        round = 1 << (shift_amount - 1);
    else
        round = 0;

    stored_sample = subc_min_i((x + round) >> shift_amount, (1 << linebuf_depth) - 1);
    return stored_sample << shift_amount;
}
