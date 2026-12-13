/* Explicit reviewed sub-C: subc/subc_pqr.c; copied without body rewriting. */
/* DSCE v2 core sub-C: PQR per-sample step (see subc_pqr.h).
 *
 * Semantics follow the encoder branch of PredictionLoop
 * (functional_c/group_p02.c:196-231 and :249-286) and the reconstruction
 * clamp at functional_c/group_p02.c:252-253 / :274-276.
 */
#include "subc_leaf.h"
#include "subc_pqr.h"

int subc_pqr_normal_residual(int original, int predicted, int qlevel)
{
    return subc_quantize_residual(original - predicted, qlevel);
}

int subc_pqr_midpoint_residual_raw(int original, int midpoint, int qlevel)
{
    return subc_quantize_residual(original - midpoint, qlevel);
}

int subc_pqr_midpoint_clamp_done(int midpoint_residual, int max_residual_size)
{
    return subc_find_residual_size(midpoint_residual) <= max_residual_size;
}

int subc_pqr_midpoint_clamp_step(int midpoint_residual)
{
    /* PredictionLoop bounds the midpoint residual to BPC-QP in size by
     * walking it toward zero one unit at a time. */
    return midpoint_residual > 0 ? midpoint_residual - 1 : midpoint_residual + 1;
}

int subc_pqr_midpoint_residual(int original, int midpoint, int qlevel,
                               int cpnt_bit_depth, int *clamp_iterations)
{
    int max_size = subc_max_residual_size(cpnt_bit_depth, qlevel);
    int mid = subc_pqr_midpoint_residual_raw(original, midpoint, qlevel);
    int iterations = 0;

    /* Each step strictly reduces |mid|, so the loop is bounded by the
     * initial magnitude (<= 131701 in the legal domain). */
    while (!subc_pqr_midpoint_clamp_done(mid, max_size)) {
        mid = subc_pqr_midpoint_clamp_step(mid);
        ++iterations;
    }
    if (clamp_iterations != 0)
        *clamp_iterations = iterations;
    return mid;
}

int subc_pqr_reconstruct(int predicted, int residual, int qlevel, int cpnt_bit_depth)
{
    /* 64-bit intermediate matches the independent reference driver and
     * cannot overflow for any int inputs. */
    int64_t value = (int64_t)predicted + ((int64_t)residual << qlevel);
    int64_t maximum = ((int64_t)1 << cpnt_bit_depth) - 1;

    if (value < 0)
        return 0;
    if (value > maximum)
        return (int)maximum;
    return (int)value;
}

void subc_pqr_sample_step(const subc_pqr_input_t *input, subc_pqr_result_t *result)
{
    result->slice = input->slice;
    result->hpos = input->hpos;
    result->vpos = input->vpos;
    result->sample = input->sample;
    result->unit = input->unit;
    result->qp = input->qp;

    result->normal_residual =
        subc_pqr_normal_residual(input->original, input->predicted, input->qlevel);
    result->midpoint_residual =
        subc_pqr_midpoint_residual(input->original, input->midpoint, input->qlevel,
                                   input->cpnt_bit_depth, &result->clamp_iterations);
    result->normal_recon =
        subc_pqr_reconstruct(input->predicted, result->normal_residual, input->qlevel,
                             input->cpnt_bit_depth);
    result->midpoint_recon =
        subc_pqr_reconstruct(input->midpoint, result->midpoint_residual, input->qlevel,
                             input->cpnt_bit_depth);
}
