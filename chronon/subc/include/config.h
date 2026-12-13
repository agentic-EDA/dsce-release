/*
 * DSCE v2 module sub-C: configuration, validation, PPS and RC configuration.
 *
 * C11, no FILE*, no writable globals, no exit().  All inputs arrive through
 * explicit cfg/request structures and all outputs through response structures
 * owned by the caller.  Diagnostics are returned as status codes plus an
 * optional message; the reference model's UErr()/exit() paths map to error
 * returns and its printf() warnings map to the warning list.
 *
 * Provenance (reference = reproduction_inputs/reference_model/source;
 * functional_c/support holds byte-identical copies of the support
 * files, while dsc_codec.c line numbers refer to the reference source
 * whose reviewed split lives in functional_c/group_p01..p05.c):
 *   - populate_pps            codec_main.c:1047-1260
 *   - compute_rc_parameters   codec_main.c:661-802
 *   - compute_offset          codec_main.c:616-641
 *   - generate_rc_parameters  codec_main.c:904-1031
 *   - check_qp_for_overflow   codec_main.c:860-892
 *   - Qp2Qlevel               codec_main.c:816-844
 *   - set_defaults (subset)   codec_main.c:222-300
 *   - write_pps               dsc_utils.c:514-595
 *   - parse_pps               dsc_utils.c:404-499
 *   - putbits/getbits         dsc_utils.c:81-138
 *   - qlevel_* tables         dsc_codec.c:87-96
 *   - minqp/maxqp QP tables   rc_tables.h:50-373 (8/10/12 bpc only, as in the
 *                             reference; 14/16 bpc auto RC parameters are not
 *                             defined by the reference and return
 *                             SUBC_ERR_UNSUPPORTED here instead of the
 *                             reference's out-of-bounds read)
 *   - dsc_cfg_t layout        dsc_types.h:93-143
 */
#ifndef DSCE_V2_SUBC_CONFIG_H
#define DSCE_V2_SUBC_CONFIG_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_NUM_BUF_RANGES     15
#define SUBC_NUM_COMPONENTS     4
#define SUBC_PPS_SIZE           128
#define SUBC_PADDING_LEFT       5   /* reference PADDING_LEFT,  dsc_types.h:70 */
#define SUBC_PADDING_RIGHT      10  /* reference PADDING_RIGHT, dsc_types.h:71 */
#define SUBC_OFFSET_FRACTIONAL_BITS 11 /* reference OFFSET_FRACTIONAL_BITS, dsc_types.h:65 */
#define SUBC_MESSAGE_SIZE       192
#define SUBC_MAX_WARNINGS       16

typedef enum subc_status_e {
    SUBC_OK = 0,
    SUBC_ERR_ARGUMENT,        /* null pointer, bad size, bad enum */
    SUBC_ERR_RANGE,           /* a RANGE_CHECK() equivalent failed */
    SUBC_ERR_INVALID_CONFIG,  /* reference UErr() equivalent */
    SUBC_ERR_UNSUPPORTED,     /* behaviour the reference does not define */
    SUBC_ERR_BOUNDS,          /* output buffer or coordinate out of bounds */
    SUBC_ERR_PARSE            /* malformed PPS / external data */
} subc_status_t;

typedef struct subc_error_s {
    subc_status_t code;
    char message[SUBC_MESSAGE_SIZE];
} subc_error_t;

/* Mirrors the reference dsc_cfg_t (dsc_types.h:93-143) field by field. */
typedef struct subc_dsc_cfg_s {
    int linebuf_depth;
    int rcb_bits;
    int bits_per_component;
    int convert_rgb;
    int slice_width;
    int slice_height;
    int simple_422;
    int native_422;
    int native_420;
    int pic_width;
    int pic_height;
    int rc_tgt_offset_hi;
    int rc_tgt_offset_lo;
    int bits_per_pixel;          /* bits/pixel target << 4 */
    int rc_edge_factor;
    int rc_quant_incr_limit1;
    int rc_quant_incr_limit0;
    int initial_xmit_delay;
    int initial_dec_delay;
    int block_pred_enable;
    int first_line_bpg_ofs;
    int second_line_bpg_ofs;
    int initial_offset;
    int xstart;
    int ystart;
    int rc_buf_thresh[SUBC_NUM_BUF_RANGES - 1];
    struct { int range_min_qp; int range_max_qp; int range_bpg_offset; }
        rc_range_parameters[SUBC_NUM_BUF_RANGES];
    int rc_model_size;
    int flatness_min_qp;
    int flatness_max_qp;
    int flatness_det_thresh;
    int flatness_mod;
    int initial_scale_value;
    int scale_decrement_interval;
    int scale_increment_interval;
    int nfl_bpg_offset;
    int nsl_bpg_offset;
    int slice_bpg_offset;
    int final_offset;
    int vbr_enable;
    int mux_word_size;
    int chunk_size;
    int pps_identifier;
    int very_flat_qp;
    int somewhat_flat_qp_delta;
    int somewhat_flat_qp_thresh;
    int second_line_ofs_adj;
    int dsc_version_minor;
    int full_ich_err_precision;
} subc_dsc_cfg_t;

/*
 * Explicit replacement for the reference codec_main.c command-line globals
 * (codec_main.c:80-132) that populate_pps() and the RC generators read.
 * bits_per_pixel stays a float so that the reference's float arithmetic
 * (e.g. codec_main.c:701, :1106) is reproduced bit-exactly.
 */
typedef struct subc_config_input_s {
    int rc_model_size;
    float bits_per_pixel;
    int bits_per_component;
    int enable_422;
    int simple_422;
    int native_422;
    int native_420;
    int bp_enable;
    int line_buffer_bpc;
    int initial_delay;
    int slice_width;             /* 0 = use pic_width  */
    int slice_height;            /* 0 = auto detect    */
    int first_line_bpg_ofs;      /* <0 = auto generate */
    int second_line_bpg_ofs;     /* <0 = auto generate */
    int second_line_ofs_adj;
    int initial_fullness_ofs;
    int use_yuv_input;
    int bit_depth_conv_rounding;
    int rc_offset[SUBC_NUM_BUF_RANGES];
    int rc_min_qp[SUBC_NUM_BUF_RANGES];
    int rc_max_qp[SUBC_NUM_BUF_RANGES];
    int rc_buf_thresh[SUBC_NUM_BUF_RANGES - 1];
    int tgt_offset_hi;
    int tgt_offset_lo;
    int rc_edge_factor;
    int quant_incr_limit0;
    int quant_incr_limit1;
    int flatness_min_qp;
    int flatness_max_qp;
    int flatness_det_thresh;
    int enable_vbr;
    int full_ich_err_precision;
    int pic_width;
    int pic_height;
    int dsc_version_minor;
    int auto_slice_height_algorithm;
    int generate_rc_parameters;
} subc_config_input_t;

/* Response of subc_populate_pps(); all storage owned by the caller. */
typedef struct subc_pps_result_s {
    subc_dsc_cfg_t cfg;          /* fully populated PPS/state configuration */
    int slice_width;             /* resolved slice width  (reference *slicew) */
    int slice_height;            /* resolved slice height (reference *sliceh) */
    int warning_count;           /* reference printf("WARNING...") equivalents */
    char warnings[SUBC_MAX_WARNINGS][SUBC_MESSAGE_SIZE];
} subc_pps_result_t;

/* Reference set_defaults() (codec_main.c:222-300), configuration subset. */
void subc_config_set_defaults(subc_config_input_t *input);

/*
 * Reference populate_pps() (codec_main.c:1047-1260) including
 * compute_rc_parameters(), generate_rc_parameters(), compute_offset() and
 * check_qp_for_overflow().  Returns SUBC_OK or an error; warnings that the
 * reference only prints are collected in result->warnings.
 */
subc_status_t subc_populate_pps(const subc_config_input_t *input,
                                subc_pps_result_t *result,
                                subc_error_t *error);

/* Reference write_pps() (dsc_utils.c:514-595); buf must hold SUBC_PPS_SIZE. */
subc_status_t subc_write_pps(uint8_t buf[SUBC_PPS_SIZE],
                             const subc_dsc_cfg_t *cfg,
                             subc_error_t *error);

/* Reference parse_pps() (dsc_utils.c:404-499). */
subc_status_t subc_parse_pps(const uint8_t buf[SUBC_PPS_SIZE],
                             subc_dsc_cfg_t *cfg,
                             subc_error_t *error);

/* Reference Qp2Qlevel() (codec_main.c:816-844). qp must be 0..31. */
subc_status_t subc_qp_to_qlevel(const subc_dsc_cfg_t *cfg, int qp, int cpnt,
                                int *qlevel, subc_error_t *error);

/* Reference compute_offset() (codec_main.c:616-641); the reference globals
 * firstLineBpgOfs/secondLineBpgOfs/initialDelay/bitsPerPixel/native420 are
 * passed explicitly. */
int subc_compute_offset(const subc_dsc_cfg_t *cfg, int pixels_per_group,
                        int groups_per_line, int grpcnt,
                        int first_line_bpg_ofs, int second_line_bpg_ofs,
                        int initial_delay, float bits_per_pixel);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_CONFIG_H */
