/* Explicit reviewed sub-C: subc/slice_output.c; copied without body rewriting. */
/*
 * DSCE v2 module sub-C: slice-level reconstruction and chunk metadata.
 * See slice_output.h for the provenance table.
 */
#include "slice_output.h"

#include <stdio.h>

#define SUBC_MIN(X, Y) ((X) < (Y) ? (X) : (Y))
#define SUBC_MAX(X, Y) ((X) > (Y) ? (X) : (Y))

static subc_status_t fail(subc_error_t *error, subc_status_t code, const char *message)
{
    if (error) {
        error->code = code;
        snprintf(error->message, SUBC_MESSAGE_SIZE, "%s", message);
    }
    return code;
}

static void plane_put(subc_plane_t *plane, int row, int col, int32_t value)
{
    plane->data[(ptrdiff_t)row * plane->stride + col] = value;
}

/* Reference end-of-line reconstruction write-out, dsc_codec.c:2845-2900. */
subc_status_t subc_slice_write_recon_line(const subc_slice_recon_request_t *request,
                                          subc_slice_recon_response_t *response,
                                          subc_error_t *error)
{
    const subc_slice_output_cfg_t *cfg;
    subc_pic_view_t *op;
    int mod_hpos, op_x, op_y;
    int cpnt;

    if (!request || !response || !request->cfg || !request->curr_line || !response->output)
        return fail(error, SUBC_ERR_ARGUMENT, "write_recon_line: null argument");
    cfg = request->cfg;
    op = response->output;
    if (cfg->num_components < 1 || cfg->num_components > SUBC_NUM_COMPONENTS)
        return fail(error, SUBC_ERR_ARGUMENT, "write_recon_line: bad component count");
    if (request->vpos < 0)
        return fail(error, SUBC_ERR_BOUNDS, "write_recon_line: negative vpos");
    for (cpnt = 0; cpnt < cfg->num_components; ++cpnt)
        if (!request->curr_line[cpnt])
            return fail(error, SUBC_ERR_ARGUMENT, "write_recon_line: null curr_line");
    for (cpnt = 0; cpnt < 3; ++cpnt)
        if (!op->plane[cpnt].data)
            return fail(error, SUBC_ERR_ARGUMENT, "write_recon_line: null output plane");

    for (mod_hpos = 0; mod_hpos < cfg->slice_width; ++mod_hpos)
    {
        for (cpnt = 0; cpnt < cfg->num_components; ++cpnt)
        {
            int w;
            op_x = cfg->xstart + mod_hpos;
            w = op->w;
            if (cfg->native_422)
            {
                op_x = (cfg->xstart >> 1) + mod_hpos;
                w = op->w >> 1;
            }
            else if (cfg->native_420)
                op_x = (cfg->xstart >> 1) + mod_hpos;
            op_y = (request->vpos + cfg->ystart);
            if ((op_y < op->h) && (op_x < w))
            {
                int32_t sample = request->curr_line[cpnt][SUBC_PADDING_LEFT + mod_hpos];
                if (cfg->native_422)
                {
                    switch (cpnt)
                    {
                    case 0: plane_put(&op->plane[0], op_y, op_x * 2, sample); break;
                    case 1: plane_put(&op->plane[1], op_y, op_x, sample); break;
                    case 2: plane_put(&op->plane[2], op_y, op_x, sample); break;
                    case 3: plane_put(&op->plane[0], op_y, op_x * 2 + 1, sample); break;
                    }
                } else {
                    switch (cpnt)
                    {
                    case 0: plane_put(&op->plane[0], op_y, op_x, sample); break;
                    case 1: plane_put(&op->plane[1], op_y, op_x, sample); break;
                    case 2: plane_put(&op->plane[2], op_y, op_x, sample); break;
                    }
                }
            }
        }
    }
    return SUBC_OK;
}

/* Reference VBR last-chunk computation, dsc_codec.c:2970-2973. */
subc_status_t subc_slice_finalize_vbr_chunk_sizes(int *chunk_sizes, int slice_height,
                                                  int chunk_count, int post_mux_num_bits,
                                                  subc_error_t *error)
{
    int i;
    int accum_bytes = 0;

    if (!chunk_sizes)
        return fail(error, SUBC_ERR_ARGUMENT, "finalize_vbr_chunks: null chunk_sizes");
    if (slice_height < 1)
        return fail(error, SUBC_ERR_RANGE, "finalize_vbr_chunks: slice_height must be positive");
    if (chunk_count != slice_height - 1)
        return fail(error, SUBC_ERR_UNSUPPORTED,
                    "finalize_vbr_chunks: stuffing of missing VBR chunks is not part of this module");
    if (chunk_count > slice_height - 1)
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "Chunk count was greater than the number of slice lines.");

    for (i = 0; i < slice_height - 1; ++i)
        accum_bytes += chunk_sizes[i];

    chunk_sizes[chunk_count] = SUBC_MAX(0, post_mux_num_bits / 8 - accum_bytes);
    return SUBC_OK;
}
