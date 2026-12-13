/* DSCE v2 sub-C module: rate control (buffer model, fullness/offset, QP).
 *
 * Standalone C11 module derived from the frozen VESA DSC 1.63 reference
 * (functional_c/group_p04.c CalcFullnessOffset/RemoveBitsEncoderBuffer/
 * RateControl plus the encoder caller steps of group_p05.c DSC_Algorithm:
 * the VLCGroup bufferFullness credit and the post-RateControl underflow
 * handling).
 *
 * Contract:
 *   - the module owns ONLY subc_rc_state_t; coded group sizes arrive as
 *     credit calls, entropy decisions (rc_size_unit, midpoint_selected,
 *     ich_selected, first_flat, predicted_size) arrive as group inputs, and
 *     the QP is read back from the state/result;
 *   - chunk sizes are NEVER written to caller memory: chunk completion is
 *     returned as an event (subc_rc_event_t), including the VBR size in
 *     bytes; the isEncoder-only chunkSizes[] array of the reference is
 *     replaced by these events;
 *   - reference fatal conditions become events plus a sticky error flag
 *     (the original encoder calls exit(1) on RC model overflow, RCB
 *     overflow and CBR underflow; this module records the event, sets
 *     error_occurred and keeps the decoder-style flag-and-continue
 *     arithmetic so an integrating system can decide how to abort);
 *   - force_mpp (the VLCGroup stuffing decision, which reads only RC-owned
 *     state) is provided as a pure query for the entropy module.
 *
 * Not implemented (LIMITED):
 *   - the slice-end VBR chunk finalize loop of DSC_Algorithm (repeated
 *     RemoveBitsEncoderBuffer calls and the last-chunk size derivation from
 *     postMuxNumBits); it is slice-control logic above this module;
 *   - FlatnessAdjustment QP modification (flatness module).
 *
 * Memory: no dynamic allocation; caller-provided structs only.
 */
#ifndef SUBC_RATE_CONTROL_H
#define SUBC_RATE_CONTROL_H

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_RC_NUM_RANGES 15
#define SUBC_RC_NUM_THRESH 14
#define SUBC_RC_MAX_UNITS 4
#define SUBC_RC_MAX_EVENTS 8

#define SUBC_RC_OK 0
#define SUBC_RC_ERR_ARG (-1)

/* Event types */
#define SUBC_RC_EV_CHUNK_COMPLETE 1 /* value = chunk size in bytes */
#define SUBC_RC_EV_VBR_CLAMP 2      /* value = bits clamped this group */
#define SUBC_RC_EV_RCB_OVERFLOW 3   /* credit-time RCB overflow (VLCGroup) */
#define SUBC_RC_EV_RC_MODEL_OVERFLOW 4 /* RateControl RC model overflow */
#define SUBC_RC_EV_CBR_UNDERFLOW 5  /* buffer underflow in CBR mode */
#define SUBC_RC_EV_SECOND_OFFSET_APPLIED 6 /* 0->1 transition */
#define SUBC_RC_EV_OFFSET_CLAMP_ENABLE 7   /* 0->1 transition */
#define SUBC_RC_EV_SCALE_INCREMENT_START 8 /* 0->1 transition */

typedef struct {
    int min_qp;
    int max_qp;
    int bpg_offset;
} subc_rc_range_t;

typedef struct {
    int slice_width;        /* internal width (halved for native 4:2:0/4:2:2) */
    int dsc_version_minor;  /* 1 or 2 */
    int native_420;
    int native_422;
    int bits_per_component;
    int convert_rgb;
    int vbr_enable;
    int bits_per_pixel;     /* << 4 */
    int chunk_size;         /* bytes */
    int rcb_bits;
    int initial_xmit_delay;
    int rc_model_size;
    int rc_tgt_offset_hi;
    int rc_tgt_offset_lo;
    int rc_edge_factor;
    int rc_quant_incr_limit0;
    int rc_quant_incr_limit1;
    int initial_scale_value;
    int scale_decrement_interval;
    int scale_increment_interval;
    int first_line_bpg_ofs;
    int second_line_bpg_ofs;
    int nfl_bpg_offset;
    int nsl_bpg_offset;
    int slice_bpg_offset;
    int initial_offset;
    int final_offset;
    int second_line_ofs_adj;
    int units_per_group;    /* 3, or 4 for native 4:2:2 */
    int rc_buf_thresh[SUBC_RC_NUM_THRESH];
    subc_rc_range_t range[SUBC_RC_NUM_RANGES];
} subc_rc_config_t;

typedef struct {
    int buffer_fullness;
    int bpg_frac_accum;
    int num_bits_chunk;
    int chunk_pixel_times;
    int chunk_count;
    int bits_clamped;
    int rc_xform_offset;
    int throttle_frac;
    int current_scale;
    int scale_adjust_counter;
    int prev_range;
    int rc_size_group;
    int st_qp;
    int prev_qp;
    int coded_group_size;
    int pixel_count;
    int prev_pixel_count;
    int second_offset_applied;
    int rc_offset_clamp_enable;
    int scale_increment_start;
    int bit_save_mode;
    int mpp_state;
    int error_occurred;     /* sticky */
} subc_rc_state_t;

typedef struct {
    int vpos;
    int group_size;         /* pixels in this group (1..3; partial groups) */
    int throttle_offset;    /* caller: rc_xform_offset after calc_fullness_offset */
    int bpg_offset;         /* caller: from calc_fullness_offset */
    int scale;              /* caller: from calc_fullness_offset */
    int rc_size_unit[SUBC_RC_MAX_UNITS];    /* entropy result */
    int predicted_size[SUBC_RC_MAX_UNITS];  /* entropy result (next-group) */
    int midpoint_selected[SUBC_RC_MAX_UNITS]; /* entropy result (mpsel source) */
    int ich_selected;       /* entropy result */
    int first_flat;         /* entropy state (flatness syntax) */
} subc_rc_group_t;

typedef struct {
    int type;   /* SUBC_RC_EV_* */
    int value;  /* chunk bytes / clamped bits; 0 for flag events */
} subc_rc_event_t;

typedef struct {
    int error;  /* SUBC_RC_OK or SUBC_RC_ERR_* */
    int event_count;
    subc_rc_event_t events[SUBC_RC_MAX_EVENTS];
    int selected_range;     /* range used for this group's target */
    int scale;              /* echo of the applied scale */
    int bpg_offset;         /* echo of the applied bpg offset */
} subc_rc_result_t;

/* Slice-start initialization (InitializeDSCState/DSC_Algorithm values owned
 * by RC).  Derived constants (bit-save threshold, overflow-avoid threshold)
 * are computed from the configuration. */
int subc_rc_init(subc_rc_state_t *state, const subc_rc_config_t *config);

/* VLCGroup stuffing decision (forceMpp); pure query, no state change. */
int subc_rc_force_mpp(const subc_rc_config_t *config,
                      const subc_rc_state_t *state);

/* VLCGroup credit: bufferFullness += group_bits, codedGroupSize update and
 * the credit-time RCB overflow check. */
int subc_rc_credit_group(const subc_rc_config_t *config,
                         subc_rc_state_t *state, int group_bits,
                         subc_rc_result_t *result);

/* reference CalcFullnessOffset. */
void subc_rc_calc_fullness_offset(const subc_rc_config_t *config,
                                  subc_rc_state_t *state, int vpos,
                                  int group_count, int *scale,
                                  int *bpg_offset, subc_rc_result_t *result);

/* reference RateControl (including the per-pixel RemoveBitsEncoderBuffer
 * consumption) followed by the caller underflow handling. */
int subc_rc_update(const subc_rc_config_t *config, subc_rc_state_t *state,
                   const subc_rc_group_t *group, subc_rc_result_t *result);

/* Exactly one reference RemoveBitsEncoderBuffer step for slice-end padding.
 * slice_ctrl owns the chunk-count loop; RC owns the buffer arithmetic. */
int subc_rc_remove_bits(const subc_rc_config_t *config, subc_rc_state_t *state,
                        subc_rc_result_t *result);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_RATE_CONTROL_H */
