/* DSCE v2 core sub-C: PQR per-sample step (subc_pqr).
 *
 * Encoder-side per-sample prediction/quantization/reconstruction step ported
 * from the encoder path of PredictionLoop (functional_c/group_p02.c:152-293,
 * reference dsc_codec.c:2292-2433) restricted to the PQR sample transaction:
 * normal residual, midpoint residual with the bounded clamp convergence,
 * and normal/midpoint reconstruction. The transaction key fields
 * (slice, hpos, vpos, sample, unit, qp) match the existing PQR runner
 * (verif/pqr_reference.c, scripts/g3_pqr.py) and are passed through
 * unmodified.
 *
 * No globals, no I/O, no tick definition: subc_pqr_midpoint_clamp_step()
 * performs exactly one convergence step so a Chronon unit can iterate it
 * one step per tick; subc_pqr_midpoint_residual() is the host-side bounded
 * composition of the same step (each step strictly reduces |mid|, so the
 * loop is bounded by |mid_initial| <= 131701).
 */
#ifndef DSCE_V2_SUBC_PQR_H
#define DSCE_V2_SUBC_PQR_H

#include "subc_common.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    /* Transaction key, aligned with the PQR runner
     * (slice, hpos, vpos, sample, unit, qp). Passthrough only. */
    unsigned slice;
    unsigned hpos;
    unsigned vpos;
    unsigned sample;
    unsigned unit;
    unsigned qp;
    /* Arithmetic inputs (explicit; no dsc_state_t). */
    int qlevel;          /* resolved QP -> qlevel for this unit (subc_map_qp_to_qlevel) */
    int cpnt_bit_depth;  /* bit depth of this unit's component */
    int original;        /* original sample */
    int predicted;       /* SamplePredict / left / block prediction result */
    int midpoint;        /* midpoint prediction (subc_find_midpoint) */
} subc_pqr_input_t;

typedef struct {
    /* Echoed transaction key. */
    unsigned slice;
    unsigned hpos;
    unsigned vpos;
    unsigned sample;
    unsigned unit;
    unsigned qp;
    /* Results. */
    int normal_residual;     /* quantized residual vs predicted */
    int midpoint_residual;   /* quantized residual vs midpoint, clamp-converged */
    int normal_recon;        /* clamp(pred + (normal_residual << qlevel)) */
    int midpoint_recon;      /* clamp(midpoint + (midpoint_residual << qlevel)) */
    int clamp_iterations;    /* number of per-tick clamp steps consumed */
} subc_pqr_result_t;

/* QuantizeResidual(original - predicted, qlevel). */
int subc_pqr_normal_residual(int original, int predicted, int qlevel);

/* QuantizeResidual(original - midpoint, qlevel), before clamping. */
int subc_pqr_midpoint_residual_raw(int original, int midpoint, int qlevel);

/* One convergence predicate: FindResidualSize(mid) <= max_residual_size.
 * max_residual_size = subc_max_residual_size(cpnt_bit_depth, qlevel). */
int subc_pqr_midpoint_clamp_done(int midpoint_residual, int max_residual_size);

/* Exactly one clamp step (single-tick operation): moves the residual one
 * unit toward zero, matching the encoder loop in PredictionLoop. */
int subc_pqr_midpoint_clamp_step(int midpoint_residual);

/* Bounded host-side composition of the clamp loop. clamp_iterations may be
 * NULL; when non-NULL it receives the number of step operations used. */
int subc_pqr_midpoint_residual(int original, int midpoint, int qlevel,
                               int cpnt_bit_depth, int *clamp_iterations);

/* Reconstruction: clamp(pred + (residual << qlevel), 0, (1<<depth)-1). */
int subc_pqr_reconstruct(int predicted, int residual, int qlevel, int cpnt_bit_depth);

/* Full per-sample step: fills result (including echoed key) from input. */
void subc_pqr_sample_step(const subc_pqr_input_t *input, subc_pqr_result_t *result);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_PQR_H */
