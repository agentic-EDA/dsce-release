/* Explicit reviewed sub-C: subc/slice_ctrl.c; copied without body rewriting. */
/*
 * DSCE v2 sub-C: slice controller next-state.
 * Source: chronon/full/include/slice_ctrl_unit.hpp (stage machine only).
 * Ports, tick, pending and queue semantics stay in the Chronon shell.
 */
#include "slice_ctrl.h"

#include <string.h>

#include "subc_leaf.h"

#define SC_MIN(a, b) ((a) < (b) ? (a) : (b))
#define SC_MAX(a, b) ((a) > (b) ? (a) : (b))

static void issue(subc_sc_state_t *s, uint32_t target, uint32_t opcode, int next,
                  uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                  subc_sc_command_t *command)
{
    s->target = (int)target;
    command->target = target;
    command->opcode = opcode;
    command->slice = s->slice;
    command->group = (uint32_t)s->group_count;
    command->arg0 = a0;
    command->arg1 = a1;
    command->arg2 = a2;
    command->arg3 = a3;
    s->command_pending = 1;
    s->waiting = 0;
    s->after = next;
}

void subc_sc_reset_slice(subc_sc_state_t *s, const subc_sc_cfg_t *cfg)
{
    s->target = SUBC_SC_TARGET_PF;
    s->init_index = 0;
    s->hpos = 0;
    s->vpos = 0;
    s->unit = 0;
    s->sample_index = 0;
    s->sample_count = SC_MIN(3, cfg->internal_width);
    s->group_count = 0;
    s->qp = 0;
    s->previous_qp = 0;
    s->new_quant = 0;
    s->group_bits = 0;
    s->packed_rc = 0;
    s->packed_predicted = 0;
    s->entropy_midpoint = 0;
    memset(s->rc_units, 0, sizeof(s->rc_units));
    memset(s->predicted_units, 0, sizeof(s->predicted_units));
    s->midpoint_mask = 0;
    s->ich_selected = 0;
    s->first_flat = -1;
    s->force_mpp = 0;
    s->buffer_fullness = 0;
    s->num_bits_chunk = 0;
    s->pixel_count = 0;
    s->flat_prev = 0;
    s->flat_prev_qp = 0;
    s->very_flat = 0;
    s->entropy_index = 0;
    s->post_mux_bits = 0;
    s->error = 0;
    s->chunk_count = 0;
    s->chunk_index = 0;
    s->last_hit = 0;
    s->last_lookup = 0;
    memset(s->last_pixels, 0, sizeof(s->last_pixels));
    s->done = 0;
    s->waiting = 0;
    s->command_pending = 0;
    s->xstart = (int)(s->slice % (uint32_t)cfg->slices_per_line) * cfg->slice_width;
    s->ystart = (int)(s->slice / (uint32_t)cfg->slices_per_line) * cfg->slice_height;
}

void subc_sc_init(subc_sc_state_t *s, const subc_sc_cfg_t *cfg, uint32_t core)
{
    memset(s, 0, sizeof(*s));
    s->slice = core;
    s->stage = SUBC_SC_INIT;
    s->after = SUBC_SC_INIT;
    subc_sc_reset_slice(s, cfg);
}

static int prepare_chunks(subc_sc_state_t *s, const subc_sc_cfg_t *cfg)
{
    if (cfg->vbr_enable) {
        int accumulated = 0;
        int i;
        for (i = 0; i < s->chunk_count; ++i) accumulated += s->chunk_sizes[i];
        if (s->chunk_count >= SUBC_SC_MAX_CHUNKS) return -1;
        s->chunk_sizes[s->chunk_count++] =
            SC_MAX(0, (int)(s->post_mux_bits / 8) - accumulated);
    } else {
        int i;
        if (cfg->slice_height > SUBC_SC_MAX_CHUNKS) return -1;
        for (i = 0; i < cfg->slice_height; ++i) s->chunk_sizes[i] = cfg->chunk_size;
        s->chunk_count = cfg->slice_height;
    }
    s->chunk_index = 0;
    return 0;
}

int subc_sc_step(subc_sc_state_t *s, const subc_sc_cfg_t *cfg, subc_sc_command_t *command)
{
    switch (s->stage) {
    case SUBC_SC_INIT:
        if (s->slice >= (uint32_t)cfg->slice_count) {
            s->stage = SUBC_SC_DONE;
            s->done = 1;
            return SUBC_SC_STEP_IDLE;
        }
        issue(s, (uint32_t)s->init_index, 1, SUBC_SC_INIT, (uint32_t)s->xstart,
              (uint32_t)s->ystart, 0, 0, command);
        if (++s->init_index == 13) s->after = SUBC_SC_FETCH_LINE;
        s->stage = SUBC_SC_INIT;
        return SUBC_SC_STEP_ISSUED;
    case SUBC_SC_FETCH_LINE:
        issue(s, SUBC_SC_TARGET_PF, 2, SUBC_SC_GROUP_UPDATE, (uint32_t)s->vpos,
              (uint32_t)s->xstart, (uint32_t)s->ystart, 0, command);
        break;
    case SUBC_SC_GROUP_UPDATE:
        issue(s, SUBC_SC_TARGET_ICH, 2, SUBC_SC_PQR, (uint32_t)s->hpos, (uint32_t)s->vpos,
              (uint32_t)(s->hpos > 0 ? s->hpos - 1 : 0), (uint32_t)s->ich_selected, command);
        break;
    case SUBC_SC_ICH_SAMPLE:
        issue(s, SUBC_SC_TARGET_ICH, 3, SUBC_SC_ICH_PIXELS,
              (uint32_t)(s->hpos + s->sample_index), (uint32_t)s->vpos,
              (uint32_t)s->qp, (uint32_t)s->sample_index, command);
        break;
    case SUBC_SC_ICH_PIXELS:
        issue(s, SUBC_SC_TARGET_ICH, 4, SUBC_SC_ICH_A, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_ICH_A:
        issue(s, SUBC_SC_TARGET_MODE, 6, SUBC_SC_ICH_B, (uint32_t)s->sample_index,
              (uint32_t)s->last_hit, (uint32_t)s->last_lookup, 0, command);
        break;
    case SUBC_SC_ICH_B:
        issue(s, SUBC_SC_TARGET_MODE, 7, SUBC_SC_ICH_C, (uint32_t)s->sample_index,
              (uint32_t)s->last_pixels[0], (uint32_t)s->last_pixels[1], 0, command);
        break;
    case SUBC_SC_ICH_C:
        issue(s, SUBC_SC_TARGET_MODE, 8, SUBC_SC_ENT_ICH, (uint32_t)s->sample_index,
              (uint32_t)s->last_pixels[2], (uint32_t)s->last_pixels[3], 0, command);
        s->entropy_index = 0;
        break;
    case SUBC_SC_ENT_ICH:
        issue(s, (uint32_t)(SUBC_SC_TARGET_ENT0 + s->entropy_index), 6, SUBC_SC_ENT_ICH,
              (uint32_t)s->sample_index, (uint32_t)s->last_hit, (uint32_t)s->last_lookup, 0, command);
        if (++s->entropy_index == cfg->num_ssps) s->after = SUBC_SC_FLAT;
        break;
    case SUBC_SC_FLAT:
        issue(s, SUBC_SC_TARGET_FLAT, 2, SUBC_SC_RC_APPLY_FLAT,
              (uint32_t)(s->hpos + s->sample_count - 1), (uint32_t)s->qp,
              (uint32_t)s->new_quant, (uint32_t)s->qp, command);
        break;
    case SUBC_SC_RC_APPLY_FLAT:
        issue(s, SUBC_SC_TARGET_RC, 10, SUBC_SC_RC_VIEW, (uint32_t)s->new_quant,
              (uint32_t)s->flat_prev_qp, 0, 0, command);
        break;
    case SUBC_SC_RC_VIEW:
        issue(s, SUBC_SC_TARGET_RC, 8, SUBC_SC_RC_FORCE, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_RC_FORCE:
        issue(s, SUBC_SC_TARGET_RC, 9, SUBC_SC_MODE_RC, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_MODE_RC:
        issue(s, SUBC_SC_TARGET_MODE, 9, SUBC_SC_MODE_FLAT, (uint32_t)s->buffer_fullness,
              (uint32_t)s->num_bits_chunk, (uint32_t)s->pixel_count, 0, command);
        break;
    case SUBC_SC_MODE_FLAT:
        issue(s, SUBC_SC_TARGET_MODE, 10, SUBC_SC_MODE_VPOS, (uint32_t)s->very_flat, 0, 0, 0, command);
        break;
    case SUBC_SC_MODE_VPOS:
        issue(s, SUBC_SC_TARGET_MODE, 11, SUBC_SC_MODE_PREDICTED, (uint32_t)s->vpos, 0, 0, 0, command);
        break;
    case SUBC_SC_MODE_PREDICTED:
        issue(s, SUBC_SC_TARGET_MODE, 5, SUBC_SC_MODE_DECIDE, s->packed_predicted, 0, 0, 0, command);
        break;
    case SUBC_SC_MODE_DECIDE:
        issue(s, SUBC_SC_TARGET_MODE, 2, SUBC_SC_MUX_BEGIN, (uint32_t)(s->hpos + 2),
              (uint32_t)s->qp, (uint32_t)s->previous_qp, (uint32_t)s->sample_count, command);
        break;
    case SUBC_SC_MUX_BEGIN:
        issue(s, SUBC_SC_TARGET_MUX, 2, SUBC_SC_ENTROPY_FLAT, 0, 0, 0, 0, command);
        s->entropy_index = 0;
        s->group_bits = 0;
        s->packed_rc = 0;
        s->packed_predicted = 0;
        s->entropy_midpoint = 0;
        memset(s->rc_units, 0, sizeof(s->rc_units));
        memset(s->predicted_units, 0, sizeof(s->predicted_units));
        break;
    case SUBC_SC_ENTROPY_FLAT:
        issue(s, (uint32_t)(SUBC_SC_TARGET_ENT0 + s->entropy_index), 7, SUBC_SC_ENTROPY_FLAT,
              s->flat_prev & 0xffu, (s->flat_prev >> 8) & 0xffu, 0, 0, command);
        if (++s->entropy_index == cfg->num_ssps) {
            s->after = SUBC_SC_ENTROPY_CODE;
            s->entropy_index = 0;
        }
        break;
    case SUBC_SC_ENTROPY_CODE:
        issue(s, (uint32_t)(SUBC_SC_TARGET_ENT0 + s->entropy_index), 2, SUBC_SC_ENTROPY_CODE,
              (uint32_t)((s->ich_selected << 1) | s->force_mpp), (uint32_t)s->qp, 0,
              (uint32_t)s->sample_count, command);
        if (++s->entropy_index == cfg->num_ssps) s->after = SUBC_SC_MUX_END;
        break;
    case SUBC_SC_MUX_END:
        issue(s, SUBC_SC_TARGET_MUX, 3, SUBC_SC_ENTROPY_DETAIL, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_ENTROPY_DETAIL:
        issue(s, SUBC_SC_TARGET_ENT0, 3, SUBC_SC_MODE_COMMIT, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_MODE_COMMIT:
        issue(s, SUBC_SC_TARGET_MODE, 3, SUBC_SC_RC_SET_ENT, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_RC_SET_ENT:
        issue(s, SUBC_SC_TARGET_RC, 5, SUBC_SC_RC_CREDIT, s->packed_rc, s->packed_predicted,
              s->midpoint_mask,
              (uint32_t)((s->ich_selected & 1) | ((s->first_flat + 1) << 1)), command);
        break;
    case SUBC_SC_RC_CREDIT:
        issue(s, SUBC_SC_TARGET_RC, 2, SUBC_SC_RC_UPDATE, (uint32_t)s->group_bits, 0, 0, 0, command);
        break;
    case SUBC_SC_RC_UPDATE:
        issue(s, SUBC_SC_TARGET_RC, 3, SUBC_SC_RC_EVENT, (uint32_t)s->vpos,
              (uint32_t)s->sample_count, 0, 0, command);
        break;
    case SUBC_SC_RC_EVENT:
        issue(s, SUBC_SC_TARGET_RC, 4, SUBC_SC_RC_EVENT, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_LINE_OUTPUT:
        issue(s, SUBC_SC_TARGET_OUTPUT, 2, SUBC_SC_LINE_ADVANCE, (uint32_t)s->vpos, 0, 0, 0, command);
        break;
    case SUBC_SC_LINE_ADVANCE:
        issue(s, SUBC_SC_TARGET_LS, 2, SUBC_SC_BP_LINE, (uint32_t)s->vpos, 0, 0, 0, command);
        break;
    case SUBC_SC_BP_LINE:
        issue(s, SUBC_SC_TARGET_BP, 2, SUBC_SC_NEXT_LINE, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_NEXT_LINE:
        if (++s->vpos < cfg->slice_height) {
            s->hpos = 0;
            s->sample_index = 0;
            s->sample_count = SC_MIN(3, cfg->internal_width);
            s->stage = SUBC_SC_FETCH_LINE;
        } else {
            s->stage = SUBC_SC_MUX_DRAIN;
        }
        return SUBC_SC_STEP_IDLE;
    case SUBC_SC_MUX_DRAIN:
        issue(s, SUBC_SC_TARGET_MUX, 4, SUBC_SC_MUX_DRAIN, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_RC_PAD:
        issue(s, SUBC_SC_TARGET_RC, 7, SUBC_SC_RC_PAD_EVENT, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_RC_PAD_EVENT:
        issue(s, SUBC_SC_TARGET_RC, 4, SUBC_SC_RC_PAD_EVENT, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_SET_CHUNKS:
        issue(s, SUBC_SC_TARGET_MUX, 5, SUBC_SC_SET_CHUNKS, (uint32_t)s->chunk_index,
              (uint32_t)s->chunk_sizes[s->chunk_index],
              s->slice % (uint32_t)cfg->slices_per_line,
              s->slice / (uint32_t)cfg->slices_per_line, command);
        if (++s->chunk_index == s->chunk_count) s->after = SUBC_SC_MUX_EMIT;
        break;
    case SUBC_SC_MUX_EMIT:
        issue(s, SUBC_SC_TARGET_MUX, 6, SUBC_SC_SLICE_FINALIZE, 0, 0, 0, 0, command);
        break;
    case SUBC_SC_SLICE_FINALIZE:
        issue(s, SUBC_SC_TARGET_OUTPUT, 3, SUBC_SC_NEXT_SLICE, (uint32_t)s->post_mux_bits, 0, 0, 0, command);
        break;
    case SUBC_SC_NEXT_SLICE:
        return SUBC_SC_STEP_STATUS;
    case SUBC_SC_DONE:
        s->done = 1;
        return SUBC_SC_STEP_IDLE;
    default:
        return SUBC_SC_STEP_IDLE;
    }
    return SUBC_SC_STEP_ISSUED;
}

void subc_sc_status_sent(subc_sc_state_t *s, const subc_sc_cfg_t *cfg)
{
    s->slice += 2;
    if (s->slice >= (uint32_t)cfg->slice_count) {
        s->stage = SUBC_SC_DONE;
    } else {
        subc_sc_reset_slice(s, cfg);
        s->stage = SUBC_SC_INIT;
    }
}

static int32_t bits_i32(uint32_t value)
{
    return (int32_t)value;
}

void subc_sc_accept(subc_sc_state_t *s, const subc_sc_cfg_t *cfg,
                    uint32_t status, uint32_t value0, uint32_t value1, uint32_t value2)
{
    if (status == 1 && s->stage != SUBC_SC_RC_EVENT && s->stage != SUBC_SC_RC_PAD_EVENT &&
        s->stage != SUBC_SC_MUX_DRAIN) {
        s->command_pending = 1;
        s->waiting = 0;
        return;
    }
    if (status > 1) {
        s->error = (int)status;
        s->stage = SUBC_SC_DONE;
        s->done = 1;
        s->waiting = 0;
        s->command_pending = 0;
        return;
    }
    switch (s->stage) {
    case SUBC_SC_ICH_PIXELS:
        s->last_pixels[1] = (int)value0;
        s->last_pixels[2] = (int)value1;
        s->last_pixels[3] = (int)value2;
        break;
    case SUBC_SC_FLAT:
        s->new_quant = bits_i32(value0) & 0xff;
        s->flat_prev_qp = (bits_i32(value0) >> 8) & 0xff;
        s->flat_prev = value1;
        s->very_flat = bits_i32(value2);
        s->stage = SUBC_SC_RC_APPLY_FLAT;
        return;
    case SUBC_SC_RC_VIEW:
        s->buffer_fullness = bits_i32(value0);
        s->num_bits_chunk = bits_i32(value1);
        s->pixel_count = bits_i32(value2);
        break;
    case SUBC_SC_RC_FORCE:
        s->force_mpp = (int)value0;
        break;
    case SUBC_SC_MODE_DECIDE:
        s->force_mpp = (int)value0;
        s->ich_selected = (int)value1;
        break;
    case SUBC_SC_ENTROPY_CODE: {
        uint32_t slot = (uint32_t)s->target - SUBC_SC_TARGET_ENT0;
        uint32_t predicted;
        if (slot > 3) slot = 3;
        predicted = (value2 >> (slot * 8)) & 0xffu;
        s->group_bits += (int)value0;
        s->rc_units[slot] = (value1 >> (slot * 8)) & 0xffu;
        s->predicted_units[slot] = predicted & 0x7fu;
        s->entropy_midpoint |= ((predicted >> 7) & 1u) << slot;
        s->packed_rc = s->rc_units[0] | (s->rc_units[1] << 8) |
                       (s->rc_units[2] << 16) | (s->rc_units[3] << 24);
        s->packed_predicted = s->predicted_units[0] | (s->predicted_units[1] << 8) |
                              (s->predicted_units[2] << 16) | (s->predicted_units[3] << 24);
        break;
    }
    case SUBC_SC_ENTROPY_DETAIL:
        s->midpoint_mask = s->entropy_midpoint;
        s->first_flat = bits_i32(value1);
        s->ich_selected = (int)value2;
        break;
    case SUBC_SC_RC_UPDATE:
        s->new_quant = (int)value0;
        s->previous_qp = s->qp;
        s->qp = (int)value1;
        break;
    case SUBC_SC_RC_EVENT:
        if (status == 1) {
            ++s->group_count;
            if (s->hpos + 3 < cfg->internal_width) {
                s->hpos += 3;
                s->sample_index = 0;
                s->sample_count = SC_MIN(3, cfg->internal_width - s->hpos);
                s->stage = SUBC_SC_GROUP_UPDATE;
            } else {
                s->stage = SUBC_SC_LINE_OUTPUT;
            }
            return;
        }
        if (value0 == 1 && s->chunk_count < SUBC_SC_MAX_CHUNKS)
            s->chunk_sizes[s->chunk_count++] = (int)value1;
        if (value0 >= 3 && value0 <= 5) s->error = (int)value0;
        s->after = SUBC_SC_RC_EVENT;
        break;
    case SUBC_SC_RC_PAD_EVENT:
        if (value0 == 1 && s->chunk_count < SUBC_SC_MAX_CHUNKS)
            s->chunk_sizes[s->chunk_count++] = (int)value1;
        if (value0 >= 3 && value0 <= 5) s->error = (int)value0;
        if (status == 1) {
            if (s->chunk_count < cfg->slice_height - 1) {
                s->after = SUBC_SC_RC_PAD;
            } else {
                prepare_chunks(s, cfg);
                s->after = SUBC_SC_SET_CHUNKS;
            }
        } else {
            s->after = SUBC_SC_RC_PAD_EVENT;
        }
        break;
    case SUBC_SC_MUX_DRAIN:
        s->post_mux_bits = (int64_t)bits_i32(value1);
        if (value0) {
            s->after = SUBC_SC_MUX_DRAIN;
        } else if (cfg->vbr_enable && s->chunk_count < cfg->slice_height - 1) {
            s->after = SUBC_SC_RC_PAD;
        } else {
            prepare_chunks(s, cfg);
            s->after = SUBC_SC_SET_CHUNKS;
        }
        break;
    default:
        break;
    }
    if (s->stage == SUBC_SC_ICH_SAMPLE) {
        s->last_hit = (int)value0;
        s->last_lookup = (int)value1;
        s->last_pixels[0] = (int)value2;
    }
    if (s->stage == SUBC_SC_ENT_ICH && s->entropy_index == cfg->num_ssps &&
        s->sample_index + 1 < s->sample_count) {
        ++s->sample_index;
        s->unit = 0;
        s->stage = SUBC_SC_PQR;
        return;
    }
    s->stage = s->after;
}

int subc_sc_pqr_request(const subc_sc_state_t *s, const subc_sc_cfg_t *cfg, subc_sc_pqr_t *out)
{
    int cpnt;
    if (!s || !cfg || !out) return 0;
    if (s->unit < 0 || s->unit >= cfg->units_per_group) return 0;
    cpnt = cfg->unit_ctype[s->unit];
    out->slice = s->slice;
    out->hpos = (uint32_t)(s->hpos + s->sample_index);
    out->vpos = (uint32_t)s->vpos;
    out->sample = (uint32_t)s->sample_index;
    out->unit = (uint32_t)s->unit;
    out->qp = s->qp;
    out->qlevel = subc_map_qp_to_qlevel(s->qp, cpnt, cfg->native_420,
                                        cfg->dsc_version_minor,
                                        cfg->cpnt_depth[0], cfg->cpnt_depth[cpnt],
                                        cfg->quant_luma, cfg->quant_chroma);
    out->component_depth = cfg->cpnt_depth[cpnt];
    return 1;
}

void subc_sc_pqr_sent(subc_sc_state_t *s, const subc_sc_cfg_t *cfg)
{
    if (!s || !cfg) return;
    if (++s->unit >= cfg->units_per_group) {
        s->unit = 0;
        s->stage = SUBC_SC_ICH_SAMPLE;
    }
}
