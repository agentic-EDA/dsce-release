/* Explicit reviewed sub-C: subc/flatness.c; copied without body rewriting. */
/*
 * DSCE v2 sub-C: flatness 实现。见 flatness.h 的契约说明。
 */
#include "flatness.h"

#include <string.h>

#define SUBC_FLAT_MAX(a, b) ((a) > (b) ? (a) : (b))

/* QuantDivisor 是 DSC 规范常量表（与位深无关）。 */
static const int subc_flat_quant_divisor[] = {
    1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536
};

/* MapQpToQlevel 语义（group_p01.c）：cpnt%3==0 与 native_420 的 cpnt==1 用
 * 亮度表；DSC 1.2 且亮度/色度位深相等时色度 qlevel 减一并钳到 0。 */
static int subc_flat_map_qp_to_qlevel(const subc_flat_cfg_t *cfg, int qp, int cpnt)
{
    int qlevel;
    if ((cpnt % 3) == 0)
        qlevel = cfg->quant_table_luma[qp];
    else if (cfg->native_420 && cpnt == 1)
        qlevel = cfg->quant_table_luma[qp];
    else {
        qlevel = cfg->quant_table_chroma[qp];
        if (cfg->dsc_version_minor == 2 &&
            cfg->cpnt_bit_depth[0] == cfg->cpnt_bit_depth[1])
            qlevel = qlevel > 0 ? qlevel - 1 : 0;
    }
    return qlevel;
}

void subc_flat_init(subc_flat_state_t *state)
{
    if (!state)
        return;
    memset(state, 0, sizeof(*state));
    state->first_flat = -1;
    state->prev_first_flat = -1;
}

int subc_flat_is_info_sent(const subc_flat_cfg_t *cfg, int qp)
{
    return cfg && qp >= cfg->flatness_min_qp && qp <= cfg->flatness_max_qp;
}

int subc_flat_check_orig(const subc_flat_cfg_t *cfg, int primary_qp,
                         const int *const orig_line[], int hpos)
{
    int i, cpnt;
    int max, min;
    int p;
    int thresh[SUBC_FLAT_MAX_COMPONENTS];
    int qp;
    int somewhat_flat = 1, very_flat = 1;
    int vf_thresh;
    int fc1_start, fc1_end, fc2_start, fc2_end;

    if (!cfg || !orig_line)
        return -1;
    if (cfg->num_components < 1 || cfg->num_components > SUBC_FLAT_MAX_COMPONENTS)
        return -1;

    fc1_start = 0; fc1_end = 4; fc2_start = 1; fc2_end = 7;

    qp = primary_qp - cfg->somewhat_flat_qp_delta;
    if (qp < 0)
        qp = 0;
    for (i = 0; i < cfg->num_components; ++i)
        thresh[i] = subc_flat_map_qp_to_qlevel(cfg, qp, i);

    /* 组起点越过 slice 末尾时不可能是平坦组。 */
    if (hpos + 1 >= cfg->slice_width)
        return 0;

    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
        vf_thresh = cfg->flatness_det_thresh;
        max = -1; min = 99999;
        for (i = fc1_start; i < fc1_end; ++i) {
            p = orig_line[cpnt][SUBC_FLAT_PADDING_LEFT + hpos + i];
            if (max < p) max = p;
            if (min > p) min = p;
        }
        if (max - min > SUBC_FLAT_MAX(vf_thresh, subc_flat_quant_divisor[thresh[cpnt]]))
            somewhat_flat = 0;
        if (max - min > vf_thresh)
            very_flat = 0;
    }
    if (very_flat)
        return SUBC_FLAT_VERY;
    if (somewhat_flat)
        return SUBC_FLAT_SOMEWHAT;

    /* 窗口 2 只剩单个像素时跳过。 */
    if (hpos + 2 >= cfg->slice_width)
        return 0;

    somewhat_flat = very_flat = 1;
    /* 左邻不平坦，但当前组与右侧组平坦。 */
    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
        vf_thresh = cfg->flatness_det_thresh;
        max = -1; min = 99999;
        for (i = fc2_start; i < fc2_end; ++i) {
            p = orig_line[cpnt][SUBC_FLAT_PADDING_LEFT + hpos + i];
            if (max < p) max = p;
            if (min > p) min = p;
        }
        if (max - min > SUBC_FLAT_MAX(vf_thresh, subc_flat_quant_divisor[thresh[cpnt]]))
            somewhat_flat = 0;
        if (max - min > vf_thresh)
            very_flat = 0;
    }
    if (very_flat)
        return SUBC_FLAT_VERY;
    if (somewhat_flat)
        return SUBC_FLAT_SOMEWHAT;
    return 0;
}

void subc_flat_adjust(subc_flat_state_t *state, const subc_flat_cfg_t *cfg,
                      const int *const orig_line[], int hpos, int qp, int primary_qp,
                      int group_count, int st_qp_in, int prev_qp_in,
                      subc_flat_qp_suggestion_t *out)
{
    int i;
    int phase;
    int st_qp = st_qp_in;
    int prev_qp = prev_qp_in;

    if (!state || !cfg || !out)
        return;
    phase = group_count % SUBC_FLAT_GROUPS_PER_SUPERGROUP;

    /* 编码器 supergroup 簿记（MN_ENC_FLATNESS_DECISION）。 */
    out->branch = 0;
    if (subc_flat_is_info_sent(cfg, qp) && phase == SUBC_FLAT_GROUPS_PER_SUPERGROUP - 1) {
        out->branch = 1;
        if (state->first_flat >= 0)
            state->prev_is_flat = 1;
        else
            state->prev_is_flat = 0;
        state->prev_first_flat = -1;

        for (i = 0; i < SUBC_FLAT_GROUPS_PER_SUPERGROUP; ++i) {
            int flatness_type;
            flatness_type = subc_flat_check_orig(cfg, primary_qp, orig_line,
                                                 hpos + (i + 1) * 3 /* pixelsInGroup */);
            if (!state->prev_is_flat && flatness_type) {
                state->prev_first_flat = i;
                state->prev_flatness_type = flatness_type - 1;
                break;
            }
            state->prev_is_flat = flatness_type;
        }
    } else if (!subc_flat_is_info_sent(cfg, qp) &&
               phase == SUBC_FLAT_GROUPS_PER_SUPERGROUP - 1) {
        out->branch = 2;
        state->prev_first_flat = -1;
    } else if (phase == 0) {
        out->branch = 3;
        state->first_flat = state->prev_first_flat;
        state->flatness_type = state->prev_flatness_type;
    }
    state->orig_is_flat = 0;
    if (state->first_flat >= 0 && phase == state->first_flat)
        state->orig_is_flat = 1;

    /* QP 调整只形成建议，不写 RC 状态（MN_FLAT_QP_ADJ）。 */
    if (cfg->dsc_version_minor == 1) {
        if (state->orig_is_flat && primary_qp < cfg->rc_last_range_max_qp) {
            if (state->flatness_type == 0 || primary_qp < cfg->somewhat_flat_qp_thresh)
                st_qp = st_qp - cfg->somewhat_flat_qp_delta > 0
                            ? st_qp - cfg->somewhat_flat_qp_delta
                            : 0;
            else
                st_qp = cfg->very_flat_qp;
        }
    } else {
        if (hpos >= cfg->slice_width - 1) {
            state->orig_is_flat = 1;
            state->flatness_type = 1;
        }
        if (state->orig_is_flat && primary_qp < cfg->rc_last_range_max_qp) {
            if (state->flatness_type == 0 || primary_qp < cfg->somewhat_flat_qp_thresh) {
                st_qp = st_qp - cfg->somewhat_flat_qp_delta > 0
                            ? st_qp - cfg->somewhat_flat_qp_delta
                            : 0;
                prev_qp = prev_qp - cfg->somewhat_flat_qp_delta > 0
                              ? prev_qp - cfg->somewhat_flat_qp_delta
                              : 0;
            } else {
                st_qp = cfg->very_flat_qp;
                prev_qp = cfg->very_flat_qp;
            }
        }
    }

    out->st_qp = st_qp;
    out->prev_qp = prev_qp;
    out->adjusted = (st_qp != st_qp_in) || (prev_qp != prev_qp_in);
    out->orig_is_flat = state->orig_is_flat;
}

int subc_flat_latch_syntax(subc_flat_state_t *state, const subc_flat_cfg_t *cfg,
                           int primary_qp, int group_count,
                           int *type_sent, int *type, int *first_flat)
{
    if (!state || !cfg)
        return 0;
    if (group_count % SUBC_FLAT_GROUPS_PER_SUPERGROUP != 0 || state->first_flat < 0)
        return 0;
    if (type_sent)
        *type_sent = primary_qp >= cfg->somewhat_flat_qp_thresh;
    if (primary_qp >= cfg->somewhat_flat_qp_thresh) {
        if (type)
            *type = state->flatness_type;
    } else {
        state->flatness_type = 0;
        if (type)
            *type = 0;
    }
    if (first_flat)
        *first_flat = state->first_flat;
    return 1;
}
