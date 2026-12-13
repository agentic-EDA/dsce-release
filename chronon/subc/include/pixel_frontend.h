/*
 * DSCE v2 module sub-C: pixel frontend.
 *
 * PopulateOrigLine, RGB<->YCoCg / RGB<->YUV conversion and the native
 * 4:2:0 / 4:2:2 sample rearrangements.  C11, no FILE*, no writable globals;
 * pictures are caller-owned plane views (base pointer + stride), slice line
 * buffers are caller-owned padded rows.  Reference error exits map to
 * SUBC_ERR_* returns.
 *
 * Provenance (reference = reproduction_inputs/reference_model/source;
 * functional_c/support holds byte-identical copies of the support
 * files, while dsc_codec.c line numbers refer to the reference source
 * whose reviewed split lives in functional_c/group_p01..p05.c):
 *   - PopulateOrigLine        dsc_codec.c:2225-2282 (via functional_c/group_p05.c:111-168)
 *   - rgb2ycocg               dsc_utils.c:145-218  (REDUCE_CHROMA_16BPC is
 *   - ycocg2rgb               dsc_utils.c:225-300   defined by the reference
 *                             build at dsc_utils.c:55, so the 16bpc
 *                             reduced-chroma branches are the live ones and
 *                             are ported as such)
 *   - rgb2yuv                 utl.c:305-386
 *   - yuv2rgb                 utl.c:389-465
 *   - simple422to444          dsc_utils.c:306-338  (MN_SIMPLE_422_444)
 *   - simple444to422          dsc_utils.c:344-373  (MN_SIMPLE_444_422)
 *   - native 4:2:0 pack       codec_main.c:1613-1632 (input side)
 *   - native 4:2:0 unpack     codec_main.c:1767-1786 (output side)
 *   - component count/sliceWidth rules  dsc_codec.c:2017, 2080-2093
 *
 * Not ported (reference itself aborts on these paths):
 *   - yuv_422_444_region / yuv_444_422_region (dsc_utils.c:375-390 print
 *     "not supported" and exit), i.e. the native 4:2:2 + RGB-input pipeline.
 *     The colour converters below are pure ports and do not reject that
 *     combination themselves; composing a supported pipeline is the
 *     caller's responsibility, exactly as in the reference.
 */
#ifndef DSCE_V2_SUBC_PIXEL_FRONTEND_H
#define DSCE_V2_SUBC_PIXEL_FRONTEND_H

#include "config.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Numeric values mirror the reference color_e/chroma_e enums (vdo.h:54-55). */
typedef enum subc_color_e { SUBC_COLOR_RGB = 0, SUBC_COLOR_YUV_SD = 1, SUBC_COLOR_YUV_HD = 2 } subc_color_t;
typedef enum subc_chroma_e { SUBC_CHROMA_420 = 0, SUBC_CHROMA_422 = 1, SUBC_CHROMA_444 = 2 } subc_chroma_t;

/* One component plane of a caller-owned picture. */
typedef struct subc_plane_s {
    int32_t *data;        /* first sample of the plane */
    ptrdiff_t stride;     /* samples per row */
} subc_plane_t;

/*
 * Picture view replacing the reference pic_t for the paths ported here.
 * w/h/bits describe the full picture; plane[0..2] are R,G,B for RGB or
 * Y,U,V for YUV.  Chroma planes of 4:2:2 pictures are w/2 samples wide,
 * chroma planes of 4:2:0 pictures are w/2 by h/2 (matching pcreate_ext).
 */
typedef struct subc_pic_view_s {
    subc_color_t color;
    subc_chroma_t chroma;
    int w;
    int h;
    int bits;
    subc_plane_t plane[3];
} subc_pic_view_t;

/*
 * Slice-line geometry consumed by subc_frontend_populate_orig_line().
 * slice_width is the reference dsc_state_t.sliceWidth (slice_width >> 1 for
 * native 4:2:0/4:2:2, dsc_codec.c:2017); num_components is 4 for native
 * 4:2:2 and 3 otherwise (dsc_codec.c:2080-2093).
 */
typedef struct subc_frontend_line_cfg_s {
    int slice_width;
    int num_components;
    int cpnt_bit_depth[SUBC_NUM_COMPONENTS];
    int xstart;           /* full-resolution slice origin (dsc_cfg xstart) */
    int ystart;           /* full-resolution slice origin (dsc_cfg ystart) */
    int native_420;
    int native_422;
} subc_frontend_line_cfg_t;

typedef struct subc_frontend_line_request_s {
    const subc_frontend_line_cfg_t *cfg;
    const subc_pic_view_t *picture;   /* encoder input picture */
    int vpos;                         /* line index within the slice */
} subc_frontend_line_request_t;

typedef struct subc_frontend_line_response_s {
    /* Caller buffers of slice_width + SUBC_PADDING_LEFT + SUBC_PADDING_RIGHT
     * samples each; samples are written at [SUBC_PADDING_LEFT + i]. */
    int32_t *orig_line[SUBC_NUM_COMPONENTS];
} subc_frontend_line_response_t;

/* Reference PopulateOrigLine(), dsc_codec.c:2225-2282. */
subc_status_t subc_frontend_populate_orig_line(const subc_frontend_line_request_t *request,
                                               subc_frontend_line_response_t *response,
                                               subc_error_t *error);

/* Reference rgb2ycocg(), dsc_utils.c:145-218: converts the slice region
 * [ystart, ystart+slice_height) x [xstart, xstart+slice_width) clipped to
 * the picture.  ip must be RGB 4:4:4, op YUV 4:4:4, same size. */
subc_status_t subc_frontend_rgb_to_ycocg(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                         const subc_dsc_cfg_t *cfg, subc_error_t *error);

/* Reference ycocg2rgb(), dsc_utils.c:225-300 (same region rules). */
subc_status_t subc_frontend_ycocg_to_rgb(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                         const subc_dsc_cfg_t *cfg, subc_error_t *error);

/* Reference rgb2yuv(), utl.c:305-386: full frame, BT.601 (YUV_SD) or
 * BT.709 (YUV_HD) with the reference's float arithmetic. */
subc_status_t subc_frontend_rgb_to_yuv(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                       subc_error_t *error);

/* Reference yuv2rgb(), utl.c:389-465: full frame. */
subc_status_t subc_frontend_yuv_to_rgb(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                       subc_error_t *error);

/* Reference yuv_444_422(), utl.c (chm_444_422_03: 3-tap [0.25,0.5,0.25]). */
subc_status_t subc_frontend_yuv_444_to_422(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                           subc_error_t *error);

/* Reference yuv_422_420(), utl.c (chm_422_420_03, vertical 3-tap). */
subc_status_t subc_frontend_yuv_422_to_420(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                           subc_error_t *error);

/* Reference convertbits(), utl.c:710-...: scale (2^new-1)/(2^old-1), optional
 * 0.5 rounding, truncating cast. */
subc_status_t subc_frontend_convert_bits(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                         int rounding, subc_error_t *error);

/* Reference simple422to444(), dsc_utils.c:306-338 (MN_SIMPLE_422_444). */
subc_status_t subc_frontend_simple_422_to_444(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                              subc_error_t *error);

/* Reference simple444to422(), dsc_utils.c:344-373 (MN_SIMPLE_444_422). */
subc_status_t subc_frontend_simple_444_to_422(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                              subc_error_t *error);

/*
 * Reference native 4:2:0 horizontal packing, codec_main.c:1613-1632.
 * ip: YUV 4:2:0 picture w x h (chroma w/2 x h/2).
 * op: packed picture w/2 x h whose planes hold, per reference:
 *   op.y[i][j] = ip.y[i][2j];  op.u[i][j] = ip.y[i][2j+1];
 *   even i: op.v[i][j] = ip.u[i/2][j];  odd i: op.v[i][j] = ip.v[i/2][j].
 */
subc_status_t subc_frontend_native_420_pack(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                            subc_error_t *error);

/* Reference native 4:2:0 unpack of the reconstruction, codec_main.c:1767-1786.
 * ip: packed picture w/2 x h; op: YUV 4:2:0 picture w x h. */
subc_status_t subc_frontend_native_420_unpack(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                              subc_error_t *error);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_PIXEL_FRONTEND_H */
