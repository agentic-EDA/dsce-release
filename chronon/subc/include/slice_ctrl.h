#ifndef SUBC_SLICE_CTRL_H
#define SUBC_SLICE_CTRL_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Reference source: chronon/full/include/slice_ctrl_unit.hpp (stage machine).
 * The module owns bounded scheduling state only: no ports, no tick, no I/O. */

#define SUBC_SC_MAX_CHUNKS 4096

enum {
    SUBC_SC_INIT = 0, SUBC_SC_FETCH_LINE, SUBC_SC_GROUP_UPDATE, SUBC_SC_PQR,
    SUBC_SC_ICH_SAMPLE, SUBC_SC_ICH_PIXELS, SUBC_SC_ICH_A, SUBC_SC_ICH_B, SUBC_SC_ICH_C,
    SUBC_SC_ENT_ICH, SUBC_SC_FLAT, SUBC_SC_RC_APPLY_FLAT, SUBC_SC_RC_VIEW, SUBC_SC_RC_FORCE,
    SUBC_SC_MODE_RC, SUBC_SC_MODE_FLAT, SUBC_SC_MODE_VPOS, SUBC_SC_MODE_PREDICTED,
    SUBC_SC_MODE_DECIDE, SUBC_SC_MUX_BEGIN, SUBC_SC_ENTROPY_FLAT, SUBC_SC_ENTROPY_CODE,
    SUBC_SC_MUX_END, SUBC_SC_ENTROPY_DETAIL, SUBC_SC_MODE_COMMIT, SUBC_SC_RC_SET_ENT,
    SUBC_SC_RC_CREDIT, SUBC_SC_RC_UPDATE, SUBC_SC_RC_EVENT, SUBC_SC_RC_PAD_EVENT,
    SUBC_SC_LINE_OUTPUT, SUBC_SC_LINE_ADVANCE, SUBC_SC_BP_LINE, SUBC_SC_NEXT_LINE,
    SUBC_SC_MUX_DRAIN, SUBC_SC_RC_PAD, SUBC_SC_SET_CHUNKS, SUBC_SC_MUX_EMIT,
    SUBC_SC_SLICE_FINALIZE, SUBC_SC_NEXT_SLICE, SUBC_SC_DONE
};

enum { SUBC_SC_TARGET_PF = 0, SUBC_SC_TARGET_LS, SUBC_SC_TARGET_BP, SUBC_SC_TARGET_FLAT,
       SUBC_SC_TARGET_ICH, SUBC_SC_TARGET_MODE, SUBC_SC_TARGET_RC, SUBC_SC_TARGET_MUX,
       SUBC_SC_TARGET_OUTPUT, SUBC_SC_TARGET_ENT0 };

typedef struct {
    int slice_width;      /* cfg_.slice_width */
    int internal_width;
    int slice_height;
    int num_ssps;
    int units_per_group;
    int num_components;
    int slices_per_line;
    int slice_count;
    int cpnt_depth[4];
    int unit_ctype[4];
    int native_420;
    int dsc_version_minor;
    int vbr_enable;
    int chunk_size;
    const int *quant_luma;
    const int *quant_chroma;
} subc_sc_cfg_t;

typedef struct {
    int stage;
    int after;
    int target;
    int init_index, hpos, vpos, unit, sample_index, sample_count, group_count;
    int qp, previous_qp, new_quant, group_bits;
    uint32_t packed_rc, packed_predicted, entropy_midpoint;
    uint32_t rc_units[4];
    uint32_t predicted_units[4];
    uint32_t midpoint_mask;
    int ich_selected, first_flat, force_mpp;
    int buffer_fullness, num_bits_chunk, pixel_count;
    uint32_t flat_prev;
    int flat_prev_qp;
    int very_flat;
    int entropy_index;
    int64_t post_mux_bits;
    int error;
    int done, waiting, command_pending;
    uint32_t slice;
    int xstart, ystart;
    int chunk_sizes[SUBC_SC_MAX_CHUNKS];
    int chunk_count;
    int chunk_index;
    int last_hit, last_lookup, last_pixels[4];
} subc_sc_state_t;

typedef struct {
    uint32_t target, opcode, slice, group, arg0, arg1, arg2, arg3;
} subc_sc_command_t;

typedef struct {
    uint32_t slice, hpos, vpos;
    uint32_t sample, unit;
    int qp, qlevel, component_depth;
} subc_sc_pqr_t;

/* Return codes for subc_sc_step(). */
enum { SUBC_SC_STEP_IDLE = 0, SUBC_SC_STEP_ISSUED = 1, SUBC_SC_STEP_STATUS = 2 };

void subc_sc_reset_slice(subc_sc_state_t *state, const subc_sc_cfg_t *cfg);
void subc_sc_init(subc_sc_state_t *state, const subc_sc_cfg_t *cfg, uint32_t core);

/* Evaluate the stage machine. When a command must be sent, fills *command and
 * returns SUBC_SC_STEP_ISSUED (state->command_pending is set). When the slice
 * status must be offered to the status port, returns SUBC_SC_STEP_STATUS. */
int subc_sc_step(subc_sc_state_t *state, const subc_sc_cfg_t *cfg, subc_sc_command_t *command);

/* Called after the status port accepted the status payload. */
void subc_sc_status_sent(subc_sc_state_t *state, const subc_sc_cfg_t *cfg);

/* Accept a response for the command most recently sent (state->target). */
void subc_sc_accept(subc_sc_state_t *state, const subc_sc_cfg_t *cfg,
                    uint32_t status, uint32_t value0, uint32_t value1, uint32_t value2);

/* PQR request construction; returns 1 when the caller should attempt a send. */
int subc_sc_pqr_request(const subc_sc_state_t *state, const subc_sc_cfg_t *cfg, subc_sc_pqr_t *out);
/* Called after the PQR request was accepted. */
void subc_sc_pqr_sent(subc_sc_state_t *state, const subc_sc_cfg_t *cfg);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_SLICE_CTRL_H */
