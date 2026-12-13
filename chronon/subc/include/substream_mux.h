/* DSCE v2 sub-C module: substream mux (encoder balance FIFOs, SE size FIFOs,
 * funnel shifters and post-mux bitstream).
 *
 * Standalone C11 module derived from the frozen VESA DSC 1.63 reference
 * (functional_c/support/multiplex.c AddBits/WriteEntryToBitstream/
 * ProcessGroupEnc, support/fifo.c bit FIFOs and support/dsc_utils.c putbits).
 *
 * Contract:
 *   - pure per-group operations; there is NO whole-frame entry point.  The
 *     caller drives group_begin/add_bits/group_end per coded group and may
 *     drain the remaining SE sizes at slice end with the
 *     subc_mux_se_size_pending()/subc_mux_process_group() pair;
 *   - all memory is caller-provided (subc_mux_buffers_t); the module never
 *     allocates and never frees;
 *   - the module owns only its FIFOs and the post-mux bit count; entropy
 *     coded bits arrive as add_bits calls, chunk/RC state is elsewhere;
 *   - reference fatal conditions (FIFO overflow/underflow) are sticky error
 *     codes instead of exit(1); the "SE Size FIFO too small" and
 *     "shifter underflow" printfs of the reference are counted events and
 *     the operation continues, matching the reference control flow.
 *
 * Not implemented (LIMITED):
 *   - decoder funnel-shifter fill from an input bitstream (the
 *     isEncoder == 0 branch of ProcessGroupEnc / ProcessGroupDec / GetBits);
 *     this module is the encoder-side mux only.
 */
#ifndef SUBC_SUBSTREAM_MUX_H
#define SUBC_SUBSTREAM_MUX_H

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_MUX_MAX_SSPS 4

#define SUBC_MUX_OK 0
#define SUBC_MUX_ERR_ARG (-1)
#define SUBC_MUX_ERR_CAPACITY (-2)   /* caller buffer too small */
#define SUBC_MUX_ERR_OVERFLOW (-3)   /* FIFO or post-mux buffer overflow */
#define SUBC_MUX_ERR_UNDERFLOW (-4)  /* FIFO read past fullness */
#define SUBC_MUX_ERR_STATE (-5)      /* group_end without group_begin etc. */

typedef struct {
    unsigned char *data; /* caller memory */
    int size;            /* capacity in bits */
    int fullness;
    int read_ptr;
    int write_ptr;
    int max_fullness;
} subc_mux_fifo_t;

typedef struct {
    int num_ssps;          /* 3, or 4 for native 4:2:2 */
    int mux_word_size;     /* mux word size in bits (48/64; 0 = non-SSM) */
    int max_se_size[SUBC_MUX_MAX_SSPS]; /* per-SSP max syntax element size */
    int max_se_size_macro; /* 4*bits_per_component + 4 (reference MAX_SE_SIZE) */
} subc_mux_config_t;

typedef struct {
    unsigned char *shifter[SUBC_MUX_MAX_SSPS];
    unsigned char *balance[SUBC_MUX_MAX_SSPS];
    unsigned char *se_size[SUBC_MUX_MAX_SSPS];
    int shifter_bytes;   /* per FIFO, same for all SSPs */
    int balance_bytes;
    int se_size_bytes;
    unsigned char *postmux;
    int postmux_bytes;
} subc_mux_buffers_t;

typedef struct {
    subc_mux_config_t config;
    subc_mux_fifo_t shifter[SUBC_MUX_MAX_SSPS];
    subc_mux_fifo_t balance[SUBC_MUX_MAX_SSPS];
    subc_mux_fifo_t se_size[SUBC_MUX_MAX_SSPS];
    unsigned char *postmux;
    int postmux_bytes;
    int postmux_numbits;
    int group_open;                            /* begin/end pairing */
    int start_fullness[SUBC_MUX_MAX_SSPS];     /* group_begin snapshot */
    int error;                                 /* sticky SUBC_MUX_ERR_* */
    int se_size_warnings;   /* reference "SE Size FIFO too small" printfs */
    int shifter_underflows; /* reference "Error: shifter underflow" printfs */
} subc_mux_t;

/* Buffer sizes required for a configuration (InitializeDSCState formulas). */
void subc_mux_required_buffer_bytes(const subc_mux_config_t *config,
                                    int *shifter_bytes, int *balance_bytes,
                                    int *se_size_bytes);

/* Initialize from caller memory; validates capacities.  Returns
 * SUBC_MUX_OK or SUBC_MUX_ERR_ARG/SUBC_MUX_ERR_CAPACITY. */
int subc_mux_init(subc_mux_t *mux, const subc_mux_config_t *config,
                  const subc_mux_buffers_t *buffers);

/* Initial reset: clears all FIFOs and the post-mux bit count, keeps the
 * caller memory and configuration. */
void subc_mux_reset(subc_mux_t *mux);

/* Append coded bits to one encoder balance FIFO (reference AddBits). */
int subc_mux_add_bits(subc_mux_t *mux, int ssp, unsigned value, int nbits);

/* Group framing: begin snapshots per-SSP fullness; end writes the SE size
 * FIFO entries (fullness delta, 8 bits) and runs one ProcessGroupEnc step
 * when group_index > mux_word_size + max_se_size_macro - 3 (the reference
 * VLCGroup trigger). */
int subc_mux_group_begin(subc_mux_t *mux);
int subc_mux_group_end(subc_mux_t *mux, int group_index);

/* One ProcessGroupEnc step (encoder path): feed each shifter one mux word
 * when below max_se_size, then remove one SE per the SE size FIFO. */
int subc_mux_process_group(subc_mux_t *mux);

/* Non-zero while the slice-end drain (reference "while
 * (seSizeFifo[0].fullness > 0) ProcessGroupEnc(...)") has work left.  The
 * caller loops subc_mux_process_group() until this returns 0; there is no
 * frame-level entry point in this module. */
int subc_mux_se_size_pending(const subc_mux_t *mux);

/* Non-substream drain (reference WriteEntryToBitstream): pop one SE per SSP
 * from the SE size FIFO and copy it from the balance FIFO to post-mux. */
int subc_mux_write_entry(subc_mux_t *mux);

/* Observation (read-only). */
int subc_mux_balance_fullness(const subc_mux_t *mux, int ssp);
int subc_mux_shifter_fullness(const subc_mux_t *mux, int ssp);
int subc_mux_se_size_fullness(const subc_mux_t *mux, int ssp);
int subc_mux_balance_max_fullness(const subc_mux_t *mux, int ssp);
int subc_mux_postmux_numbits(const subc_mux_t *mux);
const unsigned char *subc_mux_postmux_data(const subc_mux_t *mux);
int subc_mux_error(const subc_mux_t *mux);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_SUBSTREAM_MUX_H */
