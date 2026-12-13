/*
 * DSCE v2 module sub-C: frame input coordinates and sample unpacking.
 *
 * Slice grid coordinates, subsampling geometry constraints and the
 * byte-level unpacking of frame input rasters.  C11, no FILE*: the external
 * caller owns all files/streams and passes memory buffers.
 *
 * Provenance (reference = reproduction_inputs/reference_model/source;
 * functional_c/support holds byte-identical copies of the support files):
 *   - slice grid / origins    codec_main.c:1680-1681, 1712-1727
 *                             (slices_per_line, xs/ys loops, xstart/ystart)
 *   - subsampling crop rules  codec_main.c:1599-1609
 *   - P6 PPM raster unpack    utl.c:1184-1201 (readppm P6 branch; 8-bit
 *                             samples, or big-endian 16-bit when maxval>255)
 *   - planar 4:2:0 unpack     layout counterpart of yuv_write
 *                             (utl.c:1450-1518); note the reference reader
 *                             yuv_read (utl.c:1380-1399) reads each luma
 *                             sample twice, which is a reference defect that
 *                             no in-domain flow uses (v2 cases read PPM).
 *                             The unpacker here implements the yuv_write
 *                             layout; the differential evidence is the round
 *                             trip against reference .out.yuv files.
 *
 * Not provided (no in-domain user; ask for explicit scope before adding):
 *   - UYVY 4:2:2 rasters (utl.c:1306-1332, yuvFileFormat==1)
 *   - DPX/HDR-DPX/PGM/ASCII-PPM formats (dpx.c, hdr_dpx.c, utl.c P2/P3/P5)
 */
#ifndef DSCE_V2_SUBC_FRAME_INPUT_H
#define DSCE_V2_SUBC_FRAME_INPUT_H

#include "frame_io.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Compute the slice grid; slice_width/height must already be resolved
 * (nonzero) by subc_populate_pps(). */
subc_status_t subc_frame_slice_grid(int pic_width, int pic_height,
                                    int slice_width, int slice_height,
                                    subc_frame_grid_t *grid, subc_error_t *error);

/*
 * Origin of slice (slice_x, slice_y) exactly as the reference main loop
 * assigns them (codec_main.c:1726-1727): xstart = slice_x * slice_width,
 * ystart = slice_y * slice_height.  The final slice row/column may extend
 * past the picture; per-sample clipping is done by the pixel frontend.
 */
subc_status_t subc_frame_slice_origin(const subc_frame_grid_t *grid,
                                      int slice_x, int slice_y,
                                      int *xstart, int *ystart,
                                      subc_error_t *error);

/*
 * Reference subsampling geometry constraints (codec_main.c:1599-1609):
 * any 4:2:2/4:2:0 mode crops an odd picture width by one sample, native
 * 4:2:0 additionally crops an odd height.  *cropped flags report whether
 * the reference would print its WARNING and shrink the picture.
 */
subc_status_t subc_frame_constrain_geometry(int width, int height,
                                            int simple_422, int native_422, int native_420,
                                            int *constrained_width, int *constrained_height,
                                            int *cropped_width, int *cropped_height,
                                            subc_error_t *error);

/*
 * Unpack a binary P6 PPM raster (already read into memory by the caller)
 * into an RGB 4:4:4 picture view.  Samples are interleaved R,G,B; when
 * maxval > 255 each sample is two bytes, big-endian (utl.c:1184-1201).
 * maxval determines bits exactly like readppm (utl.c:1100-1114).
 */
subc_status_t subc_frame_unpack_p6_raster(const uint8_t *raster, size_t raster_size,
                                          int width, int height, int maxval,
                                          subc_pic_view_t *picture,
                                          subc_error_t *error);

/* Unpack the planar raster layout written by subc_frame_pack_planar()
 * (frame_output.c) into a caller-owned picture view; the exact inverse. */
subc_status_t subc_frame_unpack_planar(const uint8_t *raster, size_t raster_size,
                                       int width, int height, int bits,
                                       subc_pic_view_t *picture,
                                       subc_error_t *error);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_FRAME_INPUT_H */
