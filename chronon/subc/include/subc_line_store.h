/* DSCE v2 core sub-C: line store (subc_line_store).
 *
 * Unique-writer line storage for curr/prev reconstructed lines, ported from
 * the functional C line-buffer behaviour:
 *   - curr/prev line arrays with left/right padding (PADDING_LEFT=5,
 *     PADDING_RIGHT=10, capacity 4111 = 4096 + 5 + 10, from
 *     functional_c/support/dsc_types.h:70-71 and the line_store contract),
 *   - line-end commit that applies SampToLineBuf
 *     (functional_c/group_p05.c:95-108) to every current-line sample and
 *     writes the previous-line planes, including the native 4:2:0 chroma
 *     destination alternation prev[cpnt + (vpos & 1)]
 *     (functional_c/group_p05.c:543-553 inside DSC_Algorithm).
 *
 * State is owned by the caller-provided subc_line_store_t instance (single
 * writer: only subc_line_store_write_curr and subc_line_store_commit_line
 * mutate it). Reads are addressed reads whose data reflects exactly the
 * writes ordered before them; the synchronous (one-tick) read response is
 * realized by the calling Chronon/RTL unit, not by this C code. init
 * clears only the valid maps (matching the module reset contract: data RAM
 * is not bulk-cleared). No globals, no I/O, no allocation, no tick.
 */
#ifndef DSCE_V2_SUBC_LINE_STORE_H
#define DSCE_V2_SUBC_LINE_STORE_H

#include "subc_common.h"

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_LS_CAPACITY 4111        /* 4096 + PADDING_LEFT(5) + PADDING_RIGHT(10) */
#define SUBC_LS_CURR_COMPONENTS 4
#define SUBC_LS_PREV_COMPONENTS 5    /* extra plane for native 4:2:0 chroma */
#define SUBC_LS_MAX_LINE_WIDTH 4096

typedef struct {
    int curr[SUBC_LS_CURR_COMPONENTS][SUBC_LS_CAPACITY];
    int prev[SUBC_LS_PREV_COMPONENTS][SUBC_LS_CAPACITY];
    uint8_t curr_valid[SUBC_LS_CURR_COMPONENTS][SUBC_LS_CAPACITY];
    uint8_t prev_valid[SUBC_LS_PREV_COMPONENTS][SUBC_LS_CAPACITY];
} subc_line_store_t;

/* Initial reset: clears valid maps only (no data bulk clear). */
void subc_line_store_init(subc_line_store_t *ls);

/* Unique writer for the current line. Returns 1 when accepted, 0 when
 * rejected (cpnt out of range, index out of range, negative value). */
int subc_line_store_write_curr(subc_line_store_t *ls, int cpnt, int index, int value);

/* Addressed read. buf: 0 = curr, 1 = prev. Returns 0 for a legal access
 * (with *valid indicating whether the element was written; unread elements
 * return value 0) and 1 for an illegal access (value and valid forced to 0). */
int subc_line_store_read(const subc_line_store_t *ls, int buf, int cpnt, int index,
                         int *value, int *valid);

/* Line-end commit (unique writer for the prev planes): for each component,
 * applies subc_samp_to_linebuf() to curr[cpnt][clamp(i, PADDING_LEFT,
 * PADDING_LEFT+width-1)] for i in [0, width+PADDING_LEFT+PADDING_RIGHT) and
 * stores it into prev[dst], where dst = cpnt except for the last component
 * in native 4:2:0 mode, which alternates dst = cpnt + (vpos & 1).
 * cpnt_depths[cpnt] is the per-component bit depth (the original read
 * dsc_state->cpntBitDepth). Returns 0 and fills *writes / *checksum on
 * success; returns 1 for an illegal request (writes=0, checksum=basis,
 * state unmodified). *checksum is an FNV-1a-style running hash over
 * (dst, index, stored) triples, kept as a verification observability aid
 * identical to the independent reference driver; it is not hardware
 * behaviour. writes/checksum may be NULL. */
int subc_line_store_commit_line(subc_line_store_t *ls, int cpnt_count, int width,
                                int linebuf_depth, int native_420, int vpos,
                                const int *cpnt_depths, unsigned *writes,
                                uint64_t *checksum);

#ifdef __cplusplus
}
#endif

#endif /* DSCE_V2_SUBC_LINE_STORE_H */
