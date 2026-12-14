/* Explicit reviewed sub-C: subc/subc_line_store.c; copied without body rewriting. */
/* DSCE v2 core sub-C: line store (see subc_line_store.h).
 *
 * Behavioural sources:
 *   - SampToLineBuf port: functional_c/group_p05.c:95-108,
 *   - line-end prev-line commit incl. native 4:2:0 destination alternation
 *     and padding replication: functional_c/group_p05.c:543-553.
 */
#include "subc_leaf.h"
#include "subc_line_store.h"

/* FNV-1a constants identical to the independent reference driver
 * (verif/line_store_reference.c); verification observability only. */
#define SUBC_LS_FNV1A_BASIS 1469598103934665603ULL
#define SUBC_LS_FNV1A_PRIME 1099511628211ULL

static uint64_t subc_ls_fnv1a_u32(uint64_t hash, uint32_t value)
{
    int byte;
    for (byte = 0; byte < 4; ++byte)
        hash = (hash ^ ((value >> (8 * byte)) & 0xFFu)) * SUBC_LS_FNV1A_PRIME;
    return hash;
}

void subc_line_store_init(subc_line_store_t *ls)
{
    int cpnt, index;

    /* Reset clears validity only; the data arrays are not bulk-cleared. */
    for (cpnt = 0; cpnt < SUBC_LS_CURR_COMPONENTS; ++cpnt)
        for (index = 0; index < SUBC_LS_CAPACITY; ++index)
            ls->curr_valid[cpnt][index] = 0;
    for (cpnt = 0; cpnt < SUBC_LS_PREV_COMPONENTS; ++cpnt)
        for (index = 0; index < SUBC_LS_CAPACITY; ++index)
            ls->prev_valid[cpnt][index] = 0;
}

int subc_line_store_write_curr(subc_line_store_t *ls, int cpnt, int index, int value)
{
    int legal = cpnt >= 0 && cpnt < SUBC_LS_CURR_COMPONENTS &&
                index >= 0 && index < SUBC_LS_CAPACITY && value >= 0;
    if (legal) {
        ls->curr[cpnt][index] = value;
        ls->curr_valid[cpnt][index] = 1;
    }
    return legal;
}

int subc_line_store_read(const subc_line_store_t *ls, int buf, int cpnt, int index,
                         int *value, int *valid)
{
    int components = buf == 0 ? SUBC_LS_CURR_COMPONENTS : SUBC_LS_PREV_COMPONENTS;
    int legal = (buf == 0 || buf == 1) && cpnt >= 0 && cpnt < components &&
                index >= 0 && index < SUBC_LS_CAPACITY;
    if (!legal) {
        *value = 0;
        *valid = 0;
        return 1;
    }
    if (buf == 0) {
        *valid = ls->curr_valid[cpnt][index] ? 1 : 0;
        *value = *valid ? ls->curr[cpnt][index] : 0;
    } else {
        *valid = ls->prev_valid[cpnt][index] ? 1 : 0;
        *value = *valid ? ls->prev[cpnt][index] : 0;
    }
    return 0;
}

int subc_line_store_commit_line(subc_line_store_t *ls, int cpnt_count, int width,
                                int linebuf_depth, int native_420, int vpos,
                                const int *cpnt_depths, unsigned *writes,
                                uint64_t *checksum)
{
    unsigned lbuf_width = (unsigned)width + SUBC_PADDING_LEFT + SUBC_PADDING_RIGHT;
    int legal = cpnt_count >= 1 && cpnt_count <= SUBC_LS_CURR_COMPONENTS &&
                width >= 1 && lbuf_width <= SUBC_LS_CAPACITY &&
                linebuf_depth >= 1 && linebuf_depth <= 16 &&
                (native_420 == 0 || native_420 == 1);
    int cpnt;
    unsigned i;
    unsigned write_count = 0;
    uint64_t hash = SUBC_LS_FNV1A_BASIS;

    if (legal) {
        for (cpnt = 0; cpnt < cpnt_count; ++cpnt)
            if (cpnt_depths[cpnt] < 1 || cpnt_depths[cpnt] > 16)
                legal = 0;
    }
    if (!legal) {
        if (writes != 0)
            *writes = 0;
        if (checksum != 0)
            *checksum = SUBC_LS_FNV1A_BASIS;
        return 1;
    }

    for (cpnt = 0; cpnt < cpnt_count; ++cpnt) {
        /* Native 4:2:0: the last component alternates between the two
         * chroma planes by line parity (group_p05.c:548-552). */
        int dst = (native_420 && cpnt == cpnt_count - 1) ? cpnt + (vpos & 1) : cpnt;
        for (i = 0; i < lbuf_width; ++i) {
            int src = subc_clamp_i((int)i, SUBC_PADDING_LEFT,
                                   SUBC_PADDING_LEFT + width - 1);
            int stored = subc_samp_to_linebuf(ls->curr[cpnt][src],
                                              cpnt_depths[cpnt], linebuf_depth);
            ls->prev[dst][i] = stored;
            ls->prev_valid[dst][i] = 1;
            if (checksum != 0) {
                hash = subc_ls_fnv1a_u32(hash, (uint32_t)dst);
                hash = subc_ls_fnv1a_u32(hash, (uint32_t)i);
                hash = subc_ls_fnv1a_u32(hash, (uint32_t)stored);
            }
            ++write_count;
        }
    }
    if (writes != 0)
        *writes = write_count;
    if (checksum != 0)
        *checksum = hash;
    return 0;
}
