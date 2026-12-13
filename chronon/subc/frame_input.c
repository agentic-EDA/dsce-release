/* Explicit reviewed sub-C: subc/frame_input.c; copied without body rewriting. */
/*
 * DSCE v2 module sub-C: frame input coordinates and sample unpacking.
 * See frame_input.h for the provenance table.
 */
#include "frame_input.h"

#include <stdio.h>
#include <string.h>

static subc_status_t fail(subc_error_t *error, subc_status_t code, const char *message)
{
    if (error) {
        error->code = code;
        snprintf(error->message, SUBC_MESSAGE_SIZE, "%s", message);
    }
    return code;
}

static void plane_set(subc_plane_t *plane, int row, int col, int32_t value)
{
    plane->data[(ptrdiff_t)row * plane->stride + col] = value;
}

/* Reference slice grid, codec_main.c:1680-1681 and the ys/xs loops at
 * codec_main.c:1712-1716. */
subc_status_t subc_frame_slice_grid(int pic_width, int pic_height,
                                    int slice_width, int slice_height,
                                    subc_frame_grid_t *grid, subc_error_t *error)
{
    if (!grid)
        return fail(error, SUBC_ERR_ARGUMENT, "slice_grid: null grid");
    if (pic_width < 1 || pic_height < 1 || slice_width < 1 || slice_height < 1)
        return fail(error, SUBC_ERR_RANGE, "slice_grid: dimensions must be positive");
    grid->pic_width = pic_width;
    grid->pic_height = pic_height;
    grid->slice_width = slice_width;
    grid->slice_height = slice_height;
    grid->slices_per_line = (pic_width + slice_width - 1) / slice_width;
    grid->slice_rows = (pic_height + slice_height - 1) / slice_height;
    grid->slice_count = grid->slices_per_line * grid->slice_rows;
    return SUBC_OK;
}

/* Reference slice origin assignment, codec_main.c:1726-1727. */
subc_status_t subc_frame_slice_origin(const subc_frame_grid_t *grid,
                                      int slice_x, int slice_y,
                                      int *xstart, int *ystart,
                                      subc_error_t *error)
{
    if (!grid || !xstart || !ystart)
        return fail(error, SUBC_ERR_ARGUMENT, "slice_origin: null argument");
    if (slice_x < 0 || slice_x >= grid->slices_per_line ||
        slice_y < 0 || slice_y >= grid->slice_rows)
        return fail(error, SUBC_ERR_BOUNDS, "slice_origin: slice index outside the grid");
    *xstart = slice_x * grid->slice_width;
    *ystart = slice_y * grid->slice_height;
    return SUBC_OK;
}

/* Reference crop rules, codec_main.c:1599-1609. */
subc_status_t subc_frame_constrain_geometry(int width, int height,
                                            int simple_422, int native_422, int native_420,
                                            int *constrained_width, int *constrained_height,
                                            int *cropped_width, int *cropped_height,
                                            subc_error_t *error)
{
    if (!constrained_width || !constrained_height || !cropped_width || !cropped_height)
        return fail(error, SUBC_ERR_ARGUMENT, "constrain_geometry: null argument");
    if (width < 1 || height < 1)
        return fail(error, SUBC_ERR_RANGE, "constrain_geometry: dimensions must be positive");
    *cropped_width = 0;
    *cropped_height = 0;
    if ((simple_422 || native_422 || native_420) && (width % 2))
    {
        width--;
        *cropped_width = 1;
    }
    if (native_420 && (height % 2))
    {
        height--;
        *cropped_height = 1;
    }
    *constrained_width = width;
    *constrained_height = height;
    return SUBC_OK;
}

/* Reference readppm P6 branch, utl.c:1184-1201, plus the maxval->bits rule
 * of utl.c:1100-1114. */
subc_status_t subc_frame_unpack_p6_raster(const uint8_t *raster, size_t raster_size,
                                          int width, int height, int maxval,
                                          subc_pic_view_t *picture,
                                          subc_error_t *error)
{
    int i, j;
    int wide;
    size_t needed;
    const uint8_t *cursor;

    if (!raster || !picture)
        return fail(error, SUBC_ERR_ARGUMENT, "unpack_p6: null argument");
    if (width < 1 || height < 1)
        return fail(error, SUBC_ERR_RANGE, "unpack_p6: dimensions must be positive");
    if (maxval < 1 || maxval > 65535)
        return fail(error, SUBC_ERR_RANGE, "PPM read error: bad maxval");
    wide = (maxval > 255);
    needed = (size_t)width * (size_t)height * 3u * (wide ? 2u : 1u);
    if (raster_size < needed)
        return fail(error, SUBC_ERR_BOUNDS, "unpack_p6: raster shorter than width*height*3 samples");
    for (i = 0; i < 3; ++i)
        if (!picture->plane[i].data)
            return fail(error, SUBC_ERR_ARGUMENT, "unpack_p6: null output plane");

    cursor = raster;
    for (i = 0; i < height; i++)
    {
        for (j = 0; j < width; j++)
        {
            int cpnt;
            for (cpnt = 0; cpnt < 3; ++cpnt)
            {
                int g = (unsigned char)*cursor++;
                if (wide)
                    g = (g << 8) + (unsigned char)*cursor++;
                plane_set(&picture->plane[cpnt], i, j, g);
            }
        }
    }
    picture->color = SUBC_COLOR_RGB;
    picture->chroma = SUBC_CHROMA_444;
    picture->w = width;
    picture->h = height;
    if (maxval <= 255)
        picture->bits = 8;
    else if (maxval <= 1023)
        picture->bits = 10;
    else if (maxval <= 4095)
        picture->bits = 12;
    else if (maxval <= 16383)
        picture->bits = 14;
    else
        picture->bits = 16;
    return SUBC_OK;
}

/* Inverse of subc_frame_pack_planar() (frame_output.c); see the header
 * note on the reference yuv_read defect. */
subc_status_t subc_frame_unpack_planar(const uint8_t *raster, size_t raster_size,
                                       int width, int height, int bits,
                                       subc_pic_view_t *picture,
                                       subc_error_t *error)
{
    int i, j;
    int mode16bit;
    size_t needed;
    const uint8_t *cursor;

    if (!raster || !picture)
        return fail(error, SUBC_ERR_ARGUMENT, "unpack_planar: null argument");
    if ((width & 1) || (height & 1))
        return fail(error, SUBC_ERR_INVALID_CONFIG, "unpack_planar: odd raster dimensions");
    for (i = 0; i < 3; ++i)
        if (!picture->plane[i].data)
            return fail(error, SUBC_ERR_ARGUMENT, "unpack_planar: null output plane");
    mode16bit = (bits > 8);
    {
        subc_status_t status = subc_frame_planar_size(width, height, bits, &needed, error);
        if (status != SUBC_OK)
            return status;
    }
    if (raster_size < needed)
        return fail(error, SUBC_ERR_BOUNDS, "unpack_planar: raster shorter than the planar layout");

    cursor = raster;
    for (i = 0; i < height; ++i)
        for (j = 0; j < width; ++j)
        {
            int v = *cursor++;
            if (mode16bit)
                v |= (*cursor++) << 8;
            plane_set(&picture->plane[0], i, j, v);
        }
    for (i = 0; i < height / 2; ++i)
        for (j = 0; j < width / 2; ++j)
        {
            int v = *cursor++;
            if (mode16bit)
                v |= (*cursor++) << 8;
            plane_set(&picture->plane[1], i, j, v);
        }
    for (i = 0; i < height / 2; ++i)
        for (j = 0; j < width / 2; ++j)
        {
            int v = *cursor++;
            if (mode16bit)
                v |= (*cursor++) << 8;
            plane_set(&picture->plane[2], i, j, v);
        }
    picture->w = width;
    picture->h = height;
    picture->bits = bits;
    picture->color = SUBC_COLOR_YUV_HD;
    picture->chroma = SUBC_CHROMA_420;
    return SUBC_OK;
}
