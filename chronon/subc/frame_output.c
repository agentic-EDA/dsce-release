/* Explicit reviewed sub-C: subc/frame_output.c; copied without body rewriting. */
/*
 * DSCE v2 module sub-C: frame output packing and DSCF/VBR framing.
 * See frame_output.h for the provenance table.
 */
#include "frame_output.h"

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

static int32_t plane_get(const subc_plane_t *plane, int row, int col)
{
    return plane->data[(ptrdiff_t)row * plane->stride + col];
}

/* Reference yuv_write filetype 0 data movement, utl.c:1479-1515. */
subc_status_t subc_frame_pack_planar(const subc_pic_view_t *picture,
                                     uint8_t *raster, size_t raster_capacity,
                                     size_t *raster_size, subc_error_t *error)
{
    int i, j;
    int mode16bit;
    size_t needed;
    uint8_t *cursor;

    if (!picture || !raster || !raster_size)
        return fail(error, SUBC_ERR_ARGUMENT, "pack_planar: null argument");
    if ((picture->w & 1) || (picture->h & 1))
        return fail(error, SUBC_ERR_INVALID_CONFIG, "pack_planar: odd raster dimensions");
    for (i = 0; i < 3; ++i)
        if (!picture->plane[i].data)
            return fail(error, SUBC_ERR_ARGUMENT, "pack_planar: null input plane");
    mode16bit = (picture->bits > 8);
    {
        subc_status_t status = subc_frame_planar_size(picture->w, picture->h, picture->bits,
                                                      &needed, error);
        if (status != SUBC_OK)
            return status;
    }
    if (raster_capacity < needed)
        return fail(error, SUBC_ERR_BOUNDS, "pack_planar: raster capacity too small");

    cursor = raster;
    for (i = 0; i < picture->h; ++i)
        for (j = 0; j < picture->w; ++j)
        {
            int32_t v = plane_get(&picture->plane[0], i, j);
            if (mode16bit)
            {
                *cursor++ = (uint8_t)(v & 0xff);
                *cursor++ = (uint8_t)(v >> 8);
            }
            else
                *cursor++ = (uint8_t)v;
        }
    for (i = 0; i < picture->h / 2; ++i)
        for (j = 0; j < picture->w / 2; ++j)
        {
            int32_t v = plane_get(&picture->plane[1], i, j);
            if (mode16bit)
            {
                *cursor++ = (uint8_t)(v & 0xff);
                *cursor++ = (uint8_t)(v >> 8);
            }
            else
                *cursor++ = (uint8_t)v;
        }
    for (i = 0; i < picture->h / 2; ++i)
        for (j = 0; j < picture->w / 2; ++j)
        {
            int32_t v = plane_get(&picture->plane[2], i, j);
            if (mode16bit)
            {
                *cursor++ = (uint8_t)(v & 0xff);
                *cursor++ = (uint8_t)(v >> 8);
            }
            else
                *cursor++ = (uint8_t)v;
        }
    *raster_size = needed;
    return SUBC_OK;
}

/* Reference DSCF header write, codec_main.c:1674-1677. */
subc_status_t subc_frame_write_dscf_header(uint8_t out[SUBC_DSCF_HEADER_SIZE],
                                           const uint8_t pps[SUBC_PPS_SIZE],
                                           subc_error_t *error)
{
    if (!out || !pps)
        return fail(error, SUBC_ERR_ARGUMENT, "write_dscf_header: null argument");
    out[0] = 'D';
    out[1] = 'S';
    out[2] = 'C';
    out[3] = 'F';
    memcpy(out + 4, pps, SUBC_PPS_SIZE);
    return SUBC_OK;
}

/* Reference DSCF header read, codec_main.c:1498-1502. */
subc_status_t subc_frame_parse_dscf_header(const uint8_t *header, size_t header_size,
                                           uint8_t pps[SUBC_PPS_SIZE],
                                           subc_error_t *error)
{
    if (!header || !pps)
        return fail(error, SUBC_ERR_ARGUMENT, "parse_dscf_header: null argument");
    if (header_size < SUBC_DSCF_HEADER_SIZE)
        return fail(error, SUBC_ERR_BOUNDS, "parse_dscf_header: buffer smaller than the header");
    if (header[0] != 'D' || header[1] != 'S' || header[2] != 'C' || header[3] != 'F')
        return fail(error, SUBC_ERR_PARSE, "DSC file read error, invalid magic number");
    memcpy(pps, header + 4, SUBC_PPS_SIZE);
    return SUBC_OK;
}

/* Reference write_dsc_data(), codec_main.c:521-547. */
subc_status_t subc_frame_mux_chunks(const subc_frame_mux_request_t *request,
                                    subc_frame_mux_response_t *response,
                                    subc_error_t *error)
{
    int slice_x, slice_y;
    int *current_idx;
    int stack_idx[64];
    uint8_t *cursor;
    size_t remaining;

    if (!request || !response || !response->stream)
        return fail(error, SUBC_ERR_ARGUMENT, "mux_chunks: null argument");
    if (request->slices_per_line < 1 || request->slice_height < 1 || request->chunk_size < 0)
        return fail(error, SUBC_ERR_RANGE, "mux_chunks: bad geometry");
    if (!request->slice_buffers)
        return fail(error, SUBC_ERR_ARGUMENT, "mux_chunks: null slice_buffers");
    if (request->vbr_enable && !request->chunk_sizes)
        return fail(error, SUBC_ERR_ARGUMENT, "mux_chunks: VBR requires chunk_sizes");

    /* The reference mallocs current_idx (codec_main.c:527); a fixed caller
     * free scratch keeps this module allocation-free for realistic column
     * counts and falls back to an explicit error beyond that. */
    if (request->slices_per_line > (int)(sizeof(stack_idx) / sizeof(stack_idx[0])))
        return fail(error, SUBC_ERR_UNSUPPORTED, "mux_chunks: more than 64 slice columns");
    current_idx = stack_idx;
    for (slice_x = 0; slice_x < request->slices_per_line; ++slice_x)
    {
        current_idx[slice_x] = 0;
        if (!request->slice_buffers[slice_x])
            return fail(error, SUBC_ERR_ARGUMENT, "mux_chunks: null slice buffer");
        if (request->vbr_enable && !request->chunk_sizes[slice_x])
            return fail(error, SUBC_ERR_ARGUMENT, "mux_chunks: null chunk size row");
    }

    cursor = response->stream;
    remaining = response->stream_capacity;
    for (slice_y = 0; slice_y < request->slice_height; ++slice_y)
    {
        for (slice_x = 0; slice_x < request->slices_per_line; ++slice_x)
        {
            int nbytes = request->chunk_size;
            int i;
            if (request->vbr_enable)
            {
                nbytes = request->chunk_sizes[slice_x][slice_y];
                if (nbytes < 0 || nbytes > 65535)
                    return fail(error, SUBC_ERR_RANGE, "mux_chunks: VBR chunk size out of range");
                if (remaining < 2)
                    return fail(error, SUBC_ERR_BOUNDS, "mux_chunks: stream capacity too small");
                *cursor++ = (uint8_t)((nbytes >> 8) & 0xff);
                *cursor++ = (uint8_t)(nbytes & 0xff);
                remaining -= 2;
            }
            if (remaining < (size_t)nbytes)
                return fail(error, SUBC_ERR_BOUNDS, "mux_chunks: stream capacity too small");
            for (i = 0; i < nbytes; ++i)
                *cursor++ = request->slice_buffers[slice_x][current_idx[slice_x] + i];
            remaining -= (size_t)nbytes;
            current_idx[slice_x] += nbytes;
        }
    }
    response->bytes_written = (size_t)(cursor - response->stream);
    return SUBC_OK;
}

/* Reference read_dsc_data(), codec_main.c:568-596. */
subc_status_t subc_frame_demux_chunks(const subc_frame_demux_request_t *request,
                                      subc_frame_demux_response_t *response,
                                      subc_error_t *error)
{
    int slice_x, slice_y;
    int *current_idx;
    int stack_idx[64];
    const uint8_t *cursor;
    size_t remaining;

    if (!request || !response || !request->stream || !response->slice_buffers)
        return fail(error, SUBC_ERR_ARGUMENT, "demux_chunks: null argument");
    if (request->slices_per_line < 1 || request->slice_height < 1 || request->chunk_size < 0)
        return fail(error, SUBC_ERR_RANGE, "demux_chunks: bad geometry");
    if (request->slices_per_line > (int)(sizeof(stack_idx) / sizeof(stack_idx[0])))
        return fail(error, SUBC_ERR_UNSUPPORTED, "demux_chunks: more than 64 slice columns");
    current_idx = stack_idx;
    for (slice_x = 0; slice_x < request->slices_per_line; ++slice_x)
    {
        current_idx[slice_x] = 0;
        if (!response->slice_buffers[slice_x])
            return fail(error, SUBC_ERR_ARGUMENT, "demux_chunks: null slice buffer");
    }

    cursor = request->stream;
    remaining = request->stream_size;
    for (slice_y = 0; slice_y < request->slice_height; ++slice_y)
    {
        for (slice_x = 0; slice_x < request->slices_per_line; ++slice_x)
        {
            int nbytes = request->chunk_size;
            int i;
            if (request->vbr_enable)
            {
                if (remaining < 2)
                    return fail(error, SUBC_ERR_BOUNDS, "demux_chunks: truncated VBR chunk header");
                nbytes = 0;
                for (i = 0; i < 2; ++i)
                    nbytes = (nbytes << 8) | (*cursor++ & 0xff);
                remaining -= 2;
            }
            if (remaining < (size_t)nbytes)
                return fail(error, SUBC_ERR_BOUNDS, "demux_chunks: truncated chunk payload");
            if ((size_t)current_idx[slice_x] + (size_t)nbytes > response->slice_buffer_capacity)
                return fail(error, SUBC_ERR_BOUNDS, "demux_chunks: slice buffer capacity too small");
            for (i = 0; i < nbytes; ++i)
                response->slice_buffers[slice_x][i + current_idx[slice_x]] = *cursor++;
            remaining -= (size_t)nbytes;
            if (response->chunk_sizes)
                response->chunk_sizes[slice_x][slice_y] = nbytes;
            current_idx[slice_x] += nbytes;
        }
    }
    response->bytes_consumed = (size_t)(cursor - request->stream);
    return SUBC_OK;
}
