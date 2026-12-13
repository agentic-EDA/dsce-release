/* Explicit reviewed sub-C: subc/entropy.c; copied without body rewriting. */
/* DSCE v2 sub-C module: per-SSP entropy coder implementation.
 * See entropy.h for the module contract.  The arithmetic below mirrors the
 * frozen VESA DSC 1.63 reference (dsc_codec.c VLCUnit/VLCGroup) statement by
 * statement; deviations are limited to:
 *   - AddBits() is replaced by ordered bit events in the result;
 *   - bufferFullness/RCB accounting, seSize FIFO writes and mux processing
 *     are moved to the rate_control / substream_mux modules;
 *   - IchDecision() is an input bit; the 16bpc ich_disallow / all-within-qerr
 *     / force gates stay here exactly as in the reference.
 */
#include "entropy.h"

#include <string.h>

#define SUBC_MIN(a, b) ((a) < (b) ? (a) : (b))
#define SUBC_MAX(a, b) ((a) > (b) ? (a) : (b))
#define SUBC_CLAMP(x, lo, hi) SUBC_MIN(SUBC_MAX((x), (lo)), (hi))

void subc_ent_init(subc_ent_state_t *state)
{
    if (!state)
        return;
    memset(state, 0, sizeof(*state));
    state->first_flat = -1;
    state->prev_first_flat = -1;
}

void subc_ent_set_prev_flatness(subc_ent_state_t *state, int prev_first_flat,
                                int prev_flatness_type)
{
    if (!state)
        return;
    state->prev_first_flat = prev_first_flat;
    state->prev_flatness_type = prev_flatness_type;
}

void subc_ent_supergroup_boundary(subc_ent_state_t *state)
{
    if (!state)
        return;
    state->first_flat = state->prev_first_flat;
    state->flatness_type = state->prev_flatness_type;
}

/* reference dsc_codec.c:1009-1040 */
int subc_ent_find_residual_size(int eq)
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
        size_e = 0; /* reference prints and returns 0 */

    return size_e;
}

/* reference dsc_codec.c:152-169 (quant tables and cpntBitDepth via config) */
int subc_ent_map_qp_to_qlevel(const subc_ent_config_t *config, int qp, int cpnt)
{
    int qlevel;

    if ((cpnt % 3) == 0)
        qlevel = config->quant_table_luma[qp];
    else if (config->native_420 && cpnt == 1)
        qlevel = config->quant_table_luma[qp];
    else {
        qlevel = config->quant_table_chroma[qp];
        if (config->dsc_version_minor == 2 &&
            config->cpnt_bit_depth[0] == config->cpnt_bit_depth[1])
            qlevel = SUBC_MAX(0, qlevel - 1);
    }

    return qlevel;
}

/* reference dsc_codec.c:194-201 */
int subc_ent_max_residual_size(const subc_ent_config_t *config,
                               const subc_ent_state_t *state, int cpnt, int qp)
{
    (void)state;
    return config->cpnt_bit_depth[cpnt] -
           subc_ent_map_qp_to_qlevel(config, qp, cpnt);
}

/* reference dsc_codec.c:209-228 */
int subc_ent_qp_adj_pred_size(const subc_ent_config_t *config,
                              const subc_ent_state_t *state, int primary_qp,
                              int unit)
{
    int pred_size, max_size;
    int qlevel_old, qlevel_new;
    int cpnt;

    cpnt = config->unit_cpnt[unit];
    qlevel_new = subc_ent_map_qp_to_qlevel(config, primary_qp, cpnt);
    pred_size = state->predicted_size[unit];
    qlevel_old = subc_ent_map_qp_to_qlevel(config, state->prev_primary_qp, cpnt);
    pred_size += qlevel_old - qlevel_new;
    max_size = config->cpnt_bit_depth[cpnt] - qlevel_new;
    pred_size = SUBC_CLAMP(pred_size, 0, max_size - 1);

    return pred_size;
}

/* reference dsc_codec.c:1407-1417 */
int subc_ent_predict_size(const int required_size[SUBC_ENT_SAMPLES_PER_UNIT])
{
    int pred_size;

    pred_size = 2; /* +0.5 for rounding */
    pred_size += required_size[0] + required_size[1];
    pred_size += 2 * required_size[2];
    pred_size >>= 2;

    return pred_size;
}

/* reference dsc_codec.c:374-382 (luma mapping of unit 0) */
int subc_ent_escape_code_size(const subc_ent_config_t *config, int qp)
{
    int qlevel = subc_ent_map_qp_to_qlevel(config, qp, 0);
    return config->cpnt_bit_depth[0] + 1 - qlevel;
}

/* reference dsc_codec.c:1047-1050 */
int subc_ent_is_flatness_info_sent(const subc_ent_config_t *config, int qp)
{
    return (qp >= config->flatness_min_qp) && (qp <= config->flatness_max_qp);
}

static int emit_bits(subc_ent_result_t *result, int ssp, unsigned value,
                     int nbits)
{
    subc_ent_bit_event_t *event;

    if (result->event_count >= SUBC_ENT_MAX_EVENTS)
        return SUBC_ENT_ERR_EVENT_OVERFLOW;
    event = &result->events[result->event_count++];
    event->ssp = ssp;
    event->value = value;
    event->nbits = nbits;
    result->group_bits += nbits;
    return SUBC_ENT_OK;
}

/* reference dsc_codec.c:1425-1634 (VLCUnit) */
static int code_unit(const subc_ent_config_t *config, subc_ent_state_t *state,
                     const subc_ent_group_t *group, int unit,
                     subc_ent_result_t *result)
{
    int required_size[SUBC_ENT_SAMPLES_PER_UNIT];
    int size;
    int max_size;
    int prefix_value;
    int adj_predicted_size;
    int i;
    int qlevel;
    int max_pfx_size;
    int qp;
    int all_orig_within_qerr;
    int cpnt;
    int ssp;
    int force_mpp;
    int ich_disallow = 0;
    int rc;

    force_mpp = group->force_mpp;
    qp = group->primary_qp;
    cpnt = config->unit_cpnt[unit];
    ssp = config->unit_ssp[unit];

    qlevel = subc_ent_map_qp_to_qlevel(config, qp, cpnt);
    adj_predicted_size =
        subc_ent_qp_adj_pred_size(config, state, qp, unit);
    if (config->bits_per_component == 16 && unit == 0 &&
        3 * qlevel <= 3 - adj_predicted_size)
        ich_disallow = 1; /* No ICH allowed for special case */

    if (unit == 0)
        state->prev_ich_selected = state->ich_selected;

    if ((unit == 0) &&
        ((group->group_index % SUBC_ENT_GROUPS_PER_SUPERGROUP) == 3) &&
        subc_ent_is_flatness_info_sent(config, qp)) {
        int flag = (state->prev_first_flat < 0) ? 0 : 1;
        rc = emit_bits(result, ssp, (unsigned)flag, 1);
        if (rc != SUBC_ENT_OK)
            return rc;
        result->fflag_sent = 1;
        result->fflag_value = flag;
    }
    if ((unit == 0) &&
        ((group->group_index % SUBC_ENT_GROUPS_PER_SUPERGROUP) == 0) &&
        (state->first_flat >= 0)) {
        if (qp >= config->somewhat_flat_qp_thresh) {
            rc = emit_bits(result, ssp, (unsigned)state->flatness_type, 1);
            if (rc != SUBC_ENT_OK)
                return rc;
        } else {
            state->flatness_type = 0;
        }
        rc = emit_bits(result, ssp, (unsigned)state->first_flat, 2);
        if (rc != SUBC_ENT_OK)
            return rc;
        result->fpos_sent = 1;
        result->fpos_first_flat = state->first_flat;
        result->fpos_flatness_type = state->flatness_type;
    }
    if ((unit > 0) && state->ich_selected) {
        for (i = 0; i < group->ich_indices_in_group; ++i) {
            if (config->ich_index_unit_map[i] == unit) {
                rc = emit_bits(result, ssp, (unsigned)group->ich_lookup[i],
                               SUBC_ENT_ICH_BITS);
                if (rc != SUBC_ENT_OK)
                    return rc;
            }
        }
        result->unit_mode[unit] = SUBC_ENT_MODE_ICH;
        return SUBC_ENT_OK; /* Nothing to do for other components once ICH selected */
    }

    /* figure out required size for unit */
    max_size = 0;
    for (i = 0; i < SUBC_ENT_SAMPLES_PER_UNIT; i++) {
        required_size[i] = subc_ent_find_residual_size(group->quantized_residual[unit][i]);
        max_size = SUBC_MAX(required_size[i], max_size);
    }

    /* Check if required size is bpc-qlevel ... */
    if (force_mpp || (max_size >= config->cpnt_bit_depth[cpnt] - qlevel)) {
        /* ...if so, just use midpoint predictor */
        max_size = config->cpnt_bit_depth[cpnt] - qlevel;
        for (i = 0; i < SUBC_ENT_SAMPLES_PER_UNIT; ++i)
            required_size[i] = max_size;
    }

    if (adj_predicted_size < max_size) {
        prefix_value = max_size - adj_predicted_size;
        size = max_size;
    } else {
        prefix_value = 0; /* size did not grow */
        size = adj_predicted_size;
    }

    if (unit == 0) /* Escape code becomes size=0 if previous group was ICH mode */
        prefix_value += (state->prev_ich_selected && !ich_disallow);

    /* Determine if all 3 pixels are within the quantization error */
    state->ich_selected = 0;
    all_orig_within_qerr = 1;
    for (i = 0; i < group->ich_indices_in_group; ++i) {
        if (!group->orig_within_qerr[i])
            all_orig_within_qerr = 0;
    }

    /* ICH mode selection */
    if ((group->force_p1_ich2 != 1) && (unit == 0) && all_orig_within_qerr &&
        !force_mpp && !ich_disallow) {
        int alt_size_to_generate =
            subc_ent_escape_code_size(config, qp);
        int alt_pfx;

        if (state->prev_ich_selected)
            alt_pfx = 0;
        else /* For escape code, no need to send trailing one for prefix */
            alt_pfx = alt_size_to_generate - adj_predicted_size;

        if ((group->force_p1_ich2 == 2) || group->ich_decision) {
            state->ich_selected = 1;

            if (state->prev_ich_selected) {
                rc = emit_bits(result, ssp, 1u, alt_pfx + 1);
            } else {
                rc = emit_bits(result, ssp, 0u, alt_pfx);
            }
            if (rc != SUBC_ENT_OK)
                return rc;

            /* Put IC$ samples */
            for (i = 0; i < group->ich_indices_in_group; ++i) {
                if (config->ich_index_unit_map[i] == unit) {
                    rc = emit_bits(result, ssp, (unsigned)group->ich_lookup[i],
                                   SUBC_ENT_ICH_BITS);
                    if (rc != SUBC_ENT_OK)
                        return rc;
                }
            }

            result->unit_mode[unit] = SUBC_ENT_MODE_ICH;
            result->prefix_value[unit] = alt_pfx;
            result->rc_size_unit[0] =
                group->ich_indices_in_group * SUBC_ENT_ICH_BITS + 1;
            for (i = 1; i < SUBC_ENT_MAX_UNITS; ++i)
                result->rc_size_unit[i] = 0;
            return SUBC_ENT_OK;
        }
    }

    /* No need to send prefix if predicted size is max */
    max_pfx_size = subc_ent_max_residual_size(config, state, cpnt, qp) +
                   ((unit == 0) && !ich_disallow) - adj_predicted_size;

    /* Syntax modified to limit SE size */
    if (config->bits_per_component == 16 && unit == 0 && qlevel == 0 &&
        ich_disallow) {
        if (max_pfx_size + 16 * SUBC_ENT_SAMPLES_PER_UNIT > 61) {
            max_pfx_size = prefix_value = 61 - 16 * SUBC_ENT_SAMPLES_PER_UNIT;
            if (prefix_value >= max_pfx_size) { /* Select MPP */
                prefix_value = max_pfx_size;
                size = max_size = config->cpnt_bit_depth[cpnt] - qlevel;
                for (i = 0; i < SUBC_ENT_SAMPLES_PER_UNIT; ++i)
                    required_size[i] = max_size;
            }
        }
    }

    /* Write bits to output bitstream */
    if (prefix_value == max_pfx_size) /* Trailing "1" can be omitted */
        rc = emit_bits(result, ssp, 0u, max_pfx_size);
    else
        rc = emit_bits(result, ssp, 1u, prefix_value + 1);
    if (rc != SUBC_ENT_OK)
        return rc;

    for (i = 0; i < SUBC_ENT_SAMPLES_PER_UNIT; i++) {
        if (max_size == config->cpnt_bit_depth[cpnt] - qlevel) {
            rc = emit_bits(result, ssp,
                           (unsigned)group->quantized_residual_mid[unit][i],
                           size);
            result->midpoint_selected[unit] = 1;
        } else {
            rc = emit_bits(result, ssp,
                           (unsigned)group->quantized_residual[unit][i], size);
            result->midpoint_selected[unit] = 0;
        }
        if (rc != SUBC_ENT_OK)
            return rc;
    }

    result->unit_mode[unit] = result->midpoint_selected[unit]
                                  ? SUBC_ENT_MODE_MPP
                                  : SUBC_ENT_MODE_PREFIX;
    result->prefix_value[unit] = prefix_value;
    result->size[unit] = size;
    result->max_size[unit] = max_size;

    /* rate control size uses max required size plus 1 (for prefix value of 0) */
    result->rc_size_unit[unit] =
        max_size * SUBC_ENT_SAMPLES_PER_UNIT + 1;

    /* Predict size for next unit for this component */
    state->predicted_size[unit] = subc_ent_predict_size(required_size);

    return SUBC_ENT_OK;
}

/* reference dsc_codec.c:1641-1730 (VLCGroup encoder syntax portion) */
int subc_ent_code_group(const subc_ent_config_t *config,
                        subc_ent_state_t *state,
                        const subc_ent_group_t *group,
                        subc_ent_result_t *result)
{
    int i;
    int rc;

    if (!config || !state || !group || !result)
        return SUBC_ENT_ERR_ARG;
    if (config->units_per_group < 1 ||
        config->units_per_group > SUBC_ENT_MAX_UNITS)
        return SUBC_ENT_ERR_ARG;

    memset(result, 0, sizeof(*result));
    result->force_mpp = group->force_mpp;
    if ((group->group_index % SUBC_ENT_GROUPS_PER_SUPERGROUP) == 0)
        subc_ent_supergroup_boundary(state);

    /* Keep track of midpoint selection for the RC module (decision event;
     * the reference clears the state array here). */
    for (i = 0; i < config->units_per_group; ++i)
        result->midpoint_selected[i] = 0;

    for (i = 0; i < config->units_per_group; ++i) {
        rc = code_unit(config, state, group, i, result);
        if (rc != SUBC_ENT_OK) {
            result->error = rc;
            return rc;
        }
    }

    /* The reference VLCGroup tail (seSize FIFO writes, ProcessGroupEnc
     * trigger, bufferFullness credit, RCB overflow check) belongs to the
     * substream_mux and rate_control modules; group_bits is the exact
     * numBits - prevNumBits delta those modules consume. */
    state->prev_primary_qp = group->primary_qp;

    result->ich_selected = state->ich_selected;
    for (i = 0; i < SUBC_ENT_MAX_UNITS; ++i)
        result->predicted_size[i] = state->predicted_size[i];

    return SUBC_ENT_OK;
}
