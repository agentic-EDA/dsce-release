/*
 * DSCE v2 module sub-C: frame I/O common types.
 *
 * This header is the shared type base for the two frame I/O translation
 * units; there is intentionally no frame_io.c, so nothing here can be
 * compiled twice into the same static library:
 *
 *   - frame_input.c   slice grid/origin coordinates, subsampling crop
 *                     rules, P6 PPM raster unpack, planar raster unpack
 *                     (declarations in frame_input.h)
 *   - frame_output.c  planar raster pack, DSCF header, VBR/CBR chunk
 *                     multiplex/demultiplex with y/x ordering
 *                     (declarations in frame_output.h)
 *
 * The only shared helper, subc_frame_planar_size(), is static inline here
 * so both sides (and external callers) use it without a link dependency.
 *
 * Provenance (reference = reproduction_inputs/reference_model/source;
 * functional_c/support holds byte-identical copies of the support files):
 *   - planar raster byte size  utl.c:1480 (yuv_write framesize)
 */
#ifndef DSCE_V2_SUBC_FRAME_IO_H
#define DSCE_V2_SUBC_FRAME_IO_H

#include "pixel_frontend.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct subc_frame_grid_s {
    int pic_width;
    int pic_height;
    int slice_width;
    int slice_height;
    int slices_per_line;   /* reference codec_main.c:1681 */
    int slice_rows;        /* ceil(pic_height / slice_height) */
    int slice_count;       /* slices_per_line * slice_rows */
} subc_frame_grid_t;

/* Byte size of the reference planar raster (utl.c:1480):
 * framesize = width*height*3/(mode16bit ? 1 : 2). */
static inline subc_status_t subc_frame_planar_size(int width, int height, int bits,
                                                   size_t *raster_size, subc_error_t *error)
{
    if (!raster_size) {
        if (error) {
            error->code = SUBC_ERR_ARGUMENT;
            error->message[0] = '\0';
        }
        return SUBC_ERR_ARGUMENT;
    }
    if (width < 1 || height < 1 || bits < 1 || bits > 16) {
        if (error) {
            error->code = SUBC_ERR_RANGE;
            error->message[0] = '\0';
        }
        return SUBC_ERR_RANGE;
    }
    *raster_size = (size_t)width * (size_t)height * 3u / (bits > 8 ? 1u : 2u);
    return SUBC_OK;
}

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_FRAME_IO_H */
