/* Explicit reviewed sub-C: subc/pixel_frontend.c; copied without body rewriting. */
/*
 * DSCE v2 module sub-C: pixel frontend.  See pixel_frontend.h for the
 * provenance table.  Ports are expression-for-expression identical to the
 * reference; reference exit(1) validation maps to SUBC_ERR_* returns.
 */
#include "pixel_frontend.h"

#include <stdio.h>
#include <string.h>

#define SUBC_MIN(X, Y) ((X) < (Y) ? (X) : (Y))
#define SUBC_CLAMP(X, LO, HI) ((X) > (HI) ? (HI) : ((X) < (LO) ? (LO) : (X)))

static subc_status_t fail(subc_error_t *error, subc_status_t code, const char *message)
{
    if (error) {
        error->code = code;
        snprintf(error->message, SUBC_MESSAGE_SIZE, "%s", message);
    }
    return code;
}

static int32_t plane_at(const subc_plane_t *plane, int row, int col)
{
    return plane->data[(ptrdiff_t)row * plane->stride + col];
}

static void plane_put(subc_plane_t *plane, int row, int col, int32_t value)
{
    plane->data[(ptrdiff_t)row * plane->stride + col] = value;
}

/* Reference PopulateOrigLine(), dsc_codec.c:2225-2282. */
subc_status_t subc_frontend_populate_orig_line(const subc_frontend_line_request_t *request,
                                               subc_frontend_line_response_t *response,
                                               subc_error_t *error)
{
    int i, cpnt, pic_w, yidx;
    int xstart, lastpos;
    const subc_frontend_line_cfg_t *cfg;
    const subc_pic_view_t *ip;

    if (!request || !response || !request->cfg || !request->picture)
        return fail(error, SUBC_ERR_ARGUMENT, "populate_orig_line: null argument");
    cfg = request->cfg;
    ip = request->picture;
    if (cfg->num_components < 1 || cfg->num_components > SUBC_NUM_COMPONENTS)
        return fail(error, SUBC_ERR_ARGUMENT, "populate_orig_line: bad component count");
    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt)
        if (!response->orig_line[cpnt])
            return fail(error, SUBC_ERR_ARGUMENT, "populate_orig_line: null orig_line buffer");

    xstart = cfg->xstart >> (cfg->native_420 || cfg->native_422);
    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt)
    {
        pic_w = ip->w;
        if (cfg->native_422 && (cpnt >= 1) && (cpnt <= 2))
            pic_w >>= 1;
        for (i = 0; i < cfg->slice_width + SUBC_PADDING_RIGHT; ++i)
        {
            if (cfg->native_422 && (cpnt == 0 || cpnt == 3))
                lastpos = SUBC_MIN(pic_w, (xstart + cfg->slice_width) * 2) - 1;
            else
                lastpos = SUBC_MIN(pic_w, xstart + cfg->slice_width) - 1;

            yidx = SUBC_MIN(cfg->ystart + request->vpos, ip->h - 1);
            /* Padding for lines that fall off the bottom of the raster uses midpoint value */
            if (cfg->ystart + request->vpos >= ip->h)
                response->orig_line[cpnt][i + SUBC_PADDING_LEFT] = 1 << (cfg->cpnt_bit_depth[cpnt] - 1);
            else if (cfg->native_422)
            {
                switch (cpnt)
                {
                case 0:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[0], yidx, SUBC_MIN((xstart + i) * 2, lastpos));
                    break;
                case 1:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[1], yidx, SUBC_MIN(xstart + i, lastpos));
                    break;
                case 2:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[2], yidx, SUBC_MIN(xstart + i, lastpos));
                    break;
                case 3:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[0], yidx, SUBC_MIN((xstart + i) * 2 + 1, lastpos));
                    break;
                }
            }
            else
            {
                switch (cpnt)
                {
                case 0:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[0], yidx, SUBC_MIN(xstart + i, lastpos));
                    break;
                case 1:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[1], yidx, SUBC_MIN(xstart + i, lastpos));
                    break;
                case 2:
                    response->orig_line[cpnt][i + SUBC_PADDING_LEFT] =
                        plane_at(&ip->plane[2], yidx, SUBC_MIN(xstart + i, lastpos));
                    break;
                }
            }
        }
    }
    return SUBC_OK;
}

/* Reference rgb2ycocg(), dsc_utils.c:145-218 (MODEL NOTE MN_ENC_CSC). */
subc_status_t subc_frontend_rgb_to_ycocg(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                         const subc_dsc_cfg_t *cfg, subc_error_t *error)
{
    int i, j;
    int r, g, b;
    int y, co, cg;
    int half;

    if (!ip || !op || !cfg)
        return fail(error, SUBC_ERR_ARGUMENT, "rgb_to_ycocg: null argument");
    if (ip->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2ycocg() Incorrect input chroma type.");
    if (ip->color != SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2ycocg() Incorrect input color type.");
    if (ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2ycocg() Incorrect picture size.");
    if (op->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2ycocg() Incorrect output chroma type.");
    if (op->color != SUBC_COLOR_YUV_SD && op->color != SUBC_COLOR_YUV_HD)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2ycocg() Incorrect output color type.");

    half = 1 << (ip->bits - 1);

    for (i = cfg->ystart; i < cfg->ystart + cfg->slice_height; i++)
    {
        if (i >= ip->h)
            break;
        for (j = cfg->xstart; j < cfg->xstart + cfg->slice_width; j++)
        {
            int t;
            if (j >= ip->w)
                break;
            r = plane_at(&ip->plane[0], i, j);
            g = plane_at(&ip->plane[1], i, j);
            b = plane_at(&ip->plane[2], i, j);

            /* *MODEL NOTE* MN_ENC_CSC */
            co = r - b;
            t = b + (co >> 1);
            cg = g - t;
            y = t + (cg >> 1);

            plane_put(&op->plane[0], i, j, y);
            if (ip->bits == 16)
            {
                /* REDUCE_CHROMA_16BPC is defined by the reference build
                 * (dsc_utils.c:55), so the 16bpc branch is the live one */
                plane_put(&op->plane[1], i, j, SUBC_MIN(0xffff, ((co + 1) >> 1) + half));
                plane_put(&op->plane[2], i, j, SUBC_MIN(0xffff, ((cg + 1) >> 1) + half));
            }
            else
            {
                plane_put(&op->plane[1], i, j, co + half * 2);
                plane_put(&op->plane[2], i, j, cg + half * 2);
            }
        }
    }
    return SUBC_OK;
}

/* Reference ycocg2rgb(), dsc_utils.c:225-300 (MODEL NOTE MN_DEC_CSC). */
subc_status_t subc_frontend_ycocg_to_rgb(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                         const subc_dsc_cfg_t *cfg, subc_error_t *error)
{
    int i, j;
    int y, co, cg, r, g, b;
    int half, max;

    if (!ip || !op || !cfg)
        return fail(error, SUBC_ERR_ARGUMENT, "ycocg_to_rgb: null argument");
    if (ip->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "ycocg2rgb() Incorrect input chroma type.");
    if (ip->color != SUBC_COLOR_YUV_SD && ip->color != SUBC_COLOR_YUV_HD)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "ycocg2rgb() Incorrect input color type.");
    if (ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "ycocg2rgb() Incorrect picture size.");
    if (op->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "ycocg2rgb() Incorrect output chroma type.");
    if (op->color != SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "ycocg2rgb() Incorrect output color type.");

    half = 1 << (ip->bits - 1);
    max = (1 << ip->bits) - 1;

    for (i = cfg->ystart; i < cfg->ystart + cfg->slice_height; i++)
    {
        if (i >= ip->h)
            break;
        for (j = cfg->xstart; j < cfg->xstart + cfg->slice_width; j++)
        {
            int t;

            if (j >= ip->w)
                break;

            /* *MODEL NOTE* MN_DEC_CSC */
            y = plane_at(&ip->plane[0], i, j);
            if (ip->bits == 16)
            {
                /* REDUCE_CHROMA_16BPC live branch, dsc_utils.c:277-284 */
                co = (plane_at(&ip->plane[1], i, j) - half) << 1;
                cg = (plane_at(&ip->plane[2], i, j) - half) << 1;
            }
            else
            {
                co = plane_at(&ip->plane[1], i, j) - half * 2;
                cg = plane_at(&ip->plane[2], i, j) - half * 2;
            }

            t = y - (cg >> 1);
            g = cg + t;
            b = t - (co >> 1);
            r = co + b;

            plane_put(&op->plane[0], i, j, SUBC_CLAMP(r, 0, max));
            plane_put(&op->plane[1], i, j, SUBC_CLAMP(g, 0, max));
            plane_put(&op->plane[2], i, j, SUBC_CLAMP(b, 0, max));
        }
    }
    return SUBC_OK;
}

/* Reference rgb2yuv(), utl.c:305-386 (float arithmetic kept identical). */
subc_status_t subc_frontend_rgb_to_yuv(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                       subc_error_t *error)
{
    int i, j;
    float r, g, b;
    float y, u, v;
    int black, half, max;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "rgb_to_yuv: null argument");
    if (ip->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2yuv() Incorrect input chroma type.");
    if (ip->color != SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2yuv() Incorrect input color type.");
    if (ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2yuv() Incorrect picture size.");
    if (op->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2yuv() Incorrect output chroma type.");
    if (op->color != SUBC_COLOR_YUV_SD && op->color != SUBC_COLOR_YUV_HD)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "rgb2yuv() Incorrect output color type.");
    if ((ip->bits < 8) || (ip->bits > 16))
        return fail(error, SUBC_ERR_UNSUPPORTED, "rgb2yuv() Unsupported bit resolution.");

    black = 16 << (ip->bits - 8);
    half = 128 << (ip->bits - 8);
    max = (256 << (ip->bits - 8)) - 1;

    for (i = 0; i < op->h; i++)
        for (j = 0; j < op->w; j++)
        {
            r = (float)plane_at(&ip->plane[0], i, j);
            g = (float)plane_at(&ip->plane[1], i, j);
            b = (float)plane_at(&ip->plane[2], i, j);

            if (op->color == SUBC_COLOR_YUV_SD) /* 601 */
            {
                y = (float)(0.257 * r + 0.504 * g + 0.098 * b + black);
                u = (float)(-0.148 * r - 0.291 * g + 0.439 * b + half);
                v = (float)(0.439 * r - 0.368 * g - 0.071 * b + half);
            }
            else /* YUV_HD, 709; other color types rejected above */
            {
                y = (float)(0.183 * r + 0.614 * g + 0.062 * b + black);
                u = (float)(-0.101 * r - 0.338 * g + 0.439 * b + half);
                v = (float)(0.439 * r - 0.399 * g - 0.040 * b + half);
            }

            /* rounding */
            y += 0.5;
            u += 0.5;
            v += 0.5;

            plane_put(&op->plane[0], i, j, (int32_t)SUBC_CLAMP(y, 0, max));
            plane_put(&op->plane[1], i, j, (int32_t)SUBC_CLAMP(u, 0, max));
            plane_put(&op->plane[2], i, j, (int32_t)SUBC_CLAMP(v, 0, max));
        }
    return SUBC_OK;
}

/* Reference yuv2rgb(), utl.c:389-465 (float/double arithmetic kept identical). */
subc_status_t subc_frontend_yuv_to_rgb(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                       subc_error_t *error)
{
    int i, j;

    double r, g, b;
    float y, u, v;
    int black, half, max;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "yuv_to_rgb: null argument");
    if (ip->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv2rgb() Incorrect input chroma type.");
    if (ip->color != SUBC_COLOR_YUV_SD && ip->color != SUBC_COLOR_YUV_HD)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv2rgb() Incorrect input color type.");
    if (ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv2rgb() Incorrect picture size.");
    if (op->chroma != SUBC_CHROMA_444)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv2rgb() Incorrect output chroma type.");
    if (op->color != SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv2rgb() Incorrect output color type.");

    black = 16 << (ip->bits - 8);
    half = 128 << (ip->bits - 8);
    max = (256 << (ip->bits - 8)) - 1;

    for (i = 0; i < op->h; i++)
        for (j = 0; j < op->w; j++)
        {
            y = (float)plane_at(&ip->plane[0], i, j);
            u = (float)plane_at(&ip->plane[1], i, j);
            v = (float)plane_at(&ip->plane[2], i, j);

            if (ip->color == SUBC_COLOR_YUV_SD) /* 601 */
            {
                r = 1.164 * (y - black) + 1.596 * (v - half);
                g = 1.164 * (y - black) - 0.813 * (v - half) - 0.391 * (u - half);
                b = 1.164 * (y - black) + 2.018 * (u - half);
            }
            else /* YUV_HD, 709; other color types rejected above */
            {
                r = 1.164 * (y - black) + 1.793 * (v - half);
                g = 1.164 * (y - black) - 0.534 * (v - half) - 0.213 * (u - half);
                b = 1.164 * (y - black) + 2.115 * (u - half);
            }

            r += 0.5;
            g += 0.5;
            b += 0.5;

            plane_put(&op->plane[0], i, j, (int32_t)SUBC_CLAMP(r, 0, max));
            plane_put(&op->plane[1], i, j, (int32_t)SUBC_CLAMP(g, 0, max));
            plane_put(&op->plane[2], i, j, (int32_t)SUBC_CLAMP(b, 0, max));
        }
    return SUBC_OK;
}

/* Reference simple422to444(), dsc_utils.c:306-338 (MODEL NOTE MN_SIMPLE_422_444). */
subc_status_t subc_frontend_simple_422_to_444(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                              subc_error_t *error)
{
    int i, j;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "simple_422_to_444: null argument");
    if ((ip->w != op->w) || (ip->h != op->h))
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "simple422to444() expects input and output raster sizes to match");
    if ((op->color == SUBC_COLOR_RGB) || (ip->chroma != SUBC_CHROMA_422) || (op->chroma != SUBC_CHROMA_444))
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "simple422to444() expects 4:2:2 input and 4:4:4 output");

    for (i = 0; i < ip->h; ++i)
    {
        for (j = 0; j < ip->w; ++j)
        {
            plane_put(&op->plane[0], i, j, plane_at(&ip->plane[0], i, j));
            if ((j % 2) && (j < ip->w - 1))
            {
                plane_put(&op->plane[1], i, j,
                          (plane_at(&ip->plane[1], i, j / 2) + plane_at(&ip->plane[1], i, j / 2 + 1)) >> 1);
                plane_put(&op->plane[2], i, j,
                          (plane_at(&ip->plane[2], i, j / 2) + plane_at(&ip->plane[2], i, j / 2 + 1)) >> 1);
            } else {
                plane_put(&op->plane[1], i, j, plane_at(&ip->plane[1], i, j / 2));
                plane_put(&op->plane[2], i, j, plane_at(&ip->plane[2], i, j / 2));
            }
        }
    }
    return SUBC_OK;
}

/* Reference simple444to422(), dsc_utils.c:344-373 (MODEL NOTE MN_SIMPLE_444_422). */
subc_status_t subc_frontend_simple_444_to_422(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                              subc_error_t *error)
{
    int i, j;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "simple_444_to_422: null argument");
    if ((ip->w != op->w) || (ip->h != op->h))
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "simple444to422() expects input and output raster sizes to match");
    if ((ip->color == SUBC_COLOR_RGB) || (op->chroma != SUBC_CHROMA_422) || (ip->chroma != SUBC_CHROMA_444))
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "simple444to422() expects 4:4:4 input and 4:2:2 output");

    for (i = 0; i < ip->h; ++i)
    {
        for (j = 0; j < ip->w; ++j)
        {
            plane_put(&op->plane[0], i, j, plane_at(&ip->plane[0], i, j));
            if ((j % 2) == 0)
            {
                plane_put(&op->plane[1], i, j / 2, plane_at(&ip->plane[1], i, j));
                plane_put(&op->plane[2], i, j / 2, plane_at(&ip->plane[2], i, j));
            }
        }
    }
    return SUBC_OK;
}

/* Reference yuv_444_422(), utl.c:534-615: chroma 3-tap [0.25,0.5,0.25]. */
subc_status_t subc_frontend_yuv_444_to_422(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                           subc_error_t *error)
{
    int i, j, k, max;
    float sum;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "yuv_444_422: null argument");
    if (ip->chroma != SUBC_CHROMA_444 || ip->color == SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv_444_422 expects YUV 4:4:4 input");
    if (op->chroma != SUBC_CHROMA_422 || op->color == SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv_444_422 expects YUV 4:2:2 output");
    if (ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv_444_422: picture size mismatch");
    if (ip->w > (1 << 20) || ip->h > (1 << 20))
        return fail(error, SUBC_ERR_UNSUPPORTED, "yuv_444_422: bounds");

    max = (1 << ip->bits) - 1;
    for (i = 0; i < op->h; ++i)
        for (j = 0; j < op->w; ++j)
            plane_put(&op->plane[0], i, j, plane_at(&ip->plane[0], i, j));
    for (i = 0; i < op->h; ++i) {
        for (j = 0; j < op->w / 2; ++j) {
            sum = 0.0f;
            for (k = -1; k <= 1; ++k) {
                int jj = 2 * j + k;
                jj = jj < 0 ? 0 : (jj >= ip->w ? ip->w - 1 : jj);
                sum += (float)plane_at(&ip->plane[1], i, jj) * (k == 0 ? 0.5f : 0.25f);
            }
            plane_put(&op->plane[1], i, j, (int32_t)(int)SUBC_CLAMP(sum, 0, max));
        }
        for (j = 0; j < op->w / 2; ++j) {
            sum = 0.0f;
            for (k = -1; k <= 1; ++k) {
                int jj = 2 * j + k;
                jj = jj < 0 ? 0 : (jj >= ip->w ? ip->w - 1 : jj);
                sum += (float)plane_at(&ip->plane[2], i, jj) * (k == 0 ? 0.5f : 0.25f);
            }
            plane_put(&op->plane[2], i, j, (int32_t)(int)SUBC_CLAMP(sum, 0, max));
        }
    }
    return SUBC_OK;
}

/* Reference yuv_422_420(), utl.c:616-700: vertical chroma 3-tap. */
subc_status_t subc_frontend_yuv_422_to_420(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                           subc_error_t *error)
{
    int i, j, k, max, half_w;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "yuv_422_420: null argument");
    if (ip->chroma != SUBC_CHROMA_422 || ip->color == SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv_422_420 expects YUV 4:2:2 input");
    if (op->chroma != SUBC_CHROMA_420 || op->color == SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv_422_420 expects YUV 4:2:0 output");
    if (ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "yuv_422_420: picture size mismatch");
    if (ip->w > (1 << 20) || ip->h > (1 << 20))
        return fail(error, SUBC_ERR_UNSUPPORTED, "yuv_422_420: bounds");

    max = (1 << ip->bits) - 1;
    half_w = op->w / 2;
    for (i = 0; i < op->h; ++i)
        for (j = 0; j < op->w; ++j)
            plane_put(&op->plane[0], i, j, plane_at(&ip->plane[0], i, j));
    for (i = 0; i < op->h / 2; ++i) {
        for (j = 0; j < half_w; ++j) {
            float sum = 0.0f;
            for (k = -1; k <= 1; ++k) {
                int ii = 2 * i + k;
                ii = ii < 0 ? 0 : (ii >= ip->h ? ip->h - 1 : ii);
                sum += (float)plane_at(&ip->plane[1], ii, j) * (k == 0 ? 0.5f : 0.25f);
            }
            plane_put(&op->plane[1], i, j, (int32_t)(int)SUBC_CLAMP(sum, 0, max));
        }
        for (j = 0; j < half_w; ++j) {
            float sum = 0.0f;
            for (k = -1; k <= 1; ++k) {
                int ii = 2 * i + k;
                ii = ii < 0 ? 0 : (ii >= ip->h ? ip->h - 1 : ii);
                sum += (float)plane_at(&ip->plane[2], ii, j) * (k == 0 ? 0.5f : 0.25f);
            }
            plane_put(&op->plane[2], i, j, (int32_t)(int)SUBC_CLAMP(sum, 0, max));
        }
    }
    return SUBC_OK;
}

/* Reference convertbits(), utl.c:710-...; rounding is 0 or 0.5. */
subc_status_t subc_frontend_convert_bits(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                         int rounding, subc_error_t *error)
{
    int cpnt, i, j;
    double scale, round_value;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "convert_bits: null argument");
    if (ip->chroma != op->chroma || ip->w != op->w || ip->h != op->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "convert_bits: picture mismatch");
    scale = 1.0 / ((double)((1 << ip->bits) - 1));
    scale *= (double)((1 << op->bits) - 1);
    round_value = rounding ? 0.5 : 0.0;
    for (cpnt = 0; cpnt < 3; ++cpnt) {
        const int pw = (cpnt == 0 || op->chroma == SUBC_CHROMA_444) ? op->w : op->w / 2;
        const int ph = (cpnt == 0 || op->chroma != SUBC_CHROMA_420) ? op->h : op->h / 2;
        for (i = 0; i < ph; ++i)
            for (j = 0; j < pw; ++j) {
                double value = (double)plane_at(&ip->plane[cpnt], i, j) * scale + round_value;
                plane_put(&op->plane[cpnt], i, j, (int32_t)(int)value);
            }
    }
    return SUBC_OK;
}

/* Reference native 4:2:0 horizontal packing, codec_main.c:1613-1632. */
subc_status_t subc_frontend_native_420_pack(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                            subc_error_t *error)
{
    int i, j;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "native_420_pack: null argument");
    if (ip->chroma != SUBC_CHROMA_420 || ip->color == SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "native_420_pack expects a YUV 4:2:0 input picture");
    if (op->w != ip->w / 2 || op->h != ip->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "native_420_pack expects a half-width full-height output picture");
    if ((ip->w & 1) || (ip->h & 1))
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "native_420_pack expects even picture dimensions");

    for (i = 0; i < op->h; i++) {
        for (j = 0; j < op->w; j++) {
            plane_put(&op->plane[0], i, j, plane_at(&ip->plane[0], i, j * 2));
            plane_put(&op->plane[1], i, j, plane_at(&ip->plane[0], i, j * 2 + 1));

            if (i % 2)
                plane_put(&op->plane[2], i, j, plane_at(&ip->plane[2], i / 2, j));
            else
                plane_put(&op->plane[2], i, j, plane_at(&ip->plane[1], i / 2, j));
        }
    }
    return SUBC_OK;
}

/* Reference native 4:2:0 unpack of the reconstruction, codec_main.c:1767-1786. */
subc_status_t subc_frontend_native_420_unpack(const subc_pic_view_t *ip, subc_pic_view_t *op,
                                              subc_error_t *error)
{
    int i, j;

    if (!ip || !op)
        return fail(error, SUBC_ERR_ARGUMENT, "native_420_unpack: null argument");
    if (op->chroma != SUBC_CHROMA_420 || op->color == SUBC_COLOR_RGB)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "native_420_unpack expects a YUV 4:2:0 output picture");
    if (op->w != ip->w * 2 || op->h != ip->h)
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "native_420_unpack expects a double-width output picture");

    for (i = 0; i < op->h; i++) {
        for (j = 0; j < ip->w; j++) {
            plane_put(&op->plane[0], i, j * 2, plane_at(&ip->plane[0], i, j));
            plane_put(&op->plane[0], i, j * 2 + 1, plane_at(&ip->plane[1], i, j));

            if (i % 2)
                plane_put(&op->plane[2], i / 2, j, plane_at(&ip->plane[2], i, j));
            else
                plane_put(&op->plane[1], i / 2, j, plane_at(&ip->plane[2], i, j));
        }
    }
    return SUBC_OK;
}
