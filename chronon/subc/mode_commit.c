/* Explicit reviewed sub-C: subc/mode_commit.c; copied without body rewriting. */
/*
 * DSCE v2 sub-C: mode_commit 实现。见 mode_commit.h 的契约说明。
 */
#include "mode_commit.h"

#include <string.h>

#define SUBC_MC_MIN(a, b) ((a) < (b) ? (a) : (b))
#define SUBC_MC_MAX(a, b) ((a) > (b) ? (a) : (b))
#define SUBC_MC_CLAMP(x, lo, hi) ((x) < (lo) ? (lo) : ((x) > (hi) ? (hi) : (x)))

/* ceil_log2（dsc_utils.c）：位计数，0 输入返回 0。 */
static int subc_mc_ceil_log2(int val)
{
    int ret = 0;
    while (val) {
        ret++;
        val >>= 1;
    }
    return ret;
}

/* FindResidualSize（group_p01.c）：有符号码长；超范围返回 0（reference 打印）。 */
static int subc_mc_find_residual_size(int eq)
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
    else size_e = 0;
    return size_e;
}

/* MapQpToQlevel 语义（group_p01.c）。 */
static int subc_mc_map_qp_to_qlevel(const subc_mc_cfg_t *cfg, int qp, int cpnt)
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

static int subc_mc_max_residual_size(const subc_mc_cfg_t *cfg, int cpnt, int qp)
{
    return cfg->cpnt_bit_depth[cpnt] - subc_mc_map_qp_to_qlevel(cfg, qp, cpnt);
}

/* GetQpAdjPredSize（group_p01.c）。 */
static int subc_mc_qp_adj_pred_size(const subc_mc_cfg_t *cfg, const subc_mc_group_t *group,
                                    int unit)
{
    int cpnt = cfg->unit_ctype[unit];
    int pred_size = group->predicted_size[unit];
    pred_size += subc_mc_map_qp_to_qlevel(cfg, group->prev_primary_qp, cpnt) -
                 subc_mc_map_qp_to_qlevel(cfg, group->qp, cpnt);
    return SUBC_MC_CLAMP(pred_size, 0, subc_mc_max_residual_size(cfg, cpnt, group->qp) - 1);
}

/* PredictSize（group_p01.c）。 */
static int subc_mc_predict_size(const int *req_size)
{
    int pred_size = 2; /* +0.5 取整 */
    pred_size += req_size[0] + req_size[1];
    pred_size += 2 * req_size[2];
    pred_size >>= 2;
    return pred_size;
}

/* UsingMidpoint（group_p03.c）。 */
static int subc_mc_using_midpoint(const subc_mc_cfg_t *cfg, const subc_mc_group_t *group,
                                  int unit)
{
    int cpnt = cfg->unit_ctype[unit];
    int qlevel = subc_mc_map_qp_to_qlevel(cfg, group->qp, cpnt);
    int max_size = 0;
    int i;
    for (i = 0; i < SUBC_MC_SAMPLES_PER_UNIT; ++i) {
        int req = subc_mc_find_residual_size(group->quantized_residual[unit][i]);
        max_size = SUBC_MC_MAX(req, max_size);
    }
    return max_size >= cfg->cpnt_bit_depth[cpnt] - qlevel;
}

/* EstimateBitsForGroup（group_p03.c）：P 模式组的估计位数。 */
static int subc_mc_estimate_bits_for_group(const subc_mc_cfg_t *cfg,
                                           const subc_mc_state_t *state,
                                           const subc_mc_group_t *group)
{
    int i, cpnt, unit;
    int max_size[SUBC_MC_MAX_UNITS];
    int total_size = 0;
    int size;
    int max_residual_size;
    int pred_size;
    int hpos;

    for (i = 0; i < SUBC_MC_MAX_UNITS; ++i)
        max_size[i] = 0;

    for (unit = 0; unit < cfg->units_per_group; ++unit) {
        for (i = 0; i < SUBC_MC_SAMPLES_PER_UNIT; ++i) {
            hpos = group->hpos + i - (cfg->pixels_in_group - 1) + cfg->unit_start_hpos[unit];
            if (hpos >= cfg->slice_width)
                continue;
            size = subc_mc_find_residual_size(group->quantized_residual[unit][i]);
            if (size > max_size[unit])
                max_size[unit] = size;
        }
        max_residual_size = subc_mc_max_residual_size(cfg, cfg->unit_ctype[unit], group->qp);
        if (max_size[unit] > max_residual_size)
            max_size[unit] = max_residual_size;
    }

    for (unit = 0; unit < cfg->units_per_group; ++unit) {
        cpnt = cfg->unit_ctype[unit];
        pred_size = subc_mc_qp_adj_pred_size(cfg, group, unit);
        if (max_size[unit] < pred_size)
            total_size += 1 + SUBC_MC_SAMPLES_PER_UNIT * pred_size;
        else if (max_size[unit] == subc_mc_max_residual_size(cfg, cpnt, group->qp) &&
                 unit != 0) /* 非首 unit 省略前缀 */
            total_size += (max_size[unit] - pred_size) + SUBC_MC_SAMPLES_PER_UNIT * max_size[unit];
        else
            total_size += 1 + (max_size[unit] - pred_size) +
                          SUBC_MC_SAMPLES_PER_UNIT * max_size[unit];
    }
    /* 前一组为 ICH 且 luma 非 maxsize 时加 1 bit。 */
    if (max_size[0] < subc_mc_max_residual_size(cfg, 0, group->qp) && state->prev_ich_selected)
        total_size += 1;

    return total_size;
}

/* IchDecision（group_p03.c）。 */
static int subc_mc_ich_decision(const subc_mc_cfg_t *cfg, const subc_mc_state_t *state,
                                const subc_mc_group_t *group, int adj_predicted_size,
                                int alt_size_to_generate)
{
    int p_mode_cost, ich_mode_cost;
    int bits_ich_mode, bits_p_mode;
    int log_err_ich_mode, log_err_p_mode;
    int max_err_p_mode[SUBC_MC_MAX_UNITS];
    int i;

    for (i = 0; i < cfg->units_per_group; ++i)
        max_err_p_mode[i] = 0;
    for (i = 0; i < cfg->units_per_group; ++i) {
        if (subc_mc_using_midpoint(cfg, group, i))
            max_err_p_mode[i] = SUBC_MC_MAX(max_err_p_mode[i], group->max_mid_error[i]);
        else
            max_err_p_mode[i] = SUBC_MC_MAX(max_err_p_mode[i], group->max_error[i]);
    }

    if (state->prev_ich_selected)
        bits_ich_mode = 1;
    else /* escape code 不需要前缀尾 1 */
        bits_ich_mode = alt_size_to_generate - adj_predicted_size;
    bits_ich_mode += SUBC_MC_ICH_BITS * cfg->ich_indices_in_group;

    log_err_p_mode = 0;
    log_err_ich_mode = 0;
    for (i = 0; i < cfg->units_per_group; ++i) {
        log_err_p_mode += subc_mc_ceil_log2(max_err_p_mode[i]);
        log_err_ich_mode += subc_mc_ceil_log2(group->max_ich_error[i]);
        if (cfg->dsc_version_minor == 1 && i == 0) {
            log_err_p_mode *= 2;
            log_err_ich_mode *= 2;
        }
    }

    bits_p_mode = subc_mc_estimate_bits_for_group(cfg, state, group);
    p_mode_cost = bits_p_mode + SUBC_MC_ICH_LAMBDA * log_err_p_mode;
    ich_mode_cost = bits_ich_mode + SUBC_MC_ICH_LAMBDA * log_err_ich_mode;

    if (cfg->dsc_version_minor == 2) { /* DSC 1.2：极平坦组允许误差略大的 ICH */
        const int very_flat = group->use_orig_is_flat ? group->orig_is_flat :
            subc_flat_check_orig(cfg->flatness, group->qp, group->orig_line, group->hpos);
        if (very_flat == SUBC_FLAT_VERY)
            return (log_err_ich_mode <= log_err_p_mode) && (ich_mode_cost < p_mode_cost);
        return ich_mode_cost < p_mode_cost;
    }
    /* DSC 1.1 */
    return (log_err_ich_mode <= log_err_p_mode) && (ich_mode_cost < p_mode_cost);
}

void subc_mc_init(subc_mc_state_t *state)
{
    if (!state)
        return;
    memset(state, 0, sizeof(*state));
}

int subc_mc_commit_group(subc_mc_state_t *state, const subc_mc_cfg_t *cfg,
                         const subc_mc_group_t *group, subc_mc_result_t *result)
{
    int unit, i, cpnt;
    int qlevel[SUBC_MC_MAX_UNITS];
    int adj_pred[SUBC_MC_MAX_UNITS];
    int ich_disallow = 0;
    int all_within_qerr;
    int start;
    int max_bits_per_group;
    int adj_fullness;
    int bug_fix_condition;
    int left_index;

    if (!state || !cfg || !group || !result)
        return -1;
    if (group->samp_mod_cnt < 1 || group->samp_mod_cnt > SUBC_MC_MAX_GROUP_PIXELS)
        return -1;
    if (group->hpos < cfg->pixels_in_group - 1)
        return -1;
    if (!group->curr_line || (cfg->dsc_version_minor == 2 && !group->orig_line && !group->use_orig_is_flat))
        return -1;

    memset(result, 0, sizeof(*result));

    /* --- VLCGroup force-MPP stuffing 判定（CBR/VBR 缓冲模型视图） --- */
    max_bits_per_group =
        (cfg->pixels_in_group * cfg->bits_per_pixel + 15) >> 4;
    adj_fullness = group->buffer_fullness;
    result->force_mpp = 0;
    bug_fix_condition = (cfg->bits_per_pixel * cfg->slice_width) & 0xf;
    if ((bug_fix_condition &&
         group->num_bits_chunk + max_bits_per_group + 8 == cfg->chunk_size * 8) ||
        group->num_bits_chunk + max_bits_per_group + 8 > cfg->chunk_size * 8) {
        /* chunk 末尾潜在下溢检查（假设发出调整位）。 */
        adj_fullness -= 8;
        if (adj_fullness < max_bits_per_group - cfg->units_per_group)
            result->force_mpp = 1;
    } else if (!cfg->vbr_enable && group->pixel_count >= cfg->initial_xmit_delay) {
        if (adj_fullness < max_bits_per_group - cfg->units_per_group)
            result->force_mpp = 1;
    }

    /* --- VLCUnit unit0 的 prevIchSelected 锁存 --- */
    state->prev_ich_selected = state->ich_selected;
    state->ich_selected = 0;

    for (unit = 0; unit < cfg->units_per_group; ++unit) {
        qlevel[unit] = subc_mc_map_qp_to_qlevel(cfg, group->qp, cfg->unit_ctype[unit]);
        adj_pred[unit] = subc_mc_qp_adj_pred_size(cfg, group, unit);
    }
    if (cfg->bits_per_component == 16 && 3 * qlevel[0] <= 3 - adj_pred[0])
        ich_disallow = 1; /* 16bpc 特例禁止 ICH */

    /* --- VLCUnit unit0 的 ICH 选择 --- */
    all_within_qerr = 1;
    for (i = 0; i < cfg->ich_indices_in_group; ++i) {
        if (!group->orig_within_qerr[i])
            all_within_qerr = 0;
    }
    if (group->force_p1_ich2 != 1 && all_within_qerr && !result->force_mpp && !ich_disallow) {
        int alt_size_to_generate;
        alt_size_to_generate =
            cfg->cpnt_bit_depth[0] + 1 - subc_mc_map_qp_to_qlevel(cfg, group->qp, 0);
        if (group->force_p1_ich2 == 2 ||
            subc_mc_ich_decision(cfg, state, group, adj_pred[0], alt_size_to_generate)) {
            state->ich_selected = 1;
            result->ich_selected = 1;
            state->rc_size_unit[0] =
                cfg->ich_indices_in_group * SUBC_MC_ICH_BITS + 1;
            for (i = 1; i < SUBC_MC_MAX_UNITS; ++i)
                state->rc_size_unit[i] = 0;
        }
    }

    if (!result->ich_selected) {
        /* --- VLCUnit P 模式逐 unit 决策（不含码流写出） --- */
        for (unit = 0; unit < cfg->units_per_group; ++unit) {
            int depth = cfg->cpnt_bit_depth[cfg->unit_ctype[unit]];
            int max_size = 0;
            int required[SUBC_MC_SAMPLES_PER_UNIT];
            int max_pfx_size;

            for (i = 0; i < SUBC_MC_SAMPLES_PER_UNIT; ++i) {
                required[i] = subc_mc_find_residual_size(group->quantized_residual[unit][i]);
                max_size = SUBC_MC_MAX(required[i], max_size);
            }
            if (result->force_mpp || max_size >= depth - qlevel[unit]) {
                /* 强制 MPP 或所需尺寸达到 bpc-qlevel：使用中点预测。 */
                max_size = depth - qlevel[unit];
                for (i = 0; i < SUBC_MC_SAMPLES_PER_UNIT; ++i)
                    required[i] = max_size;
            }

            max_pfx_size = subc_mc_max_residual_size(cfg, cfg->unit_ctype[unit], group->qp) +
                           (unit == 0 && !ich_disallow) - adj_pred[unit];

            /* 16bpc 特例：限制 SE 长度，必要时强制 MPP。 */
            if (cfg->bits_per_component == 16 && unit == 0 && qlevel[unit] == 0 &&
                ich_disallow) {
                if (max_pfx_size + 16 * SUBC_MC_SAMPLES_PER_UNIT > 61) {
                    int prefix_value;
                    max_pfx_size = prefix_value = 61 - 16 * SUBC_MC_SAMPLES_PER_UNIT;
                    if (prefix_value >= max_pfx_size) { /* 选择 MPP */
                        max_size = depth - qlevel[unit];
                        for (i = 0; i < SUBC_MC_SAMPLES_PER_UNIT; ++i)
                            required[i] = max_size;
                    }
                }
            }

            result->midpoint_selected[unit] = (max_size == depth - qlevel[unit]);
            state->rc_size_unit[unit] = max_size * SUBC_MC_SAMPLES_PER_UNIT + 1;
            result->predicted_size[unit] = subc_mc_predict_size(required);
        }
    } else {
        for (unit = 0; unit < SUBC_MC_MAX_UNITS; ++unit)
            result->predicted_size[unit] = group->predicted_size[unit];
    }

    for (unit = 0; unit < SUBC_MC_MAX_UNITS; ++unit)
        result->rc_size_unit[unit] = state->rc_size_unit[unit];

    /* --- 最终重建覆盖：先 MPP（UpdateMidpoint），后 ICH（UseICHistory）。
     * 只生成写请求，由 line_store 提交。 --- */
    start = group->hpos - cfg->pixels_in_group + 1;
    result->write_count = 0;
    for (i = 0; i < SUBC_MC_SAMPLES_PER_UNIT; ++i) {
        for (unit = 0; unit < cfg->units_per_group; ++unit) {
            cpnt = cfg->unit_ctype[unit];
            if (result->midpoint_selected[unit]) {
                subc_mc_write_t *w;
                if (result->write_count >= SUBC_MC_MAX_WRITES)
                    return -1;
                w = &result->writes[result->write_count++];
                w->cpnt = cpnt;
                w->index = start + cfg->unit_start_hpos[unit] + i + SUBC_MC_PADDING_LEFT;
                w->value = group->midpoint_recon[unit][i];
            }
        }
        if (start + i >= cfg->slice_width)
            break;
    }
    if (result->ich_selected) {
        for (i = 0; i < cfg->ich_indices_in_group; ++i) {
            for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
                subc_mc_write_t *w;
                if (result->write_count >= SUBC_MC_MAX_WRITES)
                    return -1;
                w = &result->writes[result->write_count++];
                w->cpnt = cpnt;
                w->index = start + i + SUBC_MC_PADDING_LEFT;
                w->value = (int)group->ich_pixels[i][cpnt];
            }
        }
    }

    /* --- leftRecon 提交（DSC_Algorithm 组末） --- */
    left_index = SUBC_MC_MIN(cfg->slice_width - 1, group->hpos) + SUBC_MC_PADDING_LEFT;
    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
        int lr = group->curr_line[cpnt][left_index];
        for (i = 0; i < result->write_count; ++i) {
            if (result->writes[i].cpnt == cpnt && result->writes[i].index == left_index)
                lr = result->writes[i].value;
        }
        result->left_recon[cpnt] = lr;
    }

    return 0;
}
