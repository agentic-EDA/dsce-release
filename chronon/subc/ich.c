/* Explicit reviewed sub-C: subc/ich.c; copied without body rewriting. */
/*
 * DSCE v2 sub-C: ich 实现。见 ich.h 的契约说明。
 */
#include "ich.h"

#include <string.h>

#define SUBC_ICH_MIN(a, b) ((a) < (b) ? (a) : (b))
#define SUBC_ICH_MAX(a, b) ((a) > (b) ? (a) : (b))
#define SUBC_ICH_CLAMP(x, lo, hi) ((x) < (lo) ? (lo) : ((x) > (hi) ? (hi) : (x)))
#define SUBC_ICH_ABS(a) ((a) < 0 ? -(a) : (a))
#define SUBC_ICH_LARGE_INT (1 << 30)

static const int subc_ich_quant_divisor[] = {
    1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536
};

/* MapQpToQlevel 语义（group_p01.c）。 */
static int subc_ich_map_qp_to_qlevel(const subc_ich_cfg_t *cfg, int qp, int cpnt)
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

static int subc_ich_first_line(const subc_ich_cfg_t *cfg, int vpos)
{
    return vpos == 0 || (cfg->native_420 && vpos == 1);
}

void subc_ich_init(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                   const int *init_values)
{
    int i, j;
    if (!state || !cfg)
        return;
    memset(state, 0, sizeof(*state));
    for (i = 0; i < cfg->num_components && i < SUBC_ICH_MAX_COMPONENTS; ++i)
        for (j = 0; j < SUBC_ICH_SIZE; ++j)
            state->pixels[i][j] = (unsigned)init_values[i];
}

void subc_ich_begin_group(subc_ich_state_t *state)
{
    int i;
    if (!state)
        return;
    for (i = 0; i < SUBC_ICH_MAX_GROUP_PIXELS; ++i)
        state->orig_within_qerr[i] = 1;
}

void subc_ich_lookup(const subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                     int entry, unsigned *p, int hpos, int first_line_flag,
                     int is_odd_line, const int *const prev_line[])
{
    int reserved;
    int i;

    if (!state || !cfg || !p)
        return;
    memset(p, 0, sizeof(unsigned) * SUBC_ICH_MAX_COMPONENTS);

    reserved = SUBC_ICH_SIZE - SUBC_ICH_PIXELS_ABOVE;

    /* 以组中心像素为基准，保持上一行历史项在左右边缘唯一。 */
    hpos = (hpos / cfg->pixels_in_group) * cfg->pixels_in_group + cfg->pixels_in_group / 2;
    if (cfg->native_420 || cfg->native_422)
        hpos = SUBC_ICH_CLAMP(hpos, 2, cfg->slice_width - 1 - 2);
    else
        hpos = SUBC_ICH_CLAMP(hpos, SUBC_ICH_PIXELS_ABOVE / 2,
                              cfg->slice_width - 1 - (SUBC_ICH_PIXELS_ABOVE / 2));
    if (!first_line_flag && entry >= reserved) {
        if (cfg->native_420) {
            int offset;
            offset = (entry - reserved + 1) >> 1;
            if ((entry - reserved) & 1) {
                p[0] = (unsigned)prev_line[0][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[1] = (unsigned)prev_line[1][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[2] = (unsigned)prev_line[2 + is_odd_line][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
            } else {
                p[0] = (unsigned)prev_line[1][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[1] = (unsigned)prev_line[0][hpos + offset - 1 + SUBC_ICH_PADDING_LEFT];
                p[2] = (unsigned)prev_line[2 + is_odd_line][hpos + offset - 1 + SUBC_ICH_PADDING_LEFT];
            }
        } else if (cfg->native_422) {
            int offset;
            offset = (entry - reserved + 1) >> 1;
            if ((entry - reserved) & 1) {
                p[0] = (unsigned)prev_line[0][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[1] = (unsigned)prev_line[1][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[2] = (unsigned)prev_line[2][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[3] = (unsigned)prev_line[3][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
            } else {
                p[0] = (unsigned)prev_line[3][hpos + offset - 2 + SUBC_ICH_PADDING_LEFT];
                p[1] = (unsigned)prev_line[1][hpos + offset - 1 + SUBC_ICH_PADDING_LEFT];
                p[2] = (unsigned)prev_line[2][hpos + offset - 1 + SUBC_ICH_PADDING_LEFT];
                p[3] = (unsigned)prev_line[0][hpos + offset - 1 + SUBC_ICH_PADDING_LEFT];
            }
        } else {
            p[0] = (unsigned)prev_line[0][hpos + (entry - reserved) - (SUBC_ICH_PIXELS_ABOVE / 2) + SUBC_ICH_PADDING_LEFT];
            p[1] = (unsigned)prev_line[1][hpos + (entry - reserved) - (SUBC_ICH_PIXELS_ABOVE / 2) + SUBC_ICH_PADDING_LEFT];
            p[2] = (unsigned)prev_line[2][hpos + (entry - reserved) - (SUBC_ICH_PIXELS_ABOVE / 2) + SUBC_ICH_PADDING_LEFT];
        }
    } else {
        for (i = 0; i < cfg->num_components; ++i)
            p[i] = state->pixels[i][entry];
    }
}

int subc_ich_orig_within_qerr(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                              int hpos, int vpos, int qp, int samp_mod_cnt,
                              const int *const orig_line[],
                              const int *const prev_line[])
{
    int max_qerr[SUBC_ICH_MAX_COMPONENTS];
    int hit;
    int diff, absdiff;
    unsigned orig;
    int cpnt;
    unsigned ich_pixel[SUBC_ICH_MAX_COMPONENTS];
    int modified_qp;
    int i, j;

    if (!state || !cfg || !orig_line || !prev_line)
        return -1;
    if (samp_mod_cnt < 0 || samp_mod_cnt >= SUBC_ICH_MAX_GROUP_PIXELS)
        return -1;

    state->orig_within_qerr[samp_mod_cnt] = 0; /* 先假设不在量化误差内 */

    if (hpos == 0 && vpos == 0)
        return 0; /* slice 首组历史为空，不能使用 ICH */

    modified_qp = SUBC_ICH_MIN(2 * cfg->bits_per_component - 1, qp + 2);

    for (i = 0; i < cfg->num_components; ++i)
        max_qerr[i] = subc_ich_quant_divisor[subc_ich_map_qp_to_qlevel(cfg, modified_qp, i)] / 2;

    if ((!cfg->native_420 && vpos > 0) || (cfg->native_420 && vpos > 1)) {
        /* 非首行：UL/U/UR 保留项恒有效。 */
        for (i = SUBC_ICH_SIZE - SUBC_ICH_PIXELS_ABOVE; i < SUBC_ICH_SIZE; ++i)
            state->valid[i] = 1;
    }

    hit = 0;
    for (j = 0; j < SUBC_ICH_SIZE; ++j) {
        if (!state->valid[j])
            continue;
        hit = 1;
        subc_ich_lookup(state, cfg, j, ich_pixel, hpos,
                        subc_ich_first_line(cfg, vpos), vpos % 2, prev_line);
        for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
            orig = (unsigned)orig_line[cpnt][hpos + SUBC_ICH_PADDING_LEFT];
            diff = (int)ich_pixel[cpnt] - (int)orig;
            absdiff = SUBC_ICH_ABS(diff);
            if (absdiff > max_qerr[cpnt])
                hit = 0;
        }
        if (hit)
            break;
    }
    if (!hit)
        return 0;

    state->orig_within_qerr[samp_mod_cnt] = 1;
    return 1;
}

int subc_ich_pick_best(const subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                       int hpos, const unsigned *orig, const int *const prev_line[],
                       int vpos)
{
    int j, best, lowest_sad;
    int diff0, diff1, diff2, diff3, weighted_sad;
    unsigned ich_pixel[SUBC_ICH_MAX_COMPONENTS];
    int first_line_flag;

    if (!state || !cfg || !orig || !prev_line)
        return -1;

    lowest_sad = SUBC_ICH_LARGE_INT;
    best = SUBC_ICH_ALL_MISS;

    first_line_flag = subc_ich_first_line(cfg, vpos);

    for (j = 0; j < SUBC_ICH_SIZE; ++j) {
        if (!state->valid[j])
            continue;
        weighted_sad = 0;
        subc_ich_lookup(state, cfg, j, ich_pixel, hpos, first_line_flag, vpos % 2, prev_line);
        diff0 = (int)ich_pixel[0] - (int)orig[0];
        diff1 = (int)ich_pixel[1] - (int)orig[1];
        diff2 = (int)ich_pixel[2] - (int)orig[2];
        diff3 = (int)ich_pixel[3] - (int)orig[3];

        if (cfg->native_422)
            weighted_sad = 2 * SUBC_ICH_ABS(diff0) + SUBC_ICH_ABS(diff1) +
                           SUBC_ICH_ABS(diff2) + 2 * SUBC_ICH_ABS(diff3);
        else if (!cfg->native_420 || cfg->dsc_version_minor == 1)
            weighted_sad = 2 * SUBC_ICH_ABS(diff0) + SUBC_ICH_ABS(diff1) + SUBC_ICH_ABS(diff2);
        else
            weighted_sad = SUBC_ICH_ABS(diff0) + SUBC_ICH_ABS(diff1) + SUBC_ICH_ABS(diff2);
        if (lowest_sad > weighted_sad) {
            lowest_sad = weighted_sad;
            best = j;
        }
    }

    return best; /* 全 miss 时返回 SUBC_ICH_ALL_MISS（reference 打印并返回 99） */
}

void subc_ich_update_element(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                             const unsigned *recon, int lookup_hpos, int vpos,
                             int ich_selected, const int *const prev_line[])
{
    int hit, j;
    int loc;
    int cpnt;
    unsigned ich_pixel[SUBC_ICH_MAX_COMPONENTS];
    int reserved;
    int first_line_flag;

    if (!state || !cfg || !recon || !prev_line)
        return;

    first_line_flag = subc_ich_first_line(cfg, vpos);

    /* 为首行之外的 UL/U/UR 保留位置。 */
    reserved = first_line_flag ? SUBC_ICH_SIZE : (SUBC_ICH_SIZE - SUBC_ICH_PIXELS_ABOVE);

    hit = 0;
    loc = reserved - 1; /* 未命中时删除 LRU */
    for (j = 0; j < reserved; ++j) {
        if (!state->valid[j]) { /* 任意空项均可替换 */
            loc = j;
            break;
        }
        subc_ich_lookup(state, cfg, j, ich_pixel, lookup_hpos, first_line_flag, vpos % 2,
                        prev_line);
        hit = 1;
        for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
            if (ich_pixel[cpnt] != recon[cpnt])
                hit = 0;
        }
        if (hit && ich_selected) {
            loc = j;
            break;
        }
    }

    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt) {
        /* 从当前位置删除（或删除 LRU），再作为 MRU 插入。 */
        for (j = loc; j > 0; --j)
            state->pixels[cpnt][j] = state->pixels[cpnt][j - 1];
        state->valid[loc] = 1;
        state->pixels[cpnt][0] = recon[cpnt];
        state->valid[0] = 1;
    }
}

void subc_ich_update_sample(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                            int hpos, int vpos, int lookup_hpos, int ich_selected,
                            const int *const curr_line[], const int *const prev_line[],
                            int *cleared, int *updated)
{
    int i, cpnt;
    unsigned p[SUBC_ICH_MAX_COMPONENTS];
    int hpos_prev_group;

    if (cleared)
        *cleared = 0;
    if (updated)
        *updated = 0;
    if (!state || !cfg || !curr_line || !prev_line)
        return;
    hpos_prev_group = hpos - cfg->pixels_in_group;
    if (hpos == 0 && (vpos == 0 || cfg->multi_slice_per_line)) {
        for (i = 0; i < SUBC_ICH_SIZE; ++i)
            state->valid[i] = 0;
        if (cleared)
            *cleared = 1;
    }
    if (hpos_prev_group < 0)
        return;
    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt)
        p[cpnt] = (unsigned)curr_line[cpnt][hpos_prev_group + SUBC_ICH_PADDING_LEFT];
    subc_ich_update_element(state, cfg, p, lookup_hpos, vpos, ich_selected, prev_line);
    if (updated)
        *updated = 1;
}

void subc_ich_update(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                     int hpos, int vpos, int lookup_hpos, int ich_selected,
                     const int *const curr_line[], const int *const prev_line[],
                     int *cleared, int *updated)
{
    int i;

    if (cleared)
        *cleared = 0;
    if (updated)
        *updated = 0;
    if (!state || !cfg || !curr_line || !prev_line)
        return;
    for (i = 0; i < cfg->pixels_in_group; ++i) {
        int sample_cleared = 0, sample_updated = 0;
        subc_ich_update_sample(state, cfg, hpos + i, vpos, lookup_hpos, ich_selected,
                               curr_line, prev_line, &sample_cleared, &sample_updated);
        if (cleared)
            *cleared |= sample_cleared;
        if (updated)
            *updated += sample_updated;
    }
}
