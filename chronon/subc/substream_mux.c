/* Explicit reviewed sub-C: subc/substream_mux.c; copied without body rewriting. */
/* DSCE v2 sub-C module: substream mux implementation.
 * See substream_mux.h for the module contract.  Bit-level behavior mirrors
 * the frozen VESA DSC 1.63 reference (fifo.c, multiplex.c, putbits in
 * dsc_utils.c); fatal printf/exit paths become sticky error codes.
 */
#include "substream_mux.h"

#include <string.h>

/* ------------------------------------------------------------------ */
/* Bit FIFO (reference fifo.c fifo_init/fifo_put_bits/fifo_get_bits)   */
/* ------------------------------------------------------------------ */

static void fifo_setup(subc_mux_fifo_t *fifo, unsigned char *data, int bytes)
{
    memset(data, 0, (size_t)bytes);
    fifo->data = data;
    fifo->size = bytes * 8;
    fifo->fullness = 0;
    fifo->read_ptr = 0;
    fifo->write_ptr = 0;
    fifo->max_fullness = 0;
}

static int fifo_put(subc_mux_fifo_t *fifo, unsigned d, int nbits)
{
    int i;

    if (nbits < 0 || nbits > 32)
        return SUBC_MUX_ERR_ARG;
    if (fifo->fullness + nbits > fifo->size)
        return SUBC_MUX_ERR_OVERFLOW; /* reference: "FIFO overflow!" + exit */

    fifo->fullness += nbits;
    for (i = 0; i < nbits; ++i) {
        int b = (int)((d >> (nbits - i - 1)) & 1u);
        if (!b)
            fifo->data[fifo->write_ptr / 8] &=
                (unsigned char)~(1u << (7 - (fifo->write_ptr % 8)));
        else
            fifo->data[fifo->write_ptr / 8] |=
                (unsigned char)(1u << (7 - (fifo->write_ptr % 8)));
        fifo->write_ptr++;
        if (fifo->write_ptr >= fifo->size)
            fifo->write_ptr = 0;
    }
    if (fifo->fullness > fifo->max_fullness)
        fifo->max_fullness = fifo->fullness;
    return SUBC_MUX_OK;
}

static int fifo_get(subc_mux_fifo_t *fifo, int nbits, unsigned *out)
{
    unsigned d = 0;
    int i;

    if (nbits < 0 || nbits > 32)
        return SUBC_MUX_ERR_ARG;
    if (fifo->fullness < nbits)
        return SUBC_MUX_ERR_UNDERFLOW; /* reference: "FIFO underflow!" + exit */

    for (i = 0; i < nbits; ++i) {
        int b = (fifo->data[fifo->read_ptr / 8] >> (7 - (fifo->read_ptr % 8))) & 1;
        d = (d << 1) + (unsigned)b;
        fifo->fullness--;
        fifo->read_ptr++;
        if (fifo->read_ptr >= fifo->size)
            fifo->read_ptr = 0;
    }
    *out = d;
    return SUBC_MUX_OK;
}

/* Discard nbits without accumulating a value (the reference virtual decoder
 * pops SEs wider than 32 bits; only the fullness change matters). */
static int fifo_discard(subc_mux_fifo_t *fifo, int nbits)
{
    int i;

    if (nbits < 0)
        return SUBC_MUX_ERR_ARG;
    if (fifo->fullness < nbits)
        return SUBC_MUX_ERR_UNDERFLOW;

    for (i = 0; i < nbits; ++i) {
        fifo->fullness--;
        fifo->read_ptr++;
        if (fifo->read_ptr >= fifo->size)
            fifo->read_ptr = 0;
    }
    return SUBC_MUX_OK;
}

/* reference dsc_utils.c putbits (MSB-first append), with capacity check */
static int postmux_putbits(subc_mux_t *mux, unsigned val, int size)
{
    int i;

    if (size < 0 || size > 32)
        return SUBC_MUX_ERR_ARG;
    if (mux->postmux_numbits + size > mux->postmux_bytes * 8)
        return SUBC_MUX_ERR_OVERFLOW;

    for (i = size - 1; i >= 0; --i) {
        int bitcntmod8 = mux->postmux_numbits % 8;
        int bufidx = mux->postmux_numbits >> 3;
        int curbit = (int)((val >> i) & 1u);
        if (bitcntmod8 == 0)
            mux->postmux[bufidx] = 0; /* Zero current byte */
        if (curbit)
            mux->postmux[bufidx] |= (unsigned char)(1u << (7 - bitcntmod8));
        mux->postmux_numbits++;
    }
    return SUBC_MUX_OK;
}

/* ------------------------------------------------------------------ */
/* Module API                                                          */
/* ------------------------------------------------------------------ */

void subc_mux_required_buffer_bytes(const subc_mux_config_t *config,
                                    int *shifter_bytes, int *balance_bytes,
                                    int *se_size_bytes)
{
    int m = config->max_se_size_macro;
    int w = config->mux_word_size;

    /* InitializeDSCState FIFO sizing */
    if (shifter_bytes)
        *shifter_bytes = (w + m + 7) / 8;
    if (balance_bytes)
        *balance_bytes = ((w + m - 1) * m + 7) / 8;
    if (se_size_bytes)
        *se_size_bytes = (8 * (w + m - 1) + 7) / 8;
}

int subc_mux_init(subc_mux_t *mux, const subc_mux_config_t *config,
                  const subc_mux_buffers_t *buffers)
{
    int shifter_bytes, balance_bytes, se_size_bytes;
    int i;

    if (!mux || !config || !buffers)
        return SUBC_MUX_ERR_ARG;
    if (config->num_ssps < 1 || config->num_ssps > SUBC_MUX_MAX_SSPS ||
        config->mux_word_size < 0 || config->max_se_size_macro < 1)
        return SUBC_MUX_ERR_ARG;
    if (!buffers->postmux || buffers->postmux_bytes < 1)
        return SUBC_MUX_ERR_ARG;

    subc_mux_required_buffer_bytes(config, &shifter_bytes, &balance_bytes,
                                   &se_size_bytes);
    if (buffers->shifter_bytes < shifter_bytes ||
        buffers->balance_bytes < balance_bytes ||
        buffers->se_size_bytes < se_size_bytes)
        return SUBC_MUX_ERR_CAPACITY;

    memset(mux, 0, sizeof(*mux));
    mux->config = *config;
    mux->postmux = buffers->postmux;
    mux->postmux_bytes = buffers->postmux_bytes;
    mux->postmux_numbits = 0;

    for (i = 0; i < SUBC_MUX_MAX_SSPS; ++i) {
        if (!buffers->shifter[i] || !buffers->balance[i] ||
            !buffers->se_size[i])
            return SUBC_MUX_ERR_ARG;
        fifo_setup(&mux->shifter[i], buffers->shifter[i],
                   buffers->shifter_bytes);
        fifo_setup(&mux->balance[i], buffers->balance[i],
                   buffers->balance_bytes);
        fifo_setup(&mux->se_size[i], buffers->se_size[i],
                   buffers->se_size_bytes);
    }
    return SUBC_MUX_OK;
}

void subc_mux_reset(subc_mux_t *mux)
{
    int i;

    if (!mux)
        return;
    for (i = 0; i < SUBC_MUX_MAX_SSPS; ++i) {
        if (mux->shifter[i].data)
            fifo_setup(&mux->shifter[i], mux->shifter[i].data,
                       mux->shifter[i].size / 8);
        if (mux->balance[i].data)
            fifo_setup(&mux->balance[i], mux->balance[i].data,
                       mux->balance[i].size / 8);
        if (mux->se_size[i].data)
            fifo_setup(&mux->se_size[i], mux->se_size[i].data,
                       mux->se_size[i].size / 8);
    }
    mux->postmux_numbits = 0;
    if (mux->postmux && mux->postmux_bytes > 0)
        memset(mux->postmux, 0, (size_t)mux->postmux_bytes);
    mux->group_open = 0;
    mux->error = SUBC_MUX_OK;
    mux->se_size_warnings = 0;
    mux->shifter_underflows = 0;
}

int subc_mux_add_bits(subc_mux_t *mux, int ssp, unsigned value, int nbits)
{
    int rc;

    if (!mux || ssp < 0 || ssp >= mux->config.num_ssps)
        return SUBC_MUX_ERR_ARG;
    rc = fifo_put(&mux->balance[ssp], value, nbits);
    if (rc != SUBC_MUX_OK)
        mux->error = rc;
    return rc;
}

int subc_mux_group_begin(subc_mux_t *mux)
{
    int i;

    if (!mux)
        return SUBC_MUX_ERR_ARG;
    if (mux->group_open)
        return SUBC_MUX_ERR_STATE;
    for (i = 0; i < mux->config.num_ssps; ++i)
        mux->start_fullness[i] = mux->balance[i].fullness;
    mux->group_open = 1;
    return SUBC_MUX_OK;
}

/* reference multiplex.c ProcessGroupEnc (encoder branch only) */
int subc_mux_process_group(subc_mux_t *mux)
{
    int i, j;
    int rc;

    if (!mux)
        return SUBC_MUX_ERR_ARG;

    /* Check to see if mux words are needed and feed the FIFO's */
    for (i = 0; i < mux->config.num_ssps; ++i) {
        if (mux->shifter[i].fullness < mux->config.max_se_size[i]) {
            for (j = 0; j < (mux->config.mux_word_size / 8); ++j) {
                unsigned d;
                int sz = mux->balance[i].fullness;

                if (sz >= 8) {
                    rc = fifo_get(&mux->balance[i], 8, &d);
                } else if (sz > 0) {
                    rc = fifo_get(&mux->balance[i], sz, &d);
                    d <<= (8 - sz);
                } else {
                    d = 0;
                    rc = SUBC_MUX_OK;
                }
                if (rc == SUBC_MUX_OK)
                    rc = postmux_putbits(mux, d, 8);
                if (rc == SUBC_MUX_OK)
                    rc = fifo_put(&mux->shifter[i], d, 8);
                if (rc != SUBC_MUX_OK) {
                    mux->error = rc;
                    return rc;
                }
            }
        }
        /* Virtual decoder */
        {
            unsigned sz;
            rc = fifo_get(&mux->se_size[i], 8, &sz);
            if (rc == SUBC_MUX_OK)
                rc = fifo_discard(&mux->shifter[i], (int)sz);
            if (rc != SUBC_MUX_OK) {
                mux->error = rc;
                return rc;
            }
        }
    }
    return SUBC_MUX_OK;
}

int subc_mux_group_end(subc_mux_t *mux, int group_index)
{
    int i;
    int rc;

    if (!mux)
        return SUBC_MUX_ERR_ARG;
    if (!mux->group_open)
        return SUBC_MUX_ERR_STATE;
    mux->group_open = 0;

    /* Keep track of fullness for each coded unit in the balance FIFO's */
    for (i = 0; i < mux->config.num_ssps; ++i) {
        int delta = mux->balance[i].fullness - mux->start_fullness[i];
        rc = fifo_put(&mux->se_size[i], (unsigned)delta, 8);
        if (rc != SUBC_MUX_OK) {
            mux->error = rc;
            return rc;
        }
        if (delta > mux->config.max_se_size[i])
            mux->se_size_warnings++; /* reference prints and continues */
    }

    if (group_index > mux->config.mux_word_size +
                          mux->config.max_se_size_macro - 3)
        return subc_mux_process_group(mux);
    return SUBC_MUX_OK;
}

int subc_mux_se_size_pending(const subc_mux_t *mux)
{
    if (!mux)
        return 0;
    return mux->se_size[0].fullness > 0;
}

/* reference multiplex.c WriteEntryToBitstream */
int subc_mux_write_entry(subc_mux_t *mux)
{
    int i;
    int rc;

    if (!mux)
        return SUBC_MUX_ERR_ARG;

    for (i = 0; i < mux->config.num_ssps; ++i) {
        unsigned sz, d;

        rc = fifo_get(&mux->se_size[i], 8, &sz);
        if (rc != SUBC_MUX_OK)
            goto fail;
        if (sz > 32) {
            rc = fifo_get(&mux->balance[i], 32, &d);
            if (rc == SUBC_MUX_OK)
                rc = postmux_putbits(mux, d, 32);
            if (rc != SUBC_MUX_OK)
                goto fail;
            sz -= 32;
        }
        rc = fifo_get(&mux->balance[i], (int)sz, &d);
        if (rc != SUBC_MUX_OK)
            goto fail;
        if (mux->balance[i].fullness != 0)
            mux->shifter_underflows++; /* reference prints and continues */
        rc = postmux_putbits(mux, d, (int)sz);
        if (rc != SUBC_MUX_OK)
            goto fail;
    }
    return SUBC_MUX_OK;

fail:
    mux->error = rc;
    return rc;
}

int subc_mux_balance_fullness(const subc_mux_t *mux, int ssp)
{
    return mux->balance[ssp].fullness;
}

int subc_mux_shifter_fullness(const subc_mux_t *mux, int ssp)
{
    return mux->shifter[ssp].fullness;
}

int subc_mux_se_size_fullness(const subc_mux_t *mux, int ssp)
{
    return mux->se_size[ssp].fullness;
}

int subc_mux_balance_max_fullness(const subc_mux_t *mux, int ssp)
{
    return mux->balance[ssp].max_fullness;
}

int subc_mux_postmux_numbits(const subc_mux_t *mux)
{
    return mux ? mux->postmux_numbits : 0;
}

const unsigned char *subc_mux_postmux_data(const subc_mux_t *mux)
{
    return mux ? mux->postmux : 0;
}

int subc_mux_error(const subc_mux_t *mux)
{
    return mux ? mux->error : SUBC_MUX_ERR_ARG;
}
