/* Explicit reviewed sub-C: subc/block_prediction.c; copied without body rewriting. */
/*
 * DSCE v2 sub-C: block_prediction 实现。见 block_prediction.h 的契约说明。
 * 算术与状态转移逐行对应 G1 functional C group_p03.c BlockPredSearch；
 * 任何差异都会被 scripts/g3_subc_decision.py 的定向对拍暴露。
 */
#include "block_prediction.h"

#include <string.h>

#define SUBC_BP_MIN(a, b) ((a) < (b) ? (a) : (b))
#define SUBC_BP_ABS(a) ((a) < 0 ? -(a) : (a))

void subc_bp_init(subc_bp_state_t *state, const subc_bp_cfg_t *cfg)
{
    int blocks;
    if (!state || !cfg)
        return;
    memset(state, 0, sizeof(*state));
    blocks = (cfg->slice_width + SUBC_BP_PRED_BLK_SIZE - 1) / SUBC_BP_PRED_BLK_SIZE;
    if (blocks > SUBC_BP_MAX_BLOCKS)
        blocks = SUBC_BP_MAX_BLOCKS;
    state->pred_blocks = blocks;
    /* prevLinePred 全部为 PT_MAP(0)：行尾部分块永不提交（memset 已覆盖）。 */
}

int subc_bp_process_sample(subc_bp_state_t *state, const subc_bp_cfg_t *cfg,
                           int cpnt, int hpos, const int *curr_line_padded,
                           int *committed_pred)
{
    int i, j;
    int candidate_vector;
    int pred_x;
    int pixel_mod_cnt;
    int min_err;
    int min_pred;
    int cursamp;
    int pixdiff;
    int bp_sads[SUBC_BP_RANGE];
    int modified_abs_diff;
    int max_cpnt;
    int recon_x;
    int min_bp_vector, max_bp_vector;
    int idx;

    if (!state || !cfg || !curr_line_padded)
        return -1;
    if (cpnt < 0 || cpnt >= SUBC_BP_MAX_COMPONENTS)
        return -1;
    if (hpos < 0 || hpos >= cfg->slice_width || hpos / SUBC_BP_PRED_BLK_SIZE >= state->pred_blocks)
        return -1;

    /* native_420：仅亮度分量 0/1 参与（reference 早退，无状态变化）。 */
    max_cpnt = cfg->num_components - 1;
    if (cfg->native_420) {
        if (cpnt > 1)
            return 0;
        max_cpnt = 1;
    }

    if (hpos == 0) {
        /* 行首复位预测累加器（reference hPos==0 分支）。 */
        state->bp_count = 0;
        state->last_edge_count = 10; /* 人为大的初始条件 */
        for (i = 0; i < cfg->num_components; ++i)
            for (j = 0; j < SUBC_BP_SIZE; ++j)
                for (candidate_vector = 0; candidate_vector < SUBC_BP_RANGE; ++candidate_vector)
                    state->last_err[i][j][candidate_vector] = 0;
    }

    /* 相邻像素差分的边缘计数。 */
    recon_x = curr_line_padded[SUBC_BP_PADDING_LEFT + hpos];
    if (hpos > 0)
        pixdiff = recon_x - curr_line_padded[SUBC_BP_PADDING_LEFT + hpos - 1];
    else
        pixdiff = recon_x - (1 << (cfg->cpnt_bit_depth[cpnt] - 1));
    pixdiff = SUBC_BP_ABS(pixdiff);
    if (cpnt == 0)
        state->edge_detected = 0;
    if (pixdiff > (SUBC_BP_EDGE_STRENGTH << (cfg->bits_per_component - 8)))
        state->edge_detected = 1;
    if (cpnt == max_cpnt) {
        if (state->edge_detected)
            state->last_edge_count = 0;
        else
            state->last_edge_count++;
    }

    cursamp = (hpos / SUBC_BP_PRED_BLK_SIZE) % SUBC_BP_SIZE;

    pixel_mod_cnt = hpos % SUBC_BP_PRED_BLK_SIZE;
    for (candidate_vector = 0; candidate_vector < SUBC_BP_RANGE; ++candidate_vector) {
        if (pixel_mod_cnt == 0)
            state->pred_err[cpnt][candidate_vector] = 0;

        /* PT_BLOCK+cv 的 SamplePredict 只读 currLine：p = currLine[max(hpos-1-cv, -PADDING)]。 */
        if (hpos > candidate_vector)
            pred_x = curr_line_padded[SUBC_BP_PADDING_LEFT + hpos - 1 - candidate_vector];
        else
            pred_x = 1 << (cfg->cpnt_bit_depth[cpnt] - 1);

        pixdiff = recon_x - pred_x;
        pixdiff = SUBC_BP_ABS(pixdiff);
        modified_abs_diff = SUBC_BP_MIN(pixdiff >> (cfg->cpnt_bit_depth[cpnt] - 7), 0x3f);
        /* 每像素差分钳位 6 bit，3 像素 predErr 为 8 bit。 */
        state->pred_err[cpnt][candidate_vector] += modified_abs_diff;
    }

    if (pixel_mod_cnt != SUBC_BP_PRED_BLK_SIZE - 1)
        return 0;

    /* 记录最近 3 个 3 像素块 SAD。 */
    for (candidate_vector = 0; candidate_vector < SUBC_BP_RANGE; ++candidate_vector)
        state->last_err[cpnt][cursamp][candidate_vector] = state->pred_err[cpnt][candidate_vector];

    if (cpnt < max_cpnt)
        return 0; /* SAD 跨全部组件，等待最后一个分量。 */

    for (candidate_vector = 0; candidate_vector < SUBC_BP_RANGE; ++candidate_vector) {
        bp_sads[candidate_vector] = 0;
        for (i = 0; i < SUBC_BP_SIZE; ++i) {
            int sad3x1 = 0;
            for (j = 0; j < cfg->num_components; ++j)
                sad3x1 += state->last_err[j][i][candidate_vector];
            sad3x1 = SUBC_BP_MIN(511, sad3x1); /* 9 bit */
            bp_sads[candidate_vector] += sad3x1; /* 11 bit */
        }
        bp_sads[candidate_vector] >>= 3; /* 截断为 8 bit 比较 */
    }

    min_err = bp_sads[0];
    min_pred = SUBC_BP_PT_MAP;
    min_bp_vector = 3;
    max_bp_vector = 10;
    for (candidate_vector = min_bp_vector - 1; candidate_vector <= max_bp_vector - 1;
         ++candidate_vector) {
        /* 严格小于：并列时保留较小向量。 */
        if (min_err > bp_sads[candidate_vector]) {
            min_err = bp_sads[candidate_vector];
            min_pred = candidate_vector + SUBC_BP_PT_BLOCK;
        }
    }

    if (cfg->block_pred_enable && hpos >= 9) { /* 第 10 个像素起允许选择 */
        if (min_pred > SUBC_BP_PT_BLOCK)
            state->bp_count++;
        else
            state->bp_count = 0;
    }
    idx = hpos / SUBC_BP_PRED_BLK_SIZE;
    if (state->bp_count >= 3 && state->last_edge_count < SUBC_BP_EDGE_COUNT)
        state->prev_line_pred[idx] = (unsigned char)min_pred;
    else
        state->prev_line_pred[idx] = SUBC_BP_PT_MAP;
    if (committed_pred)
        *committed_pred = (int)state->prev_line_pred[idx];
    return 1;
}
