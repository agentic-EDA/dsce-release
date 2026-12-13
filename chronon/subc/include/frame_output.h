/*
 * DSCE v2 module sub-C: frame output packing and DSCF/VBR framing.
 *
 * Planar raster packing, DSCF header and the frame-level chunk
 * multiplex/demultiplex with the reference y/x ordering.  C11, no FILE*;
 * the caller owns all buffers and streams.
 *
 * Provenance (reference = reproduction_inputs/reference_model/source;
 * functional_c/support holds byte-identical copies of the support files):
 *   - planar 4:2:0 pack       utl.c:1450-1518 (yuv_write filetype 0;
 *                             little-endian 16-bit when bits>8)
 *   - DSCF header             codec_main.c:1674-1677 ('D','S','C','F' + PPS)
 *   - DSCF header parse       codec_main.c:1498-1502
 *   - frame chunk multiplex   codec_main.c:521-547 (write_dsc_data): chunk
 *                             rows are emitted y-major, and within each row
 *                             x-major across slice columns; VBR chunks get
 *                             a 2-byte big-endian size prefix
 *   - frame chunk demultiplex codec_main.c:568-596 (read_dsc_data)
 */
#ifndef DSCE_V2_SUBC_FRAME_OUTPUT_H
#define DSCE_V2_SUBC_FRAME_OUTPUT_H

#include "frame_io.h"

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_DSCF_HEADER_SIZE (4 + SUBC_PPS_SIZE)

/*
 * Pack a picture into the planar 4:2:0 raster layout written by the
 * reference yuv_write() filetype 0 (utl.c:1479-1515): full-resolution
 * plane 0 rows, then height/2 rows of plane 1 at width/2, then height/2
 * rows of plane 2 at width/2; samples are 8-bit, or little-endian 16-bit
 * when picture->bits > 8.  This matches the reference for YUV 4:2:0
 * pictures and reproduces its (4:2:0-shaped) output for the 4:4:4 and
 * 4:2:2 reconstruction pictures, which is what .out.yuv contains.
 */
subc_status_t subc_frame_pack_planar(const subc_pic_view_t *picture,
                                     uint8_t *raster, size_t raster_capacity,
                                     size_t *raster_size, subc_error_t *error);

/* Reference DSCF header, codec_main.c:1674-1677: magic + 128-byte PPS. */
subc_status_t subc_frame_write_dscf_header(uint8_t out[SUBC_DSCF_HEADER_SIZE],
                                           const uint8_t pps[SUBC_PPS_SIZE],
                                           subc_error_t *error);

/* Validate a DSCF header and copy out the PPS (codec_main.c:1498-1502). */
subc_status_t subc_frame_parse_dscf_header(const uint8_t *header, size_t header_size,
                                           uint8_t pps[SUBC_PPS_SIZE],
                                           subc_error_t *error);

typedef struct subc_frame_mux_request_s {
    int slices_per_line;      /* slice columns */
    int slice_height;         /* chunk rows per slice column */
    int chunk_size;           /* CBR bytes per chunk */
    int vbr_enable;
    /* Per slice column: chunk_size*slice_height compressed bytes
     * (reference bit_buffer[slice_x]). */
    const uint8_t *const *slice_buffers;
    /* Per slice column: slice_height chunk sizes (reference
     * chunk_sizes[slice_x][slice_y]); required when vbr_enable. */
    const int *const *chunk_sizes;
} subc_frame_mux_request_t;

typedef struct subc_frame_mux_response_s {
    uint8_t *stream;          /* caller buffer for the multiplexed payload */
    size_t stream_capacity;
    size_t bytes_written;
} subc_frame_mux_response_t;

/*
 * Reference write_dsc_data(), codec_main.c:521-547.  Chunk (column x, row
 * y) of every slice is emitted with y outer and x inner, so dual/multiple
 * slice columns stay x-ordered within each chunk row (y/x ordering).
 * CBR mode writes chunk_size bytes per chunk; VBR mode prefixes each chunk
 * with its size as 2 big-endian bytes and writes that many bytes.
 */
subc_status_t subc_frame_mux_chunks(const subc_frame_mux_request_t *request,
                                    subc_frame_mux_response_t *response,
                                    subc_error_t *error);

typedef struct subc_frame_demux_request_s {
    int slices_per_line;
    int slice_height;
    int chunk_size;
    int vbr_enable;
    const uint8_t *stream;
    size_t stream_size;
} subc_frame_demux_request_t;

typedef struct subc_frame_demux_response_s {
    /* Per slice column: buffer of chunk_size*slice_height bytes (CBR) or at
     * least the summed VBR chunk sizes. */
    uint8_t *const *slice_buffers;
    size_t slice_buffer_capacity;
    /* Optional per column chunk sizes (slice_height entries each). */
    int **chunk_sizes;
    size_t bytes_consumed;
} subc_frame_demux_response_t;

/* Reference read_dsc_data(), codec_main.c:568-596. */
subc_status_t subc_frame_demux_chunks(const subc_frame_demux_request_t *request,
                                      subc_frame_demux_response_t *response,
                                      subc_error_t *error);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_FRAME_OUTPUT_H */
