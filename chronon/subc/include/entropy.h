/* DSCE v2 sub-C module: per-SSP entropy coder (VLCUnit/VLCGroup core).
 *
 * Standalone C11 module derived from the frozen VESA DSC 1.63 reference
 * (functional_c/group_p04.c VLCUnit/VLCGroup/EscapeCodeSize and
 * group_p01.c MapQpToQlevel/MaxResidualSize/GetQpAdjPredSize/
 * FindResidualSize/PredictSize/IsFlatnessInfoSent).  It re-implements the
 * encoder syntax arithmetic as a pure state operation:
 *
 *   - the module owns ONLY subc_ent_state_t (size prediction, ICH selection
 *     history, flatness syntax state); it never touches mux FIFOs, RC
 *     buffer state or line storage;
 *   - coded bits are returned as an ordered list of per-SSP bit events
 *     (the AddBits calls of the reference); the caller (substream mux)
 *     decides how to store them;
 *   - mode / ICH / flatness / midpoint decisions are returned explicitly in
 *     subc_ent_result_t so downstream modules (RC, reconstruction control)
 *     can consume them without sharing state;
 *   - inputs that the reference reads from other modules' state are
 *     explicit group inputs: force_mpp (RC stuffing decision), ich_decision
 *     (ICH module cost decision), flatness decisions (flatness module),
 *     quantized residuals and ICH lookup indices (PQR/ICH modules).
 *
 * Not implemented here (owned by other modules / LIMITED):
 *   - VLDUnit/VLDGroup decoder syntax parsing;
 *   - EstimateBitsForGroup/IchDecision cost evaluation (ICH module); this
 *     module consumes the resulting decision bit;
 *   - FlatnessAdjustment decision scan and QP adjustment (flatness/RC
 *     control); this module only serializes the flatness syntax and applies
 *     the flatnessType=0 clamp of VLCUnit;
 *   - encoder balance FIFO / substream muxing (substream_mux module);
 *   - buffer fullness accounting and RCB overflow check (rate_control
 *     module); group_bits in the result is the exact numBits delta the
 *     reference VLCGroup would add.
 *
 * Memory: no dynamic allocation; all state lives in caller-provided
 * structs.  No file I/O, no exit().
 */
#ifndef SUBC_ENTROPY_H
#define SUBC_ENTROPY_H

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_ENT_MAX_UNITS 4
#define SUBC_ENT_SAMPLES_PER_UNIT 3
#define SUBC_ENT_MAX_PIXELS 6
#define SUBC_ENT_ICH_BITS 5
#define SUBC_ENT_GROUPS_PER_SUPERGROUP 4
#define SUBC_ENT_QP_TABLE_ENTRIES 32
/* Worst case AddBits calls per group: 3 flatness + 4 units * (1 prefix +
 * 3 samples) = 19; ICH groups emit at most 3 + 1 + 6 = 10. */
#define SUBC_ENT_MAX_EVENTS 32

/* Per-unit coding mode reported in subc_ent_result_t.unit_mode[]. */
#define SUBC_ENT_MODE_PREFIX 0 /* predicted size + prefix + residual samples */
#define SUBC_ENT_MODE_MPP 1    /* midpoint predictor residuals (size = bpc-qlevel) */
#define SUBC_ENT_MODE_ICH 2    /* ICH indices; unit 0 also emits the escape prefix */

#define SUBC_ENT_OK 0
#define SUBC_ENT_ERR_ARG (-1)
#define SUBC_ENT_ERR_EVENT_OVERFLOW (-2)

typedef struct {
    int bits_per_component;   /* 8/10/12/14/16 (16 enables the special cases) */
    int dsc_version_minor;    /* 1 or 2 */
    int convert_rgb;          /* RGB->YCoCg (chroma depth +1 when != 16) */
    int native_420;
    int native_422;
    int flatness_min_qp;      /* IsFlatnessInfoSent window */
    int flatness_max_qp;
    int somewhat_flat_qp_thresh; /* SOMEWHAT_FLAT_QP_THRESH */
    int units_per_group;      /* 3, or 4 for native 4:2:2 */
    int unit_cpnt[SUBC_ENT_MAX_UNITS];  /* unitCType */
    int unit_ssp[SUBC_ENT_MAX_UNITS];   /* unitSspMap */
    int cpnt_bit_depth[SUBC_ENT_MAX_UNITS]; /* cpntBitDepth */
    int ich_index_unit_map[SUBC_ENT_MAX_PIXELS]; /* ichIndexUnitMap */
    /* Caller-owned quantization tables (QP-indexed, up to
     * SUBC_ENT_QP_TABLE_ENTRIES entries; 15+2*(bpc-8) used). */
    const int *quant_table_luma;
    const int *quant_table_chroma;
} subc_ent_config_t;

/* All persistent entropy-coder state.  Slice-start values are set by
 * subc_ent_init(); everything else evolves only inside subc_ent_code_group()
 * and the two flatness wiring helpers. */
typedef struct {
    int predicted_size[SUBC_ENT_MAX_UNITS]; /* DSU size prediction per unit */
    int prev_primary_qp;   /* primaryQp of the previous group */
    int ich_selected;      /* ICH mode of the group currently being coded */
    int prev_ich_selected; /* ICH mode of the previous group (latched at unit 0) */
    int first_flat;        /* flatness syntax: first flat group in supergroup */
    int prev_first_flat;   /* flatness syntax: decision for next supergroup */
    int flatness_type;     /* flatness syntax: 0 somewhat / 1 very flat */
    int prev_flatness_type;
} subc_ent_state_t;

typedef struct {
    int group_index;    /* group counter within the slice (mod 4 used) */
    int primary_qp;     /* QP for this group (caller: previous RC prevQp) */
    int force_mpp;      /* RC stuffing decision (rate_control module) */
    int force_p1_ich2;  /* 0 = normal, 1 = ICH disallowed, 2 = ICH forced */
    int ich_decision;   /* IchDecision result (ICH module); used only when
                         * force_p1_ich2 == 0 and the unit-0 gates pass */
    int ich_indices_in_group; /* ichIndicesInGroup (3 in all current modes) */
    int quantized_residual[SUBC_ENT_MAX_UNITS][SUBC_ENT_SAMPLES_PER_UNIT];
    int quantized_residual_mid[SUBC_ENT_MAX_UNITS][SUBC_ENT_SAMPLES_PER_UNIT];
    int orig_within_qerr[SUBC_ENT_MAX_PIXELS];
    int ich_lookup[SUBC_ENT_MAX_PIXELS];
} subc_ent_group_t;

typedef struct {
    int ssp;            /* substream processor the bits belong to */
    unsigned value;     /* low nbits bits, MSB first on the wire */
    int nbits;          /* 0..32; 0-bit events mirror AddBits(d, 0) */
} subc_ent_bit_event_t;

typedef struct {
    int error;          /* SUBC_ENT_OK or SUBC_ENT_ERR_* */
    int group_bits;     /* total coded bits == reference numBits delta */
    int event_count;
    subc_ent_bit_event_t events[SUBC_ENT_MAX_EVENTS];
    /* Decision events (per group) */
    int unit_mode[SUBC_ENT_MAX_UNITS];   /* SUBC_ENT_MODE_* */
    int prefix_value[SUBC_ENT_MAX_UNITS];
    int size[SUBC_ENT_MAX_UNITS];        /* coded sample size per unit */
    int max_size[SUBC_ENT_MAX_UNITS];
    int midpoint_selected[SUBC_ENT_MAX_UNITS];
    int ich_selected;                    /* group ICH mode (state after coding) */
    int force_mpp;                       /* echo of the applied stuffing flag */
    int fflag_sent;                      /* flatness flag emitted (group%4==3) */
    int fflag_value;
    int fpos_sent;                       /* flatness position emitted (group%4==0) */
    int fpos_first_flat;
    int fpos_flatness_type;
    /* State handed to the RC module */
    int rc_size_unit[SUBC_ENT_MAX_UNITS];
    int predicted_size[SUBC_ENT_MAX_UNITS]; /* next-group DSU predictions */
} subc_ent_result_t;

/* Slice-start initialization (InitializeDSCState subset owned by entropy). */
void subc_ent_init(subc_ent_state_t *state);

/* Flatness wiring helpers replicating the FlatnessAdjustment state
 * transfers whose DECISION belongs to the flatness module:
 *  - subc_ent_set_prev_flatness(): the (group_index % 4 == 3) writes of
 *    prevFirstFlat/prevFlatnessType;
 *  - subc_ent_supergroup_boundary(): the (group_index % 4 == 0) transfer
 *    firstFlat = prevFirstFlat, flatnessType = prevFlatnessType. */
void subc_ent_set_prev_flatness(subc_ent_state_t *state, int prev_first_flat,
                                int prev_flatness_type);
void subc_ent_supergroup_boundary(subc_ent_state_t *state);

/* Code one group (VLCGroup/VLCUnit encoder syntax).  Pure state operation:
 * mutates only *state and fills *result. */
int subc_ent_code_group(const subc_ent_config_t *config,
                        subc_ent_state_t *state,
                        const subc_ent_group_t *group,
                        subc_ent_result_t *result);

/* Exported arithmetic helpers (also used by directed tests). */
int subc_ent_find_residual_size(int eq);
int subc_ent_map_qp_to_qlevel(const subc_ent_config_t *config, int qp, int cpnt);
int subc_ent_max_residual_size(const subc_ent_config_t *config,
                               const subc_ent_state_t *state, int cpnt, int qp);
int subc_ent_qp_adj_pred_size(const subc_ent_config_t *config,
                              const subc_ent_state_t *state, int primary_qp,
                              int unit);
int subc_ent_predict_size(const int required_size[SUBC_ENT_SAMPLES_PER_UNIT]);
int subc_ent_escape_code_size(const subc_ent_config_t *config, int qp);
int subc_ent_is_flatness_info_sent(const subc_ent_config_t *config, int qp);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_ENTROPY_H */
