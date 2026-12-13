/*
 * DSCE v2 module sub-C: slice output.
 *
 * Reconstruction line write-out with native 4:2:0/4:2:2 coordinate
 * mapping and slice-level chunk metadata.  C11, no FILE*, no writable
 * globals; the caller owns all buffers.  Frame-level framing (DSCF header,
 * VBR/CBR chunk multiplex with y/x ordering, planar raster packing) lives
 * in frame_output.c; frame input unpacking lives in frame_input.c.
 *
 * Provenance (reference = reproduction_inputs/reference_model/source;
 * functional_c/support holds byte-identical copies of the support files):
 *   - recon line write-out    dsc_codec.c:2845-2900 end-of-line block
 *                             (functional_c/group_p05.c:489-540), including
 *                             the native 4:2:2/4:2:0 op_x mapping and the
 *                             picture-edge clip
 *   - VBR chunk final size    dsc_codec.c:2954-2974
 *                             (functional_c/group_p05.c:600-620)
 *
 * Scope boundary: the stuffing of missing VBR chunks
 * (RemoveBitsEncoderBuffer, dsc_codec.c:1132-1170) belongs to the entropy/
 * DSU sub-C, not to this module.  subc_slice_finalize_vbr_chunk_sizes()
 * therefore requires chunk_count == slice_height - 1 and reports
 * SUBC_ERR_UNSUPPORTED otherwise instead of silently succeeding.
 */
#ifndef DSCE_V2_SUBC_SLICE_OUTPUT_H
#define DSCE_V2_SUBC_SLICE_OUTPUT_H

#include "pixel_frontend.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Geometry for the reconstruction write-out (mirrors the dsc_cfg_t /
 * dsc_state_t fields the reference loop reads). */
typedef struct subc_slice_output_cfg_s {
    int slice_width;      /* dsc_state sliceWidth (halved for native modes) */
    int num_components;   /* 4 for native 4:2:2, else 3 */
    int xstart;           /* full-resolution slice origin */
    int ystart;
    int native_420;
    int native_422;
} subc_slice_output_cfg_t;

typedef struct subc_slice_recon_request_s {
    const subc_slice_output_cfg_t *cfg;
    int vpos;             /* line index within the slice */
    /* Reconstructed line, padded: sample hPos of component c is at
     * curr_line[c][SUBC_PADDING_LEFT + hPos], exactly the reference
     * currLine layout. */
    const int32_t *const *curr_line;
} subc_slice_recon_request_t;

typedef struct subc_slice_recon_response_s {
    subc_pic_view_t *output;  /* reconstruction picture (op_dsc equivalent) */
} subc_slice_recon_response_t;

/* Reference end-of-line reconstruction write-out, dsc_codec.c:2845-2900.
 * Samples that fall outside the output picture are dropped, matching the
 * reference (op_y < op->h && op_x < w) guard. */
subc_status_t subc_slice_write_recon_line(const subc_slice_recon_request_t *request,
                                          subc_slice_recon_response_t *response,
                                          subc_error_t *error);

/*
 * Reference VBR last-chunk computation, dsc_codec.c:2970-2973: after all
 * chunks but the last are known, the final chunk carries the remaining
 * post-mux bits.  chunk_sizes[0..slice_height-2] must be final and
 * chunk_count must equal slice_height-1 (see the scope note above).
 */
subc_status_t subc_slice_finalize_vbr_chunk_sizes(int *chunk_sizes, int slice_height,
                                                  int chunk_count, int post_mux_num_bits,
                                                  subc_error_t *error);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_SLICE_OUTPUT_H */
