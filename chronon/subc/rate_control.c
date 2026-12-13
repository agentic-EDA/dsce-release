/* Explicit reviewed sub-C: subc/rate_control.c; copied without body rewriting. */
/* DSCE v2 sub-C module: rate control implementation.
 * See rate_control.h for the module contract.  The arithmetic mirrors the
 * frozen VESA DSC 1.63 reference (dsc_codec.c CalcFullnessOffset/
 * RemoveBitsEncoderBuffer/RateControl and the DSC_Algorithm caller steps)
 * statement by statement; exit(1) paths become events plus the sticky
 * error_occurred flag.
 */
#include "rate_control.h"

#include <string.h>

#define SUBC_MIN(a, b) ((a) < (b) ? (a) : (b))
#define SUBC_MAX(a, b) ((a) > (b) ? (a) : (b))
#define SUBC_CLAMP(x, lo, hi) SUBC_MIN(SUBC_MAX((x), (lo)), (hi))

#define SUBC_RC_SCALE_BINARY_POINT 3
#define SUBC_RC_OFFSET_FRACTIONAL_BITS 11

static int overflow_avoid_threshold(const subc_rc_config_t *config)
{
    return config->native_422 ? -224 : -172;
}

static int bit_save_thresh(const subc_rc_config_t *config)
{
    /* cpntBitDepth[0] + cpntBitDepth[1] - 2 (InitializeDSCState derivation) */
    int depth1 = config->bits_per_component;

    if (config->convert_rgb && config->bits_per_component != 16)
        depth1++;
    return config->bits_per_component + depth1 - 2;
}

static void push_event(subc_rc_result_t *result, int type, int value)
{
    subc_rc_event_t *event;

    if (!result || result->event_count >= SUBC_RC_MAX_EVENTS)
        return;
    event = &result->events[result->event_count++];
    event->type = type;
    event->value = value;
}

int subc_rc_init(subc_rc_state_t *state, const subc_rc_config_t *config)
{
    if (!state || !config)
        return SUBC_RC_ERR_ARG;
    if (config->units_per_group < 1 ||
        config->units_per_group > SUBC_RC_MAX_UNITS)
        return SUBC_RC_ERR_ARG;

    memset(state, 0, sizeof(*state));
    /* InitializeDSCState / DSC_Algorithm slice-start values */
    state->rc_xform_offset = config->initial_offset + config->second_line_ofs_adj;
    return SUBC_RC_OK;
}

/* reference VLCGroup stuffing check (dsc_codec.c:1689-1714) */
int subc_rc_force_mpp(const subc_rc_config_t *config,
                      const subc_rc_state_t *state)
{
    int max_bits_per_group;
    int adj_fullness;
    int bug_fix_condition;

    if (!config || !state)
        return 0;

    /* Buffer threshold is ceil(bpp * 3) - 3 */
    max_bits_per_group = (3 * config->bits_per_pixel + 15) >> 4;
    adj_fullness = state->buffer_fullness;
    /* Bug fix for DSC 1.1: fractional bpp check uses >= */
    bug_fix_condition =
        (config->bits_per_pixel * config->slice_width) & 0xf;
    if ((bug_fix_condition &&
         (state->num_bits_chunk + max_bits_per_group + 8 ==
          config->chunk_size * 8)) ||
        (state->num_bits_chunk + max_bits_per_group + 8 >
         config->chunk_size * 8)) {
        /* End of chunk check to see if there is a potential to underflow */
        adj_fullness -= 8;
        if (adj_fullness < max_bits_per_group - config->units_per_group)
            return 1;
    } else if (!config->vbr_enable &&
               state->pixel_count >= config->initial_xmit_delay) {
        if (adj_fullness < max_bits_per_group - config->units_per_group)
            return 1;
    }
    return 0;
}

int subc_rc_credit_group(const subc_rc_config_t *config,
                         subc_rc_state_t *state, int group_bits,
                         subc_rc_result_t *result)
{
    if (!config || !state || group_bits < 0)
        return SUBC_RC_ERR_ARG;

    state->buffer_fullness += group_bits;
    if (state->buffer_fullness > config->rcb_bits) {
        /* reference VLCGroup prints and exit(1)s here */
        state->error_occurred = 1;
        push_event(result, SUBC_RC_EV_RCB_OVERFLOW, state->buffer_fullness);
    }
    state->coded_group_size = group_bits;
    return SUBC_RC_OK;
}

/* reference dsc_codec.c:2119-2217 */
void subc_rc_calc_fullness_offset(const subc_rc_config_t *config,
                                  subc_rc_state_t *state, int vpos,
                                  int group_count, int *scale,
                                  int *bpg_offset, subc_rc_result_t *result)
{
    int current_bpg_target;
    int unity_scale;
    int increment;

    if (!config || !state || !scale || !bpg_offset)
        return;

    unity_scale = (1 << SUBC_RC_SCALE_BINARY_POINT);

    if (group_count == 0) {
        state->current_scale = config->initial_scale_value;
        state->scale_adjust_counter = 1;
    } else if ((vpos == 0) && (state->current_scale > unity_scale)) {
        /* Reduce scale at beginning of slice */
        state->scale_adjust_counter++;
        if (state->scale_adjust_counter >= config->scale_decrement_interval) {
            state->scale_adjust_counter = 0;
            state->current_scale--;
        }
    } else if (state->scale_increment_start) {
        state->scale_adjust_counter++;
        if (state->scale_adjust_counter >= config->scale_increment_interval) {
            state->scale_adjust_counter = 0;
            state->current_scale++;
        }
    }

    /* Account for first line boost */
    if (vpos == 0) {
        current_bpg_target = config->first_line_bpg_ofs;
        increment = -(config->first_line_bpg_ofs
                      << SUBC_RC_OFFSET_FRACTIONAL_BITS);
    } else {
        current_bpg_target =
            -(config->nfl_bpg_offset >> SUBC_RC_OFFSET_FRACTIONAL_BITS);
        increment = config->nfl_bpg_offset;
    }

    /* Account for 2nd line boost */
    if (vpos == 1) {
        current_bpg_target += config->second_line_bpg_ofs;
        increment += -(config->second_line_bpg_ofs
                       << SUBC_RC_OFFSET_FRACTIONAL_BITS);
        if (!state->second_offset_applied) {
            state->second_offset_applied = 1;
            state->rc_xform_offset -= config->second_line_ofs_adj;
            push_event(result, SUBC_RC_EV_SECOND_OFFSET_APPLIED, 0);
        }
    } else {
        current_bpg_target +=
            -(config->nsl_bpg_offset >> SUBC_RC_OFFSET_FRACTIONAL_BITS);
        increment += config->nsl_bpg_offset;
    }

    /* Account for initial delay boost */
    if (state->pixel_count < config->initial_xmit_delay) {
        int num_pixels;

        if (state->pixel_count == 0)
            num_pixels = 3; /* pixelsInGroup */
        else
            num_pixels = state->pixel_count - state->prev_pixel_count;
        num_pixels = SUBC_MIN(config->initial_xmit_delay - state->pixel_count,
                              num_pixels);
        increment -= (config->bits_per_pixel * num_pixels)
                     << (SUBC_RC_OFFSET_FRACTIONAL_BITS - 4);
    } else {
        if (config->scale_increment_interval &&
            !state->scale_increment_start && (vpos > 0) &&
            (state->rc_xform_offset > 0)) {
            state->current_scale = 9;
            state->scale_adjust_counter = 0;
            state->scale_increment_start = 1;
            push_event(result, SUBC_RC_EV_SCALE_INCREMENT_START, 0);
        }
    }

    state->prev_pixel_count = state->pixel_count;

    current_bpg_target -=
        (config->slice_bpg_offset >> SUBC_RC_OFFSET_FRACTIONAL_BITS);
    increment += config->slice_bpg_offset;

    state->throttle_frac += increment;
    state->rc_xform_offset +=
        state->throttle_frac >> SUBC_RC_OFFSET_FRACTIONAL_BITS;
    state->throttle_frac =
        state->throttle_frac & ((1 << SUBC_RC_OFFSET_FRACTIONAL_BITS) - 1);

    if (state->rc_xform_offset < config->final_offset &&
        !state->rc_offset_clamp_enable) {
        state->rc_offset_clamp_enable = 1;
        push_event(result, SUBC_RC_EV_OFFSET_CLAMP_ENABLE, 0);
    }

    if (state->rc_offset_clamp_enable)
        state->rc_xform_offset =
            SUBC_MIN(state->rc_xform_offset, config->final_offset);

    *scale = state->current_scale;
    *bpg_offset = current_bpg_target;
}

/* reference dsc_codec.c:1132-1162 (per-pixel consumption) */
static void remove_bits_encoder_buffer(const subc_rc_config_t *config,
                                       subc_rc_state_t *state,
                                       subc_rc_result_t *result)
{
    state->bpg_frac_accum += (config->bits_per_pixel & 0xf);
    state->buffer_fullness -= (config->bits_per_pixel >> 4) +
                              (state->bpg_frac_accum >> 4);
    state->num_bits_chunk += (config->bits_per_pixel >> 4) +
                             (state->bpg_frac_accum >> 4);
    state->bpg_frac_accum &= 0xf;
    state->chunk_pixel_times++;
    if (state->chunk_pixel_times >= config->slice_width) {
        int adjustment_bits;

        if (config->vbr_enable) {
            int size;

            size = (state->num_bits_chunk - state->bits_clamped + 7) / 8;
            adjustment_bits =
                size * 8 - (state->num_bits_chunk - state->bits_clamped);
            state->buffer_fullness -= adjustment_bits;
            state->bits_clamped = 0;
            /* reference records chunkSizes[chunkCount] for encoders; this
             * module returns the size as an event instead */
            push_event(result, SUBC_RC_EV_CHUNK_COMPLETE, size);
        } else { /* CBR mode */
            adjustment_bits = config->chunk_size * 8 - state->num_bits_chunk;
            state->buffer_fullness -= adjustment_bits;
            push_event(result, SUBC_RC_EV_CHUNK_COMPLETE,
                       config->chunk_size);
        }
        state->bpg_frac_accum = 0;
        state->num_bits_chunk = 0;
        state->chunk_count++;
        state->chunk_pixel_times = 0;
    }
}

/* reference dsc_codec.c:1173-1400 plus the DSC_Algorithm caller underflow
 * handling */
int subc_rc_remove_bits(const subc_rc_config_t *config, subc_rc_state_t *state,
                        subc_rc_result_t *result)
{
    if (!config || !state || !result) return SUBC_RC_ERR_ARG;
    memset(result, 0, sizeof(*result));
    remove_bits_encoder_buffer(config, state, result);
    return SUBC_RC_OK;
}

int subc_rc_update(const subc_rc_config_t *config, subc_rc_state_t *state,
                   const subc_rc_group_t *group, subc_rc_result_t *result)
{
    int i;
    int prev_fullness;
    int rc_size_group;
    int rc_tgt_bits_group;
    int overflow_avoid = 0;
    int min_qp;
    int max_qp;
    int tgt_minus_offset;
    int tgt_plus_offset;
    int rc_size_group_prev;
    int prev_qp;
    int prev2_qp;
    int rc_model_buffer_fullness;
    int bpg;
    int incr_amount;
    int selected_range;
    int st_qp;
    int cur_qp;
    int mpsel;
    int pred_activity;
    int thresh;
    int throttle_offset;
    int group_size;

    if (!config || !state || !group)
        return SUBC_RC_ERR_ARG;
    group_size = group->group_size;
    if (group_size < 1 || group_size > 3)
        return SUBC_RC_ERR_ARG;

    prev_fullness = state->buffer_fullness;
    (void)prev_fullness;
    rc_size_group_prev = state->rc_size_group;
    prev_qp = state->st_qp;
    prev2_qp = state->prev_qp;
    mpsel = group->midpoint_selected[0] + group->midpoint_selected[1] +
            group->midpoint_selected[2] + group->midpoint_selected[3];

    for (i = 0; i < group_size; ++i) {
        state->pixel_count++;
        if (state->pixel_count >= config->initial_xmit_delay)
            remove_bits_encoder_buffer(config, state, result);
    }

    /* Add up estimated bits for the Group */
    rc_size_group = 0;
    for (i = 0; i < config->units_per_group; i++)
        rc_size_group += group->rc_size_unit[i];

    /* Set target number of bits per Group according to buffer fullness */
    throttle_offset = group->throttle_offset - config->rc_model_size;

    rc_model_buffer_fullness =
        (group->scale * (state->buffer_fullness + throttle_offset)) >>
        SUBC_RC_SCALE_BINARY_POINT;

    /* Pick the correct range */
    for (i = SUBC_RC_NUM_RANGES - 1; i > 0; --i) {
        overflow_avoid = (state->buffer_fullness + throttle_offset >
                          overflow_avoid_threshold(config));
        if (rc_model_buffer_fullness >
            config->rc_buf_thresh[i - 1] - config->rc_model_size)
            break;
    }

    if (rc_model_buffer_fullness > 0) {
        /* reference: encoder exit(1), decoder errorOccurred = 1 */
        state->error_occurred = 1;
        push_event(result, SUBC_RC_EV_RC_MODEL_OVERFLOW,
                   rc_model_buffer_fullness);
    }

    /* Add a group time of delay to RC calculation */
    selected_range = state->prev_range;
    state->prev_range = i;

    bpg = (config->bits_per_pixel * group_size);
    bpg = (bpg + 8) >> 4;
    rc_tgt_bits_group =
        SUBC_MAX(0, bpg + config->range[selected_range].bpg_offset +
                        group->bpg_offset);
    min_qp = config->range[selected_range].min_qp;
    max_qp = config->range[selected_range].max_qp;

    tgt_minus_offset = SUBC_MAX(0, rc_tgt_bits_group - config->rc_tgt_offset_lo);
    tgt_plus_offset = SUBC_MAX(0, rc_tgt_bits_group + config->rc_tgt_offset_hi);
    incr_amount = (state->coded_group_size - rc_tgt_bits_group) >> 1;

    if (config->native_420) /* 420 mode */
        pred_activity = state->prev_qp +
                        SUBC_MAX(group->predicted_size[0],
                                 group->predicted_size[1]) +
                        group->predicted_size[2];
    else if (!config->native_422) /* 444 mode */
        pred_activity = state->prev_qp + group->predicted_size[0] +
                        SUBC_MAX(group->predicted_size[1],
                                 group->predicted_size[2]);
    else /* 422 mode */
        pred_activity = state->prev_qp +
                        ((group->predicted_size[0] + group->predicted_size[3] +
                          group->predicted_size[1] + group->predicted_size[2]) >>
                         1);
    thresh = bit_save_thresh(config);
    if ((config->dsc_version_minor == 2) && group->vpos > 0 &&
        group->first_flat == -1) {
        if (!group->ich_selected && (mpsel >= 3)) {
            state->mpp_state++;
            if (state->mpp_state >= 2)
                state->bit_save_mode = 2;
        } else if (!group->ich_selected && pred_activity >= thresh) {
            /* Don't reset */
        } else if (group->ich_selected) {
            state->bit_save_mode = SUBC_MAX(1, state->bit_save_mode);
        } else {
            state->mpp_state = 0;
            state->bit_save_mode = 0;
        }
    } else {
        state->bit_save_mode = 0;
        state->mpp_state = 0;
    }

    if ((config->dsc_version_minor == 2) && state->buffer_fullness < 192) {
        st_qp = min_qp;
    } else if (state->bit_save_mode) {
        max_qp = SUBC_MIN(config->bits_per_component * 2 - 1, max_qp + 1);
        if (state->bit_save_mode == 1)
            st_qp = prev_qp;
        else
            st_qp = prev_qp + 2;
    } else if (rc_size_group == config->units_per_group) {
        if (config->dsc_version_minor == 2) {
            min_qp = SUBC_MAX(min_qp - 4, 0); /* was min_QP / 2 */
            st_qp = prev_qp - 1;
        } else {
            st_qp = SUBC_MAX(min_qp / 2, prev_qp - 1);
        }
    } else if (((config->dsc_version_minor == 1) &&
                (state->coded_group_size < tgt_minus_offset) &&
                (rc_size_group < tgt_minus_offset)) ||
               ((config->dsc_version_minor == 2) &&
                (rc_size_group < tgt_minus_offset))) {
        if (config->dsc_version_minor == 2)
            st_qp = prev_qp - 1;
        else
            st_qp = SUBC_MAX(min_qp, (prev_qp - 1));
    }
    /* avoid increasing QP immediately after edge */
    else if ((state->buffer_fullness >= 64) &&
             state->coded_group_size > tgt_plus_offset) {
        cur_qp = SUBC_MAX(prev_qp, min_qp);
        if (prev2_qp == cur_qp) { /* 2nd prev grp == prev grp */
            if ((rc_size_group * 2) <
                (rc_size_group_prev * config->rc_edge_factor)) {
                if (config->dsc_version_minor == 2)
                    st_qp = cur_qp + incr_amount;
                else
                    st_qp = SUBC_MIN(max_qp, (cur_qp + incr_amount));
            } else {
                st_qp = cur_qp;
            }
        } else if (prev2_qp < cur_qp) {
            if (((rc_size_group * 2) <
                 (rc_size_group_prev * config->rc_edge_factor) &&
                 (cur_qp < config->rc_quant_incr_limit0))) {
                if (config->dsc_version_minor == 2)
                    st_qp = cur_qp + incr_amount;
                else
                    st_qp = SUBC_MIN(max_qp, (cur_qp + incr_amount));
            } else {
                st_qp = cur_qp;
            }
        } else if (cur_qp < config->rc_quant_incr_limit1) {
            if (config->dsc_version_minor == 2)
                st_qp = cur_qp + incr_amount;
            else
                st_qp = SUBC_MIN(max_qp, (cur_qp + incr_amount));
        } else {
            st_qp = cur_qp;
        }
    } else {
        st_qp = prev_qp;
    }

    if (config->dsc_version_minor == 2)
        st_qp = SUBC_CLAMP(st_qp, min_qp, max_qp);

    if (overflow_avoid)
        st_qp = config->range[SUBC_RC_NUM_RANGES - 1].max_qp;

    state->rc_size_group = rc_size_group;
    state->st_qp = st_qp;
    state->prev_qp = prev_qp;

    if (state->buffer_fullness > config->rcb_bits) {
        /* reference: encoder exit(1), decoder errorOccurred = 1 */
        state->error_occurred = 1;
        push_event(result, SUBC_RC_EV_RCB_OVERFLOW, state->buffer_fullness);
    }

    /* Original caller (DSC_Algorithm) underflow handling */
    if (state->buffer_fullness < 0) {
        if (config->vbr_enable) {
            state->bits_clamped += -state->buffer_fullness;
            push_event(result, SUBC_RC_EV_VBR_CLAMP, -state->buffer_fullness);
            state->buffer_fullness = 0;
        } else {
            /* reference encoder prints and exit(1)s here */
            state->error_occurred = 1;
            push_event(result, SUBC_RC_EV_CBR_UNDERFLOW,
                       state->buffer_fullness);
        }
    }

    if (result) {
        result->selected_range = selected_range;
        result->scale = group->scale;
        result->bpg_offset = group->bpg_offset;
    }
    return SUBC_RC_OK;
}
