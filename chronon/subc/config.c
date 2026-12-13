/* Explicit reviewed sub-C: subc/config.c; copied without body rewriting. */
/*
 * DSCE v2 module sub-C: configuration, validation, PPS and RC configuration.
 * See config.h for the provenance table.  No FILE*, no writable globals,
 * no exit(); reference UErr() paths return SUBC_ERR_* and reference
 * printf("WARNING ...") paths are appended to result->warnings.
 */
#include "config.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

#define SUBC_MIN(X, Y) ((X) < (Y) ? (X) : (Y))
#define SUBC_MAX(X, Y) ((X) > (Y) ? (X) : (Y))
#define SUBC_CLAMP(X, LO, HI) ((X) > (HI) ? (HI) : ((X) < (LO) ? (LO) : (X)))

static subc_status_t fail(subc_error_t *error, subc_status_t code, const char *what, int lo, int hi)
{
    (void)lo;
    (void)hi;
    if (error) {
        error->code = code;
        snprintf(error->message, SUBC_MESSAGE_SIZE, "%s", what);
    }
    return code;
}

static subc_status_t range_check(subc_error_t *error, const char *what, int value, int lo, int hi)
{
    /* Reference RANGE_CHECK macro, codec_main.c:69 */
    if (value < lo || value > hi) {
        if (error) {
            error->code = SUBC_ERR_RANGE;
            snprintf(error->message, SUBC_MESSAGE_SIZE,
                     "%s out of range, needs to be between %d and %d", what, lo, hi);
        }
        return SUBC_ERR_RANGE;
    }
    return SUBC_OK;
}

static void warn_add(subc_pps_result_t *result, const char *message)
{
    if (result->warning_count < SUBC_MAX_WARNINGS) {
        snprintf(result->warnings[result->warning_count], SUBC_MESSAGE_SIZE, "%s", message);
        result->warning_count++;
    }
}

/* qlevel tables, verbatim from reference dsc_codec.c:87-96 */
static const int qlevel_luma_8bpc[] = {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 5, 6, 7 };
static const int qlevel_chroma_8bpc[] = {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8, 8, 8 };
static const int qlevel_luma_10bpc[] = {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 7, 8, 9 };
static const int qlevel_chroma_10bpc[] = {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 10, 10, 10 };
static const int qlevel_luma_12bpc[] = {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 9, 10, 11 };
static const int qlevel_chroma_12bpc[] = {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 12, 12, 12 };
static const int qlevel_luma_14bpc[] =   {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8,  9,  9,  10, 10, 11, 11, 11, 12, 13 };
static const int qlevel_chroma_14bpc[] = {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 14, 14, 14 };
static const int qlevel_luma_16bpc[] =   {0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8,  9,  9,  10, 10, 11, 11, 12, 12, 13, 13, 13, 14, 15 };
static const int qlevel_chroma_16bpc[] = {0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14, 15, 16, 16, 16 };

#define SUBC_RC_QP_ROW 167 /* longest reference row + NUL */

/*
 * RC min/max QP tables for automatic RC parameter generation, verbatim from
 * reference rc_tables.h:50-373 (tab separated, parsed at use time; the
 * reference parses them with malloc'd helpers make_qp_table/line_to_int,
 * rc_tables.h:379-431, which this module replaces with a read-only scan).
 */
static const char minqp444_8b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "3	2	2	2	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "3	3	2	2	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "5	4	4	3	3	3	3	3	3	3	3	3	3	3	2	1	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0",
    "5	4	4	4	3	3	3	3	3	3	3	3	3	3	3	2	1	1	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0",
    "5	5	4	4	3	3	3	3	3	3	3	3	3	3	3	2	2	2	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0",
    "5	5	4	4	3	3	3	3	3	3	3	3	3	3	3	2	2	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	0	0	0	0	0",
    "5	5	4	4	3	3	3	3	3	3	3	3	3	3	3	2	2	2	2	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	0	0	0",
    "6	5	5	4	4	4	3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	2	2	1	1	1	1	1	1	0	0	0",
    "6	6	5	5	5	5	5	5	5	5	5	5	5	4	4	4	4	4	4	4	4	4	3	3	3	3	2	2	1	1	1	1	1	1	1	1	0",
    "6	6	6	5	5	5	5	5	5	5	5	5	5	5	5	5	5	4	4	4	4	4	4	4	4	4	3	3	2	2	2	2	1	1	1	1	0",
    "6	6	6	6	5	5	5	5	5	5	5	5	5	5	5	5	5	5	5	5	5	5	4	4	4	4	3	3	2	2	2	2	1	1	1	1	0",
    "9	9	9	9	8	8	7	7	7	7	7	7	7	7	7	7	7	7	7	7	6	6	5	5	5	5	4	4	3	3	3	3	2	2	1	1	1",
    "14	14	13	13	12	12	12	12	11	11	10	10	10	10	9	9	9	8	8	8	7	7	7	7	6	6	5	5	5	5	4	4	4	3	3	3	3",
};
static const char maxqp444_8b[15][SUBC_RC_QP_ROW] = {
    "4	4	4	4	4	4	3	3	3	3	2	2	2	2	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "6	6	5	5	4	4	4	4	4	4	4	4	3	3	3	2	2	1	1	1	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0",
    "8	7	7	6	5	5	5	5	5	5	5	5	4	4	4	3	2	2	1	1	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0",
    "8	8	7	7	6	6	6	6	6	6	6	6	5	5	5	4	3	3	2	2	2	2	2	2	2	2	1	1	1	1	1	1	1	1	1	1	0",
    "9	8	8	7	7	7	7	7	7	7	7	7	6	6	5	4	4	3	2	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	1	1	0",
    "9	8	8	8	7	7	7	7	7	7	7	7	6	6	6	5	4	4	3	3	3	3	3	3	3	3	2	2	2	2	1	1	1	1	1	1	1",
    "9	9	8	8	7	7	7	7	7	7	7	7	7	6	6	5	4	4	3	3	3	3	3	3	3	3	2	2	2	2	1	1	1	1	1	1	1",
    "10	10	9	9	8	8	8	8	8	8	8	8	8	7	7	6	5	5	4	4	4	4	3	3	3	3	2	2	2	2	2	2	1	1	1	1	1",
    "11	11	10	10	9	9	9	9	9	9	8	8	8	7	7	6	6	5	5	5	5	5	4	4	4	4	3	3	2	2	2	2	2	2	1	1	1",
    "12	11	11	10	10	10	9	9	9	9	9	9	9	8	8	7	6	6	5	5	5	5	4	4	4	4	3	3	2	2	2	2	2	2	1	1	1",
    "12	12	11	11	10	10	10	10	10	10	9	9	9	8	8	7	7	6	6	6	5	5	4	4	4	4	3	3	2	2	2	2	2	2	2	2	1",
    "12	12	12	11	11	11	10	10	10	10	9	9	9	9	8	8	8	7	7	7	6	6	5	5	5	5	4	4	3	3	3	3	2	2	2	2	1",
    "12	12	12	12	11	11	11	11	11	10	10	9	9	9	8	8	8	7	7	7	6	6	5	5	5	5	4	4	3	3	3	3	2	2	2	2	1",
    "13	13	13	13	12	12	11	11	11	11	10	10	10	10	9	9	8	8	8	8	7	7	6	6	6	6	5	5	4	4	4	4	3	3	2	2	2",
    "15	15	14	14	13	13	13	13	12	12	11	11	11	11	10	10	10	9	9	9	8	8	8	8	7	7	6	6	6	6	5	5	5	4	4	4	4",
};
static const char minqp444_10b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	4	4	4	4	4	4	4	3	3	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "7	6	6	6	5	5	5	5	5	5	5	5	4	4	4	3	3	3	3	3	3	2	2	2	2	2	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "7	7	6	6	5	5	5	5	5	5	5	5	4	4	4	4	4	4	4	4	4	3	3	3	3	3	2	2	2	2	2	2	2	2	2	2	1	1	0	0	0	0	0	0	0	0	0	0	0",
    "9	8	8	7	7	7	7	7	7	7	7	7	6	6	5	5	5	5	4	4	4	4	3	3	3	3	3	3	2	2	2	2	2	2	2	2	1	1	1	1	0	0	0	0	0	0	0	0	0",
    "9	8	8	8	7	7	7	7	7	7	7	7	6	6	6	6	5	5	5	5	5	5	4	4	4	4	3	3	3	3	3	2	2	2	2	2	2	2	2	2	1	1	1	0	0	0	0	0	0",
    "9	9	8	8	7	7	7	7	7	7	7	7	7	7	7	6	6	6	5	5	5	5	5	4	4	4	3	3	3	3	3	3	3	3	3	3	3	2	2	2	1	1	1	1	0	0	0	0	0",
    "9	9	8	8	7	7	7	7	7	7	7	7	7	7	7	7	6	6	6	6	6	6	5	5	5	5	4	4	4	4	4	4	3	3	3	3	3	3	2	2	2	2	1	1	1	0	0	0	0",
    "9	9	8	8	7	7	7	7	7	7	7	7	7	7	7	7	7	6	6	6	6	6	5	5	5	5	5	5	5	4	4	4	4	4	3	3	3	3	3	3	2	2	2	1	1	1	1	0	0",
    "10	9	9	8	8	8	7	7	7	7	7	7	7	7	7	7	7	7	6	6	6	6	6	6	6	6	6	6	5	5	4	4	4	4	3	3	3	3	3	3	3	2	2	2	1	1	1	1	0",
    "10	10	9	9	9	9	9	9	9	9	9	9	9	8	8	8	8	7	7	7	7	7	6	6	6	6	6	6	5	5	5	5	5	5	5	5	4	4	4	3	3	3	2	2	2	1	1	1	1",
    "10	10	10	9	9	9	9	9	9	9	9	9	9	9	9	9	9	8	8	8	8	8	7	7	7	7	7	7	6	6	6	6	5	5	5	5	4	4	4	4	3	3	3	3	2	2	1	1	1",
    "10	10	10	10	9	9	9	9	9	9	9	9	9	9	9	9	9	9	9	9	8	8	8	8	8	8	7	7	6	6	6	6	5	5	5	5	4	4	4	4	3	3	3	3	2	2	2	2	1",
    "12	12	12	12	12	12	12	12	12	12	11	11	11	11	11	11	11	11	11	11	10	10	9	9	9	9	8	8	7	7	7	7	6	6	5	5	5	5	4	4	3	3	3	3	2	2	2	2	1",
    "18	18	17	17	16	16	16	16	15	15	14	14	14	14	13	13	13	12	12	12	11	11	11	11	10	10	9	9	9	9	9	8	8	7	7	7	7	7	6	6	5	5	5	5	4	4	3	3	3",
};
static const char maxqp444_10b[15][SUBC_RC_QP_ROW] = {
    "8	8	8	8	8	8	7	7	7	6	5	5	4	4	3	3	3	2	2	2	2	2	2	1	1	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0",
    "10	10	9	9	8	8	8	8	8	8	7	7	6	6	6	5	5	4	4	4	4	3	3	3	3	3	2	2	2	2	2	2	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0",
    "12	11	11	10	9	9	9	9	9	9	9	9	8	8	8	7	6	6	5	5	5	4	4	4	4	4	3	3	3	3	3	3	2	2	2	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "12	12	11	11	10	10	10	10	10	10	10	10	9	9	9	8	7	7	6	6	6	5	5	5	5	5	4	4	3	3	3	3	3	3	3	3	2	2	1	1	1	1	1	0	0	0	0	0	0",
    "13	12	12	11	11	11	11	11	11	11	11	11	10	10	9	8	8	7	6	6	6	6	5	5	5	5	5	5	4	4	4	3	3	3	3	3	2	2	2	2	1	1	1	1	0	0	0	0	0",
    "13	12	12	12	11	11	11	11	11	11	11	11	10	10	10	9	8	8	7	7	7	7	6	6	6	6	5	5	5	5	4	3	3	3	3	3	3	3	3	3	2	2	2	1	1	1	1	0	0",
    "13	13	12	12	11	11	11	11	11	11	11	11	11	10	10	9	8	8	7	7	7	7	7	6	6	6	5	5	5	5	4	4	4	4	4	4	4	3	3	3	2	2	2	2	1	1	1	1	1",
    "14	14	13	13	12	12	12	12	12	12	12	12	12	11	11	10	9	9	8	8	8	8	7	7	7	7	6	6	6	5	5	5	4	4	4	4	4	4	3	3	3	3	2	2	2	1	1	1	1",
    "15	15	14	14	13	13	13	13	13	13	12	12	12	11	11	10	10	9	9	9	9	9	8	8	8	8	7	7	6	5	5	5	5	5	4	4	4	4	4	4	3	3	3	2	2	2	2	1	1",
    "16	15	15	14	14	14	13	13	13	13	13	13	13	12	12	11	10	10	9	9	9	9	8	8	8	8	7	7	6	6	5	5	5	5	4	4	4	4	4	4	4	3	3	3	2	2	2	2	1",
    "16	16	15	15	14	14	14	14	14	14	13	13	13	12	12	11	11	10	10	10	9	9	8	8	8	8	7	7	6	6	6	6	6	6	6	6	5	5	5	4	4	4	3	3	3	2	2	2	2",
    "16	16	16	15	15	15	14	14	14	14	13	13	13	13	12	12	12	11	11	11	10	10	9	9	9	9	8	8	7	7	7	7	6	6	6	6	5	5	5	5	4	4	4	4	3	3	2	2	2",
    "16	16	16	16	15	15	15	15	15	14	14	13	13	13	12	12	12	11	11	11	10	10	9	9	9	9	8	8	7	7	7	7	6	6	6	6	5	5	5	5	4	4	4	4	3	3	3	3	2",
    "17	17	17	17	16	16	15	15	15	15	14	14	14	14	13	13	12	12	12	12	11	11	10	10	10	10	9	9	8	8	8	8	7	7	6	6	6	6	5	5	4	4	4	4	3	3	3	3	2",
    "19	19	18	18	17	17	17	17	16	16	15	15	15	15	14	14	14	13	13	13	12	12	12	12	11	11	10	10	10	10	10	9	9	8	8	8	8	8	7	7	6	6	6	6	5	5	4	4	4",
};
static const char minqp444_12b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "5	5	5	5	4	4	4	4	4	4	4	4	4	4	4	3	3	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "11	10	10	9	8	8	8	8	8	8	8	8	7	7	7	6	5	5	4	4	4	3	3	3	3	3	2	2	2	2	2	2	1	1	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "11	11	10	10	9	9	9	9	9	9	9	9	8	8	8	7	6	6	6	6	6	5	5	5	5	5	4	4	3	3	3	3	3	3	3	3	2	2	2	2	2	2	2	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0",
    "13	12	12	11	11	11	11	11	11	11	11	11	10	10	9	9	9	8	7	7	7	7	5	5	5	5	5	5	4	4	4	3	3	3	3	3	3	3	3	3	2	2	2	2	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0",
    "13	12	12	12	11	11	11	11	11	11	11	11	11	11	11	10	9	9	8	8	8	8	6	6	6	6	5	5	5	5	5	4	4	4	4	4	4	4	4	4	3	3	3	2	2	2	2	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "13	13	12	12	11	11	11	11	11	11	11	11	11	11	11	10	9	9	9	9	9	9	9	8	8	8	7	7	7	6	5	5	5	5	5	5	5	4	4	4	4	4	4	4	3	3	3	2	2	1	1	1	1	1	1	1	0	0	0	0	0",
    "13	13	12	12	11	11	11	11	11	11	11	11	11	11	11	11	10	10	10	10	10	10	9	9	9	9	8	8	8	7	7	7	6	6	6	6	6	6	5	5	5	5	4	4	4	3	3	2	2	2	2	2	2	1	1	1	1	0	0	0	0",
    "13	13	12	12	11	11	11	11	11	11	11	11	11	11	11	11	11	11	11	11	11	11	10	10	10	10	9	9	8	7	7	7	7	7	6	6	6	6	6	6	5	5	5	4	4	4	4	3	3	2	2	2	2	1	1	1	1	1	1	0	0",
    "14	13	13	12	12	12	11	11	11	11	11	11	11	11	11	11	11	11	11	11	11	11	10	10	10	10	9	9	8	8	8	8	8	8	7	7	7	7	7	6	6	5	5	5	4	4	4	4	3	3	3	3	3	2	2	2	2	2	1	1	0",
    "14	14	13	13	13	13	13	13	13	13	13	13	13	13	13	12	12	12	12	12	11	11	11	11	11	11	10	10	9	9	9	9	9	9	9	9	8	8	8	7	7	7	6	6	6	5	5	5	5	4	4	3	3	3	2	2	2	2	1	1	1",
    "14	14	14	13	13	13	13	13	13	13	13	13	13	13	13	13	13	13	13	13	12	12	11	11	11	11	11	11	10	10	10	10	9	9	9	9	8	8	8	8	7	7	7	7	6	6	5	5	5	4	4	4	3	3	3	3	2	2	1	1	1",
    "14	14	14	14	13	13	13	13	13	13	13	13	13	13	13	13	13	13	13	13	12	12	12	12	12	12	11	11	10	10	10	10	9	9	9	9	8	8	8	8	7	7	7	7	6	6	6	6	5	4	4	4	3	3	3	3	2	2	1	1	1",
    "17	17	17	17	16	16	15	15	15	15	15	15	15	15	15	15	15	15	15	15	14	14	13	13	13	13	12	12	11	11	11	11	10	10	9	9	9	9	8	8	7	7	7	7	7	6	6	6	5	5	5	5	4	4	3	3	3	3	2	2	1",
    "22	22	21	21	20	20	20	20	19	19	18	18	18	18	17	17	17	16	16	16	15	15	15	15	14	14	13	13	13	13	13	12	12	11	11	11	11	11	10	10	9	9	9	9	9	8	8	7	7	7	7	7	6	6	5	5	5	5	4	4	3",
};
static const char maxqp444_12b[15][SUBC_RC_QP_ROW] = {
    "12	12	12	12	12	12	11	11	11	10	9	9	6	6	5	5	5	4	4	4	4	4	4	3	3	3	3	3	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "14	14	13	13	12	12	12	12	12	12	11	11	9	9	9	8	8	7	7	7	7	5	5	5	5	5	4	4	4	3	3	3	2	2	2	2	2	2	2	1	1	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0",
    "16	15	15	14	13	13	13	13	13	13	13	13	12	12	12	11	10	10	9	9	9	7	7	7	7	7	6	6	5	5	5	5	4	4	4	3	3	3	3	3	3	2	2	2	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0",
    "16	16	15	15	14	14	14	14	14	14	14	14	13	13	13	12	11	11	10	10	10	8	8	8	8	8	7	7	6	5	5	5	5	5	5	5	4	4	3	3	3	3	3	2	2	2	2	2	2	1	1	0	0	0	0	0	0	0	0	0	0",
    "17	16	16	15	15	15	15	15	15	15	15	15	14	14	13	12	12	11	10	10	10	10	8	8	8	8	8	8	7	7	7	6	6	5	5	5	4	4	4	4	3	3	3	3	2	2	2	2	2	1	1	1	1	1	1	1	1	1	1	0	0",
    "17	16	16	16	15	15	15	15	15	15	15	15	14	14	14	13	12	12	11	11	11	11	9	9	9	9	8	8	8	8	7	6	6	6	6	6	5	5	5	5	4	4	4	3	3	3	3	2	2	2	2	2	2	1	1	1	1	1	1	1	0",
    "17	17	16	16	15	15	15	15	15	15	15	15	15	14	14	13	12	12	11	11	11	11	11	10	10	10	9	9	9	8	7	7	7	7	7	7	7	6	6	6	5	5	5	5	4	4	4	3	3	2	2	2	2	2	2	2	1	1	1	1	0",
    "18	18	17	17	16	16	16	16	16	16	16	16	16	15	15	14	13	13	12	12	12	12	11	11	11	11	10	10	10	8	8	8	7	7	7	7	7	7	6	6	6	6	5	5	5	4	4	3	3	3	3	3	3	2	2	2	2	1	1	1	1",
    "19	19	18	18	17	17	17	17	17	17	16	16	16	15	15	14	14	13	13	13	13	13	12	12	12	12	11	11	10	9	8	8	8	8	7	7	7	7	7	7	6	6	6	5	5	5	5	4	4	3	3	3	3	2	2	2	2	2	2	1	1",
    "20	19	19	18	18	18	17	17	17	17	17	17	17	16	16	15	14	14	13	13	13	13	12	12	12	12	11	11	10	10	9	9	9	9	8	8	8	8	8	7	7	6	6	6	5	5	5	5	4	4	4	4	4	3	3	3	3	3	2	2	1",
    "20	20	19	19	18	18	18	18	18	18	17	17	17	16	16	15	15	14	14	14	13	13	12	12	12	12	11	11	10	10	10	10	10	10	10	10	9	9	9	8	8	8	7	7	7	6	6	6	6	5	5	4	4	4	3	3	3	3	2	2	2",
    "20	20	20	19	19	19	18	18	18	18	17	17	17	17	16	16	16	15	15	15	14	14	13	13	13	13	12	12	11	11	11	11	10	10	10	10	9	9	9	9	8	8	8	8	7	7	6	6	6	5	5	5	4	4	4	4	3	3	2	2	2",
    "20	20	20	20	19	19	19	19	19	18	18	17	17	17	16	16	16	15	15	15	14	14	13	13	13	13	12	12	11	11	11	11	10	10	10	10	9	9	9	9	8	8	8	8	7	7	7	7	6	5	5	5	4	4	4	4	3	3	2	2	2",
    "21	21	21	21	20	20	19	19	19	19	18	18	18	18	17	17	16	16	16	16	15	15	14	14	14	14	13	13	12	12	12	12	11	11	10	10	10	10	9	9	8	8	8	8	8	7	7	7	6	6	6	6	5	5	4	4	4	4	3	3	2",
    "23	23	22	22	21	21	21	21	20	20	19	19	19	19	18	18	18	17	17	17	16	16	16	16	15	15	14	14	14	14	14	13	13	12	12	12	12	12	11	11	10	10	10	10	10	9	9	8	8	8	8	8	7	7	6	6	6	6	5	5	4",
};
static const char minqp422_8b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "2	2	2	2	2	2	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "3	3	3	3	3	2	2	1	1	1	1	1	1	1	1	0	0	0	0	0	0",
    "3	3	3	3	3	2	2	1	1	1	1	1	1	1	1	1	1	0	0	0	0",
    "3	3	3	3	3	2	2	1	1	1	1	1	1	1	1	1	1	1	0	0	0",
    "3	3	3	3	3	3	2	2	2	2	2	2	2	2	2	1	1	1	1	0	0",
    "3	3	3	3	3	3	2	2	2	2	2	2	2	2	2	2	2	1	1	1	1",
    "3	3	3	3	3	3	3	3	3	3	3	3	3	3	3	2	2	2	1	1	1",
    "5	5	5	5	5	4	4	4	4	4	4	4	4	3	3	3	2	2	1	1	1",
    "5	5	5	5	5	5	5	4	4	4	4	4	4	4	3	3	3	2	2	1	1",
    "5	5	5	5	5	5	5	5	5	5	5	5	5	4	4	3	3	2	2	1	1",
    "8	8	7	7	7	7	7	7	7	7	6	6	5	5	4	4	3	3	2	2	2",
    "12	12	11	11	10	10	9	9	8	8	7	7	6	6	5	5	4	4	4	3	3",
};
static const char maxqp422_8b[15][SUBC_RC_QP_ROW] = {
    "4	4	3	3	2	2	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	4	4	3	2	2	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "5	5	5	5	5	4	3	2	1	1	1	1	1	1	1	1	1	0	0	0	0",
    "6	6	6	6	6	5	4	3	2	2	2	2	2	1	1	1	1	1	1	0	0",
    "7	7	7	7	7	6	5	3	2	2	2	2	2	2	2	1	1	1	1	1	1",
    "7	7	7	7	7	6	5	4	3	3	3	2	2	2	2	2	2	1	1	1	1",
    "7	7	7	7	7	6	5	4	3	3	3	3	3	2	2	2	2	2	1	1	1",
    "8	8	8	8	8	7	6	5	4	4	4	3	3	3	3	2	2	2	2	1	1",
    "9	9	9	8	8	7	6	6	5	5	5	4	4	3	3	3	3	2	2	2	2",
    "10	10	9	9	9	8	7	6	5	5	5	5	4	4	4	3	3	3	2	2	2",
    "10	10	10	9	9	8	7	7	6	6	6	5	5	4	4	4	3	3	2	2	2",
    "11	11	10	10	9	9	8	7	7	7	6	6	5	5	4	4	4	3	3	2	2",
    "11	11	11	10	9	9	8	8	7	7	7	6	6	5	5	4	4	3	3	2	2",
    "12	12	11	11	10	10	9	9	8	8	7	7	6	6	5	5	4	4	3	3	3",
    "13	13	12	12	11	11	10	10	9	9	8	8	7	7	6	6	5	5	5	4	4",
};
static const char minqp422_10b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	2	2	2	2	2	2	2	2	2	2	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0",
    "5	5	5	4	3	3	3	3	2	2	2	2	2	2	2	2	2	1	1	1	1	0	0	0	0	0	0	0	0",
    "6	6	6	6	5	4	4	4	3	3	3	3	3	2	2	2	2	2	2	1	1	1	0	0	0	0	0	0	0",
    "6	6	6	6	5	5	5	4	4	4	4	4	4	4	4	3	3	3	2	2	2	1	1	1	0	0	0	0	0",
    "6	6	6	6	6	5	5	5	5	4	4	4	4	4	4	4	4	3	3	3	3	2	1	1	0	0	0	0	0",
    "6	6	6	6	6	5	5	5	5	5	5	5	5	4	4	4	4	4	3	3	3	2	2	1	1	1	0	0	0",
    "7	7	7	7	7	6	6	6	6	6	6	5	5	5	5	4	4	4	4	3	3	3	2	2	1	1	1	1	1",
    "7	7	7	7	7	6	6	6	6	6	6	6	6	5	5	5	4	4	4	4	4	3	2	2	1	1	1	1	1",
    "8	8	7	7	7	7	7	7	7	7	7	7	6	6	6	6	5	5	4	4	4	3	3	2	2	1	1	1	1",
    "9	9	9	8	8	8	8	8	8	8	8	7	7	6	6	6	5	5	5	5	5	3	3	2	2	2	1	1	1",
    "9	9	9	9	8	8	8	8	8	8	8	8	7	7	6	6	6	6	6	5	5	4	3	3	2	2	1	1	1",
    "9	9	9	9	9	9	9	9	9	9	9	8	8	8	8	7	7	6	6	5	5	4	3	3	3	2	2	1	1",
    "12	12	11	11	11	11	11	11	11	11	10	10	9	9	8	8	7	7	6	6	5	5	4	4	3	3	2	2	1",
    "16	16	15	15	14	14	13	13	12	12	11	11	10	10	9	9	8	8	8	7	7	6	6	5	5	5	4	4	3",
};
static const char maxqp422_10b[15][SUBC_RC_QP_ROW] = {
    "8	8	7	5	4	4	3	3	2	2	2	2	2	2	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "8	8	8	6	6	5	4	4	3	3	3	3	3	2	2	2	2	2	2	1	1	1	0	0	0	0	0	0	0",
    "9	9	9	8	7	6	5	4	3	3	3	3	3	3	3	3	3	2	2	2	2	1	1	1	0	0	0	0	0",
    "10	10	10	10	9	8	7	6	5	5	5	5	5	4	4	3	3	3	3	2	2	2	1	1	1	1	1	1	1",
    "11	11	11	11	10	9	8	6	5	5	5	5	5	5	5	4	4	4	3	3	3	2	2	2	1	1	1	1	1",
    "11	11	11	11	11	10	9	8	7	6	6	5	5	5	5	5	5	4	4	4	4	3	2	2	1	1	1	1	1",
    "11	11	11	11	11	10	9	8	7	7	7	7	7	6	6	6	5	5	4	4	4	3	3	2	2	2	1	1	1",
    "12	12	12	12	12	11	10	9	8	8	8	7	7	7	7	6	5	5	5	4	4	4	3	3	2	2	2	2	2",
    "13	13	13	12	12	11	10	10	9	9	9	8	8	7	7	7	6	5	5	5	5	4	3	3	2	2	2	2	2",
    "14	14	13	13	13	12	11	10	9	9	9	9	8	8	8	7	6	6	5	5	5	4	4	3	3	2	2	2	2",
    "14	14	14	13	13	12	11	11	10	10	10	9	9	8	8	8	7	7	6	6	6	4	4	3	3	3	2	2	2",
    "15	15	14	14	13	13	12	11	11	11	10	10	9	9	8	8	8	7	7	6	6	5	4	4	3	3	2	2	2",
    "15	15	15	14	13	13	12	12	11	11	11	10	10	9	9	8	8	7	7	6	6	5	4	4	4	3	3	2	2",
    "16	16	15	15	14	14	13	13	12	12	11	11	10	10	9	9	8	8	7	7	6	6	5	5	4	4	3	3	2",
    "17	17	16	16	15	15	14	14	13	13	12	12	11	11	10	10	9	9	9	8	8	7	7	6	6	6	5	5	4",
};
static const char minqp422_12b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	4	4	3	3	3	2	2	2	2	2	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "9	9	9	8	7	6	5	5	4	4	4	4	4	4	3	3	2	1	1	1	1	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "10	10	10	10	8	8	8	7	6	6	6	6	6	5	4	3	3	3	3	2	2	2	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "11	11	11	11	10	9	9	8	7	7	7	7	6	6	5	4	4	4	3	3	3	2	2	2	2	2	2	1	1	1	0	0	0	0	0	0	0",
    "11	11	11	11	11	10	10	9	9	8	8	7	6	6	5	5	5	4	4	4	4	3	2	2	2	2	2	1	1	1	1	0	0	0	0	0	0",
    "11	11	11	11	11	10	10	10	9	9	9	9	8	7	7	7	6	6	5	5	5	4	4	3	3	3	2	2	2	2	2	1	1	0	0	0	0",
    "11	11	11	11	11	11	10	10	10	10	10	9	8	8	8	7	6	6	6	5	5	5	4	4	3	3	3	3	3	2	2	2	1	1	0	0	0",
    "11	11	11	11	11	11	11	11	11	11	11	10	9	8	8	8	7	6	6	6	6	5	4	4	3	3	3	3	3	3	3	2	2	1	0	0	0",
    "11	11	11	11	11	11	11	11	11	11	11	11	9	9	9	8	7	7	6	6	6	5	5	4	4	3	3	3	3	3	3	2	2	1	1	0	0",
    "13	13	13	13	13	12	12	12	12	12	12	11	11	10	10	10	9	9	8	8	8	6	6	5	5	5	4	4	4	4	3	3	2	2	1	1	1",
    "13	13	13	13	13	13	13	13	13	13	12	12	11	11	10	10	10	9	9	8	8	7	6	6	5	5	4	4	4	4	4	3	3	2	2	1	1",
    "13	13	13	13	13	13	13	13	13	13	13	12	12	11	11	10	10	9	9	8	8	7	6	6	6	5	5	4	4	4	4	3	3	2	2	1	1",
    "16	16	15	15	15	15	15	15	15	15	14	14	13	13	12	12	11	11	10	10	9	9	8	8	7	7	6	6	5	5	4	4	4	3	3	2	2",
    "20	20	19	19	18	18	17	17	16	16	15	15	14	14	13	13	12	12	12	11	11	10	10	9	9	9	8	8	7	7	6	6	6	5	5	4	4",
};
static const char maxqp422_12b[15][SUBC_RC_QP_ROW] = {
    "12	12	11	9	6	6	5	5	4	4	4	3	3	3	2	2	2	2	2	2	2	1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "12	12	12	10	9	8	7	7	6	6	5	5	5	4	4	4	3	3	3	2	2	2	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "13	13	13	12	10	9	8	7	6	6	6	6	6	6	5	5	4	3	3	3	3	2	2	2	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "14	14	14	14	12	11	10	9	8	8	8	8	8	7	6	5	5	5	5	4	4	4	3	3	2	2	2	2	2	1	1	0	0	0	0	0	0",
    "15	15	15	15	14	13	12	10	9	9	9	9	8	8	7	6	6	6	5	5	5	4	4	4	3	3	3	2	2	2	1	1	1	1	0	0	0",
    "15	15	15	15	15	14	13	12	11	10	10	9	8	8	7	7	7	6	6	6	6	5	4	4	3	3	3	2	2	2	2	1	1	1	1	1	1",
    "15	15	15	15	15	14	13	12	11	11	11	11	10	9	9	9	8	8	7	7	7	6	6	5	5	5	4	4	4	3	3	2	2	1	1	1	1",
    "16	16	16	16	16	15	14	13	12	12	12	11	10	10	10	9	8	8	8	7	7	7	6	6	5	5	5	5	5	3	3	3	2	2	1	1	1",
    "17	17	17	16	16	15	14	14	13	13	13	12	11	10	10	10	9	8	8	8	8	7	6	6	5	5	5	5	5	4	4	3	3	2	1	1	1",
    "18	18	17	17	17	16	15	14	13	13	13	13	11	11	11	10	9	9	8	8	8	7	7	6	6	5	5	5	5	4	4	3	3	2	2	1	1",
    "18	18	18	17	17	16	15	15	14	14	14	13	13	12	12	12	11	11	10	10	10	8	8	7	7	7	6	6	6	5	4	4	3	3	2	2	2",
    "19	19	18	18	17	17	16	15	15	15	14	14	13	13	12	12	12	11	11	10	10	9	8	8	7	7	6	6	6	5	5	4	4	3	3	2	2",
    "19	19	19	18	17	17	16	16	15	15	15	14	14	13	13	12	12	11	11	10	10	9	8	8	8	7	7	6	6	5	5	4	4	3	3	2	2",
    "20	20	19	19	18	18	17	17	16	16	15	15	14	14	13	13	12	12	11	11	10	10	9	9	8	8	7	7	6	6	5	5	5	4	4	3	3",
    "21	21	20	20	19	19	18	18	17	17	16	16	15	15	14	14	13	13	13	12	12	11	11	10	10	10	9	9	8	8	7	7	7	6	6	5	5",
};
static const char minqp420_8b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0	0",
    "1	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0	0",
    "3	3	3	3	3	2	1	1	1	1	1	1	1	0	0	0	0",
    "3	3	3	3	3	2	2	1	1	1	1	1	1	1	0	0	0",
    "3	3	3	3	3	3	2	2	1	1	1	1	1	1	1	0	0",
    "3	3	3	3	3	3	2	2	2	2	2	2	2	1	1	1	0",
    "3	3	3	3	3	3	2	2	2	2	2	2	2	2	1	1	0",
    "3	3	3	3	3	3	3	3	3	3	3	3	3	2	2	1	1",
    "5	5	5	5	5	4	4	4	4	4	3	3	3	3	2	1	1",
    "5	5	5	5	5	5	5	4	4	4	4	4	4	3	2	2	1",
    "5	5	5	5	5	5	5	5	5	5	5	4	4	3	3	2	1",
    "9	8	8	7	7	7	7	7	7	6	5	5	4	3	3	3	2",
    "13	12	12	11	10	10	9	8	8	7	6	6	5	5	4	4	3",
};
static const char maxqp420_8b[15][SUBC_RC_QP_ROW] = {
    "4	4	3	3	2	2	1	1	0	0	0	0	0	0	0	0	0",
    "4	4	4	4	4	3	2	2	1	1	1	1	0	0	0	0	0",
    "5	5	5	5	5	4	3	2	1	1	1	1	1	1	0	0	0",
    "6	6	6	6	6	5	4	3	2	2	2	1	1	1	1	0	0",
    "7	7	7	7	7	5	4	3	2	2	2	2	2	1	1	1	0",
    "7	7	7	7	7	6	5	4	3	3	3	2	2	2	1	1	0",
    "7	7	7	7	7	6	5	4	3	3	3	3	2	2	2	1	1",
    "8	8	8	8	8	7	6	5	4	4	4	3	3	2	2	2	1",
    "9	9	9	8	8	7	6	6	5	5	4	4	3	3	2	2	1",
    "10	10	9	9	9	8	7	6	5	5	5	4	4	3	3	2	2",
    "10	10	10	9	9	8	8	7	6	6	5	5	4	4	3	2	2",
    "11	11	10	10	9	9	8	7	7	6	6	5	5	4	3	3	2",
    "11	11	11	10	9	9	9	8	7	7	6	5	5	4	4	3	2",
    "13	12	12	11	10	10	9	8	8	7	6	6	5	4	4	4	3",
    "14	13	13	12	11	11	10	9	9	8	7	7	6	6	5	5	4",
};
static const char minqp420_10b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	3	2	2	2	2	2	2	2	2	1	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	3	3	3	3	3	3	2	2	2	2	2	1	0	0	0	0	0	0	0	0",
    "5	5	5	4	4	4	4	4	4	3	3	2	2	2	2	1	0	0	0	0	0	0	0",
    "7	7	7	6	6	5	5	4	4	3	3	3	3	2	2	2	1	1	1	0	0	0	0",
    "7	7	7	7	7	6	5	5	5	5	5	4	3	3	2	2	1	1	1	1	1	0	0",
    "7	7	7	7	7	6	6	5	5	5	5	4	4	4	3	2	2	2	2	1	1	1	0",
    "7	7	7	7	7	7	6	6	6	6	6	5	4	4	4	3	2	2	2	1	1	1	0",
    "7	7	7	7	7	7	7	7	6	6	6	6	5	5	4	4	3	3	2	2	2	1	1",
    "7	7	7	7	7	7	7	7	7	7	7	6	6	5	5	4	4	3	3	2	2	1	1",
    "9	9	9	9	9	8	8	8	8	8	7	7	6	6	5	5	4	4	3	3	2	2	1",
    "9	9	9	9	9	9	8	8	8	8	8	8	8	7	6	6	5	4	4	3	3	2	1",
    "9	9	9	9	9	9	9	9	9	9	9	8	8	7	7	6	5	4	4	3	3	2	1",
    "13	12	12	11	11	11	11	11	11	10	9	9	8	7	7	6	5	5	4	3	3	2	2",
    "17	16	16	15	14	14	13	12	12	11	10	10	10	9	8	8	7	6	6	5	5	4	4",
};
static const char maxqp420_10b[15][SUBC_RC_QP_ROW] = {
    "8	8	7	6	4	4	3	3	2	1	1	1	1	1	0	0	0	0	0	0	0	0	0",
    "8	8	8	7	6	5	4	4	3	3	3	3	2	1	1	1	0	0	0	0	0	0	0",
    "9	9	9	8	8	7	6	5	4	3	3	3	3	3	2	1	1	1	0	0	0	0	0",
    "10	10	10	9	9	8	7	6	5	4	4	3	3	3	3	2	1	1	1	1	1	0	0",
    "11	11	11	10	10	8	7	6	5	4	4	4	4	3	3	3	2	2	2	1	1	1	0",
    "11	11	11	10	10	9	8	7	6	6	6	5	4	4	3	3	2	2	2	2	2	1	1",
    "11	11	11	11	11	10	9	8	7	7	7	6	5	5	4	3	3	3	3	2	2	2	1",
    "12	12	12	12	12	11	10	9	8	8	8	7	6	5	5	4	3	3	3	2	2	2	1",
    "13	13	13	12	12	11	10	10	9	9	8	8	7	7	6	5	4	4	3	3	3	2	2",
    "14	14	13	13	13	12	11	10	9	9	9	8	8	7	7	6	5	4	4	3	3	2	2",
    "14	14	14	13	13	12	12	11	10	10	9	9	8	8	7	6	5	5	4	4	3	3	2",
    "15	15	14	14	13	13	12	11	11	10	10	9	9	8	7	7	6	5	5	4	4	3	2",
    "15	15	15	14	13	13	13	12	11	11	10	9	9	8	8	7	6	5	5	4	4	3	2",
    "17	16	16	15	14	14	13	12	12	11	10	10	9	8	8	7	6	6	5	4	4	3	3",
    "18	17	17	16	15	15	14	13	13	12	11	11	11	10	9	9	8	7	7	6	6	5	5",
};
static const char minqp420_12b[15][SUBC_RC_QP_ROW] = {
    "0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "4	4	4	4	4	4	3	3	2	2	2	2	2	2	2	1	0	0	0	0	0	0	0	0	0	0	0	0	0",
    "9	8	8	7	7	6	5	5	4	4	4	4	3	3	3	2	2	1	0	0	0	0	0	0	0	0	0	0	0",
    "10	9	9	8	8	8	7	7	6	6	6	5	5	4	4	3	2	2	1	1	1	0	0	0	0	0	0	0	0",
    "11	10	10	10	10	9	9	8	7	6	6	6	6	5	5	4	3	3	3	2	2	1	0	0	0	0	0	0	0",
    "11	11	11	11	11	10	10	9	9	9	9	8	7	6	5	5	4	4	3	3	3	2	1	1	0	0	0	0	0",
    "11	11	11	11	11	11	10	10	9	9	9	8	8	7	6	5	5	5	5	4	3	3	2	1	1	1	1	1	0",
    "11	11	11	11	11	11	11	10	10	10	10	9	8	8	8	7	6	6	5	4	4	3	2	2	1	1	1	1	1",
    "11	11	11	11	11	11	11	11	11	11	10	10	9	9	8	8	7	7	6	5	5	4	4	2	2	1	1	1	1",
    "11	11	11	11	11	11	11	11	11	11	11	10	10	9	9	8	8	7	7	6	5	4	4	3	2	2	1	1	1",
    "13	13	13	13	13	13	13	12	12	12	11	11	10	10	9	9	8	8	7	7	6	5	4	3	3	2	2	1	1",
    "13	13	13	13	13	13	13	13	13	12	12	12	12	11	10	10	9	8	8	7	7	6	5	4	3	3	2	2	1",
    "13	13	13	13	13	13	13	13	13	13	13	12	12	11	11	10	9	8	8	7	7	6	5	4	4	3	2	2	1",
    "15	15	15	15	15	15	15	15	15	14	13	13	12	11	11	10	9	9	8	8	7	6	6	5	4	4	3	3	2",
    "21	20	20	19	18	18	17	16	16	15	14	14	14	13	12	12	11	10	10	10	9	8	8	7	6	6	5	5	4",
};
static const char maxqp420_12b[15][SUBC_RC_QP_ROW] = {
    "11	10	9	8	6	6	5	5	4	3	3	2	2	2	1	1	1	1	1	1	1	0	0	0	0	0	0	0	0",
    "12	11	11	10	9	8	7	7	6	6	5	5	4	3	3	2	1	1	1	1	1	1	1	0	0	0	0	0	0",
    "13	12	12	11	11	10	9	8	7	6	6	6	5	5	4	3	3	2	1	1	1	1	1	0	0	0	0	0	0",
    "14	13	13	12	12	11	10	9	8	7	7	6	6	5	5	4	3	3	2	2	2	1	1	1	0	0	0	0	0",
    "15	14	14	13	13	11	10	9	8	7	7	7	7	6	6	5	4	4	4	3	3	2	1	1	1	0	0	0	0",
    "15	15	15	14	14	13	12	11	10	10	10	9	8	7	6	6	5	5	4	4	4	3	2	2	1	1	0	0	0",
    "15	15	15	15	15	14	13	12	11	11	11	10	9	8	7	6	6	6	6	5	4	4	3	2	2	2	1	1	0",
    "16	16	16	16	16	15	14	13	12	12	12	11	10	9	9	8	7	7	6	5	5	4	3	3	2	2	2	1	1",
    "17	17	17	16	16	15	14	14	13	13	12	12	11	11	10	9	8	8	7	6	6	5	5	3	3	2	2	1	1",
    "18	18	17	17	17	16	15	14	13	13	13	12	12	11	11	10	9	8	8	7	6	5	5	4	3	3	2	2	1",
    "18	18	18	17	17	16	16	15	14	14	13	13	12	12	11	10	9	9	8	8	7	6	5	4	4	3	3	2	2",
    "19	19	18	18	17	17	16	15	15	14	14	13	13	12	11	11	10	9	9	8	8	7	6	5	4	4	3	3	2",
    "19	19	19	18	17	17	17	16	15	15	14	13	13	12	12	11	10	9	9	8	8	7	6	5	5	4	3	3	2",
    "21	20	20	19	18	18	17	16	16	15	14	14	13	12	12	11	10	10	9	9	8	7	7	6	5	5	4	4	3",
    "22	21	21	20	19	19	18	17	17	16	15	15	15	14	13	13	12	11	11	11	10	9	9	8	7	7	6	6	5",
};

/* Read the index-th integer of a tab separated rc_tables.h row. */
static subc_status_t rc_qp_table_value(const char (*table)[SUBC_RC_QP_ROW], int range, int index,
                                       int *value, subc_error_t *error)
{
    const char *s;
    int column = 0;
    if (range < 0 || range >= 15 || index < 0)
        return fail(error, SUBC_ERR_ARGUMENT, "rc qp table index", 0, 14);
    s = table[range];
    while (*s) {
        int v = 0;
        int negative = 0;
        while (*s == '\t' || *s == ' ')
            s++;
        if (!*s)
            break;
        if (*s == '-') {
            negative = 1;
            s++;
        }
        if (*s < '0' || *s > '9')
            return fail(error, SUBC_ERR_PARSE, "malformed rc qp table row", 0, 0);
        while (*s >= '0' && *s <= '9') {
            v = 10 * v + (*s - '0');
            s++;
        }
        if (negative)
            v = -v;
        if (column == index) {
            *value = v;
            return SUBC_OK;
        }
        column++;
    }
    /* The reference would read past the parsed row here (undefined). */
    return fail(error, SUBC_ERR_UNSUPPORTED,
                "bits/pixel index exceeds the reference rc qp table columns", 0, 0);
}

/* Mutable stand-ins for the reference codec_main.c globals that
 * compute_rc_parameters()/compute_offset()/generate_rc_parameters()
 * read and write (codec_main.c:80-131). */
typedef struct rc_context_s {
    float bits_per_pixel;
    int use_yuv_input;
    int first_line_bpg_ofs;
    int second_line_bpg_ofs;
    int initial_fullness_ofs;
    int initial_delay;
    subc_pps_result_t *result;
} rc_context_t;

/* Reference compute_rc_parameters(), codec_main.c:661-802.
 * Fatal reference UErr()/RANGE_CHECK() paths return an error status; the
 * reference's retryable `invalid` return value is reported via invalid_out
 * (the reference continues computing after setting it). */
static subc_status_t compute_rc_parameters(subc_dsc_cfg_t *cfg, int pixels_per_group, int num_ssps,
                                           rc_context_t *ctx, int *invalid_out, subc_error_t *error)
{
    int groups_per_line;
    int num_extra_mux_bits;
    int slice_bits;
    int final_value;
    int final_scale;
    int invalid = 0;
    int groups_total;
    int max_offset;
    int rbs_min;
    int hrd_delay;
    int slicew;
    int uncompressed_bpg_rate;
    subc_status_t status;
    const float bits_per_pixel = ctx->bits_per_pixel;
    const int bits_per_component = cfg->bits_per_component;

    slicew = cfg->slice_width >> (cfg->native_420 || cfg->native_422); /* /2 in 4:2:0 mode */
    if (cfg->native_422)
        uncompressed_bpg_rate = 3 * bits_per_component * 4;
    else
        uncompressed_bpg_rate = (3 * bits_per_component + (ctx->use_yuv_input ? 0 : 2)) * 3;

    if (ctx->first_line_bpg_ofs < 0)
    {
        if (cfg->slice_height >= 8)
            ctx->first_line_bpg_ofs = 12 + ((int)(0.09 * SUBC_MIN(34, cfg->slice_height - 8)));
        else
            ctx->first_line_bpg_ofs = 2 * (cfg->slice_height - 1);
        ctx->first_line_bpg_ofs = SUBC_CLAMP(ctx->first_line_bpg_ofs, 0, (int)(uncompressed_bpg_rate - 3 * bits_per_pixel));
    }
    if (ctx->second_line_bpg_ofs < 0)
    {
        ctx->second_line_bpg_ofs = cfg->native_420 ? 12 : 0;
        ctx->second_line_bpg_ofs = SUBC_CLAMP(ctx->second_line_bpg_ofs, 0, (int)(uncompressed_bpg_rate - 3 * bits_per_pixel));
    }
    cfg->first_line_bpg_ofs = ctx->first_line_bpg_ofs;
    if ((status = range_check(error, "first_line_bpg_offset", cfg->first_line_bpg_ofs, 0, 31)) != SUBC_OK)
        return status;
    cfg->second_line_bpg_ofs = ctx->second_line_bpg_ofs;
    if ((status = range_check(error, "second_line_bpg_offset", cfg->second_line_bpg_ofs, 0, 31)) != SUBC_OK)
        return status;

    groups_per_line = (slicew + pixels_per_group - 1) / pixels_per_group;
    cfg->chunk_size = (int)(ceil(slicew * bits_per_pixel / 8.0)); /* Number of bytes per chunk */
    if ((status = range_check(error, "chunk_size", cfg->chunk_size, 0, 65535)) != SUBC_OK)
        return status;

    if (cfg->convert_rgb)
        num_extra_mux_bits = (num_ssps * (cfg->mux_word_size + (4 * bits_per_component + 4) - 2));
    else if (!cfg->native_422) /* YCbCr */
        num_extra_mux_bits = (num_ssps * cfg->mux_word_size + (4 * bits_per_component + 4) + 2 * (4 * bits_per_component) - 2);
    else
        num_extra_mux_bits = (num_ssps * cfg->mux_word_size + (4 * bits_per_component + 4) + 3 * (4 * bits_per_component) - 2);
    slice_bits = 8 * cfg->chunk_size * cfg->slice_height;
    while ((num_extra_mux_bits > 0) && ((slice_bits - num_extra_mux_bits) % cfg->mux_word_size))
        num_extra_mux_bits--;

    /* The following line was added in 1.57e along with RANGE_CHECK() */
    cfg->initial_scale_value = 8 * cfg->rc_model_size / (cfg->rc_model_size - cfg->initial_offset);
    if (groups_per_line < cfg->initial_scale_value - 8)
        cfg->initial_scale_value = groups_per_line + 8;
    if ((status = range_check(error, "initial_scale_value", cfg->initial_scale_value, 0, 63)) != SUBC_OK)
        return status;

    if (cfg->initial_scale_value > 8)
        cfg->scale_decrement_interval = groups_per_line / (cfg->initial_scale_value - 8);
    else
        cfg->scale_decrement_interval = 4095;
    if ((status = range_check(error, "scale_decrement_interval", cfg->scale_decrement_interval, 0, 4095)) != SUBC_OK)
        return status;
    final_value = cfg->rc_model_size - ((cfg->initial_xmit_delay * cfg->bits_per_pixel + 8) >> 4) + num_extra_mux_bits;
    cfg->final_offset = final_value;
    if ((status = range_check(error, "final_offset", cfg->final_offset, 0, 65535)) != SUBC_OK)
        return status;
    if (final_value >= cfg->rc_model_size)
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "The final_offset must be less than the rc_model_size.  Try increasing initial_xmit_delay.", 0, 0);
    final_scale = 8 * cfg->rc_model_size / (cfg->rc_model_size - final_value);
    if (final_scale > 63)
        warn_add(ctx->result, "A final scale value > than 63/8 may have undefined behavior on some implementations.  Try increasing initial_xmit_delay.");
    if (cfg->slice_height > 1)
        cfg->nfl_bpg_offset = (int)ceil((double)(cfg->first_line_bpg_ofs << SUBC_OFFSET_FRACTIONAL_BITS) / (cfg->slice_height - 1));
    else
        cfg->nfl_bpg_offset = 0;
    if (cfg->nfl_bpg_offset > 65535)
    {
        warn_add(ctx->result, "nfl_bpg_offset is too large for this slice height");
        invalid = 1;
    }
    if (cfg->slice_height > 2)
        cfg->nsl_bpg_offset = (int)ceil((double)(cfg->second_line_bpg_ofs << SUBC_OFFSET_FRACTIONAL_BITS) / (cfg->slice_height - 1));
    else
        cfg->nsl_bpg_offset = 0;
    if (cfg->nsl_bpg_offset > 65535)
    {
        warn_add(ctx->result, "nsl_bpg_offset is too large for this slice height");
        invalid = 1;
    }
    groups_total = groups_per_line * cfg->slice_height;
    cfg->slice_bpg_offset = (int)ceil((double)(1 << SUBC_OFFSET_FRACTIONAL_BITS) *
                (cfg->rc_model_size - cfg->initial_offset + num_extra_mux_bits)
                / (groups_total));
    if ((status = range_check(error, "slice_bpg_offset", cfg->slice_bpg_offset, 0, 65535)) != SUBC_OK)
        return status;

    if (cfg->slice_height == 1)
    {
        if (cfg->first_line_bpg_ofs > 0)
            return fail(error, SUBC_ERR_INVALID_CONFIG,
                        "For slice_height == 1, the FIRST_LINE_BPG_OFFSET must be 0", 0, 0);
    } else if (pixels_per_group * bits_per_pixel -
            ((double)(cfg->slice_bpg_offset + cfg->nfl_bpg_offset) / (1 << SUBC_OFFSET_FRACTIONAL_BITS)) < (1.0 + 5.0 * pixels_per_group))
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "The bits/pixel allocation for non-first lines is too low (<5.33bpp). Consider decreasing FIRST_LINE_BPG_OFFSET.", 0, 0);

    /* BEGIN scale_increment_interval fix */
    if (final_scale > 9)
    {
        cfg->scale_increment_interval = (int)((double)(1 << SUBC_OFFSET_FRACTIONAL_BITS) * cfg->final_offset /
                                            ((double)(final_scale - 9) * (cfg->nfl_bpg_offset + cfg->slice_bpg_offset + cfg->nsl_bpg_offset)));
        if (cfg->scale_increment_interval > 65535)
        {
            warn_add(ctx->result, "scale_increment_interval is too large for this slice height.");
            invalid = 1;
        }
    }
    else
        cfg->scale_increment_interval = 0;
    /* END scale_increment_interval fix */

    if (cfg->dsc_version_minor == 2 && (cfg->native_420 || cfg->native_422))
    {
        /* OPTIMIZED computation of rbsMin (MODEL NOTE MN_RBS_MIN) */
        max_offset = subc_compute_offset(cfg, pixels_per_group, groups_per_line,
                                         (int)(ceil((float)ctx->initial_delay / pixels_per_group)),
                                         ctx->first_line_bpg_ofs, ctx->second_line_bpg_ofs,
                                         ctx->initial_delay, ctx->bits_per_pixel);
        max_offset = SUBC_MAX(max_offset, subc_compute_offset(cfg, pixels_per_group, groups_per_line, groups_per_line,
                                        ctx->first_line_bpg_ofs, ctx->second_line_bpg_ofs,
                                        ctx->initial_delay, ctx->bits_per_pixel));
        max_offset = SUBC_MAX(max_offset, subc_compute_offset(cfg, pixels_per_group, groups_per_line, 2 * groups_per_line,
                                        ctx->first_line_bpg_ofs, ctx->second_line_bpg_ofs,
                                        ctx->initial_delay, ctx->bits_per_pixel));
        rbs_min = cfg->rc_model_size - ctx->initial_fullness_ofs + max_offset;
    } else { /* DSC 1.1 method */
        rbs_min = (int)(cfg->rc_model_size - ctx->initial_fullness_ofs + ((int)ceil(ctx->initial_delay * bits_per_pixel)) +
                        groups_per_line * ctx->first_line_bpg_ofs);
    }

    hrd_delay = (int)(ceil((double)rbs_min / bits_per_pixel));
    cfg->rcb_bits = (int)(ceil((double)hrd_delay * bits_per_pixel));
    cfg->initial_dec_delay = hrd_delay - cfg->initial_xmit_delay;
    if ((status = range_check(error, "initial_dec_delay", cfg->initial_dec_delay, 0, 65535)) != SUBC_OK)
        return status;

    *invalid_out = invalid;
    return SUBC_OK;
}

/* Reference compute_offset(), codec_main.c:616-641. */
int subc_compute_offset(const subc_dsc_cfg_t *cfg, int pixels_per_group, int groups_per_line, int grpcnt,
                        int first_line_bpg_ofs, int second_line_bpg_ofs,
                        int initial_delay, float bits_per_pixel)
{
    int offset = 0;
    int grpcnt_id;

    grpcnt_id = (int)ceil((float)initial_delay / pixels_per_group);
    if (grpcnt <= grpcnt_id)
        offset = (int)ceil(grpcnt * pixels_per_group * bits_per_pixel);
    else
        offset = (int)ceil(grpcnt_id * pixels_per_group * bits_per_pixel) -
                 (((grpcnt - grpcnt_id) * cfg->slice_bpg_offset) >> SUBC_OFFSET_FRACTIONAL_BITS);

    if (grpcnt <= groups_per_line)
        offset += grpcnt * first_line_bpg_ofs;
    else
        offset += groups_per_line * first_line_bpg_ofs -
                  (((grpcnt - groups_per_line) * cfg->nfl_bpg_offset) >> SUBC_OFFSET_FRACTIONAL_BITS);
    if (cfg->native_420)
    {
        if (grpcnt <= groups_per_line)
            offset -= (grpcnt * cfg->nsl_bpg_offset) >> SUBC_OFFSET_FRACTIONAL_BITS;
        else if (grpcnt <= 2 * groups_per_line)
            offset += (grpcnt - groups_per_line) * second_line_bpg_ofs -
                      ((groups_per_line * cfg->nsl_bpg_offset) >> SUBC_OFFSET_FRACTIONAL_BITS);
        else
            offset += (grpcnt - groups_per_line) * second_line_bpg_ofs -
                      (((grpcnt - groups_per_line) * cfg->nsl_bpg_offset) >> SUBC_OFFSET_FRACTIONAL_BITS);
    }
    return offset;
}

/* Reference Qp2Qlevel(), codec_main.c:816-844. */
subc_status_t subc_qp_to_qlevel(const subc_dsc_cfg_t *cfg, int qp, int cpnt,
                                int *qlevel, subc_error_t *error)
{
    const int *table;
    int size;

    if (!cfg || !qlevel)
        return fail(error, SUBC_ERR_ARGUMENT, "subc_qp_to_qlevel: null argument", 0, 0);
    if (qp < 0)
        return fail(error, SUBC_ERR_ARGUMENT, "qp must be non-negative", 0, 31);

    if (((cpnt % 3) == 0) || ((cfg->native_420) && (cpnt == 1)))
    {
        switch (cfg->bits_per_component)
        {
        case 8:    table = qlevel_luma_8bpc;  size = 16; break;
        case 10:   table = qlevel_luma_10bpc; size = 20; break;
        case 12:   table = qlevel_luma_12bpc; size = 24; break;
        case 14:   table = qlevel_luma_14bpc; size = 28; break;
        case 16:   table = qlevel_luma_16bpc; size = 32; break;
        default:   *qlevel = 0; return SUBC_OK; /* reference switch has no default */
        }
    } else {
        switch (cfg->bits_per_component)
        {
        case 8:    table = qlevel_chroma_8bpc;  size = 16; break;
        case 10:   table = qlevel_chroma_10bpc; size = 20; break;
        case 12:   table = qlevel_chroma_12bpc; size = 24; break;
        case 14:   table = qlevel_chroma_14bpc; size = 28; break;
        case 16:   table = qlevel_chroma_16bpc; size = 32; break;
        default:   *qlevel = 0; return SUBC_OK;
        }
    }
    if (qp >= size)
        /* The reference would index past the table (undefined). */
        return fail(error, SUBC_ERR_UNSUPPORTED, "qp exceeds the qlevel table size", 0, size - 1);
    *qlevel = table[qp];
    if ((cfg->dsc_version_minor == 2) && !cfg->convert_rgb) /* QP adjustment for YCbCr mode */
        *qlevel = SUBC_MAX(0, *qlevel - 1);
    return SUBC_OK;
}

/* Reference check_qp_for_overflow(), codec_main.c:860-892 (warning only). */
static subc_status_t check_qp_for_overflow(subc_dsc_cfg_t *cfg, int pixels_per_group,
                                           float bits_per_pixel,
                                           subc_pps_result_t *result, subc_error_t *error)
{
    double min_target_bpg;
    int p_mode_bits, max_bits;
    int cpnt, max_res_size;
    int cpnt_bit_depth[SUBC_NUM_COMPONENTS];
    int qlevel;

    for (cpnt = 0; cpnt < SUBC_NUM_COMPONENTS; ++cpnt)
        cpnt_bit_depth[cpnt] = (cfg->convert_rgb && (cpnt == 1 || cpnt == 2)) ?
                (cfg->bits_per_component + 1) : cfg->bits_per_component;

    min_target_bpg = pixels_per_group * bits_per_pixel -
            ((double)(cfg->slice_bpg_offset + cfg->nfl_bpg_offset) / (1 << SUBC_OFFSET_FRACTIONAL_BITS));

    /* MPP group when predicted size is 0 */
    p_mode_bits = 1; /* extra bit for luma prefix/ICH switch */
    for (cpnt = 0; cpnt < (cfg->native_422 ? 4 : 3); ++cpnt)
    {
        if (subc_qp_to_qlevel(cfg, cfg->rc_range_parameters[14].range_max_qp, cpnt, &qlevel, error) != SUBC_OK)
            return fail(error, SUBC_ERR_INVALID_CONFIG, "check_qp_for_overflow: qlevel lookup failed", 0, 0);
        max_res_size = cpnt_bit_depth[cpnt] - qlevel;
        p_mode_bits += max_res_size * 4; /* prefix + residuals */
    }

    /* Followed by predicted group (where predicted size is max size-1) */
    max_bits = p_mode_bits;
    p_mode_bits = 1;
    for (cpnt = 0; cpnt < (cfg->native_422 ? 4 : 3); ++cpnt)
    {
        if (subc_qp_to_qlevel(cfg, cfg->rc_range_parameters[14].range_max_qp, cpnt, &qlevel, error) != SUBC_OK)
            return fail(error, SUBC_ERR_INVALID_CONFIG, "check_qp_for_overflow: qlevel lookup failed", 0, 0);
        max_res_size = cpnt_bit_depth[cpnt] - qlevel - 1;
        p_mode_bits += 1 + max_res_size * 3; /* prefix (1bit) + residuals */
    }
    max_bits += p_mode_bits;
    if ((double)max_bits > min_target_bpg * 2)
        warn_add(result, "RC_MAXQP[14] will not guarantee RC model fullness will decrease in worst case and could cause a buffer overflow condition.");
    return SUBC_OK;
}

/* Reference generate_rc_parameters(), codec_main.c:904-1031. */
static subc_status_t generate_rc_parameters(subc_dsc_cfg_t *cfg, rc_context_t *ctx, subc_error_t *error)
{
    int qp_bpc_modifier;
    int i;
    int padding_pixels;
    int sw;
    const float bits_per_pixel = ctx->bits_per_pixel;
    const int bits_per_component = cfg->bits_per_component;
    const int native420 = cfg->native_420;
    const int native422 = cfg->native_422;
    const int use_yuv_input = ctx->use_yuv_input;
    const int dsc_version_minor = cfg->dsc_version_minor;
    subc_status_t status;

    qp_bpc_modifier = (bits_per_component - 8) * 2 - (use_yuv_input && (dsc_version_minor == 1));
    cfg->rc_quant_incr_limit0 = 11 + qp_bpc_modifier;
    cfg->rc_quant_incr_limit1 = 11 + qp_bpc_modifier;

    if (native422)
    {
        if (bits_per_pixel >= 16.0)
            cfg->initial_offset = 2048;
        else if (bits_per_pixel >= 14.0)
            cfg->initial_offset = 5632 - (int)((bits_per_pixel - 14.0) * 1792 + 0.5);
        else if (bits_per_pixel >= 12.0)
            cfg->initial_offset = 5632;
        else
            return fail(error, SUBC_ERR_INVALID_CONFIG,
                        "No auto-generated parameters available for bitsPerPixel < 6 in native 4:2:2 mode", 0, 0);
    }
    else /* 4:4:4 or simple 4:2:2 or native 4:2:0 */
    {
        if (bits_per_pixel >= 12.0)
            cfg->initial_offset = 2048;
        else if (bits_per_pixel >= 10.0)
            cfg->initial_offset = 5632 - (int)((bits_per_pixel - 10.0) * 1792 + 0.5);
        else if (bits_per_pixel >= 8.0)
            cfg->initial_offset = 6144 - (int)((bits_per_pixel - 8.0) * 256 + 0.5);
        else if (bits_per_pixel >= 6.0)
            cfg->initial_offset = 6144;
        else
            return fail(error, SUBC_ERR_INVALID_CONFIG,
                        "No auto-generated parameters available for bitsPerPixel < 6 in 4:4:4 mode (bitsPerPixel < 3 in native 4:2:0)", 0, 0);
    }
    cfg->initial_xmit_delay = (int)(4096.0 / bits_per_pixel + 0.5);

    sw = ((native422 || native420) ? (cfg->slice_width / 2) : cfg->slice_width);
    padding_pixels = ((sw % 3) ? (3 - (sw % 3)) : 0) * (cfg->initial_xmit_delay / sw);
    if (3 * bits_per_pixel >= ((cfg->initial_xmit_delay + 2) / 3) * (native422 ? 4 : 3) &&
        (((cfg->initial_xmit_delay + padding_pixels) % 3) == 1))
        cfg->initial_xmit_delay++;

    ctx->first_line_bpg_ofs = -1;  /* Auto generate */
    ctx->second_line_bpg_ofs = -1; /* Auto generate */
    ctx->initial_fullness_ofs = cfg->initial_offset;
    ctx->initial_delay = cfg->initial_xmit_delay;
    cfg->flatness_min_qp = 3 + qp_bpc_modifier;
    cfg->flatness_max_qp = 12 + qp_bpc_modifier;
    cfg->flatness_det_thresh = 2 << (bits_per_component - 8);
    /* The following two lines were added in 1.57e */
    if (native420)
        cfg->second_line_ofs_adj = 512;

    if ((bits_per_component - 8) / 2 > 2)
        /* The reference tables only cover 8/10/12 bpc; the reference would
         * read out of bounds for 14/16 bpc (rc_tables.h has [3] planes). */
        return fail(error, SUBC_ERR_UNSUPPORTED,
                    "auto RC parameters are only defined for 8/10/12 bits per component", 8, 12);

    for (i = 0; i < 15; ++i)
    {
        int idx;
        const char (*min_table)[SUBC_RC_QP_ROW];
        const char (*max_table)[SUBC_RC_QP_ROW];

        if (native420)
        {
            static const int ofs_und4[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -12, -12, -12, -12 };
            static const int ofs_und5[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -10, -12, -12, -12 };
            static const int ofs_und6[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -10, -12, -12, -12 };
            static const int ofs_und8[] = { 10, 8, 6, 4, 2, 0, -2, -4, -6, -8, -10, -10, -12, -12, -12 };
            idx = (int)(bits_per_pixel - 8.0);
            min_table = minqp420_8b; max_table = maxqp420_8b;
            if ((bits_per_component - 8) / 2 == 1) { min_table = minqp420_10b; max_table = maxqp420_10b; }
            if ((bits_per_component - 8) / 2 == 2) { min_table = minqp420_12b; max_table = maxqp420_12b; }
            if ((status = rc_qp_table_value(min_table, i, idx, &cfg->rc_range_parameters[i].range_min_qp, error)) != SUBC_OK)
                return status;
            if ((status = rc_qp_table_value(max_table, i, idx, &cfg->rc_range_parameters[i].range_max_qp, error)) != SUBC_OK)
                return status;
            if (bits_per_pixel <= 8.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und4[i];
            else if (bits_per_pixel <= 10.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und4[i] + (int)(0.5 * (bits_per_pixel - 8.0) * (ofs_und5[i] - ofs_und4[i]) + 0.5);
            else if (bits_per_pixel <= 12.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und5[i] + (int)(0.5 * (bits_per_pixel - 10.0) * (ofs_und6[i] - ofs_und5[i]) + 0.5);
            else if (bits_per_pixel <= 16.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und6[i] + (int)(0.25 * (bits_per_pixel - 12.0) * (ofs_und8[i] - ofs_und6[i]) + 0.5);
            else
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und8[i];
        }
        else if (native422)
        {
            static const int ofs_und6[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -12, -12, -12, -12 };
            static const int ofs_und7[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -10, -12, -12, -12 };
            static const int ofs_und10[] = { 10, 8, 6, 4, 2, 0, -2, -4, -6, -8, -10, -10, -12, -12, -12 };

            idx = (int)(bits_per_pixel - 12.0);
            min_table = minqp422_8b; max_table = maxqp422_8b;
            if ((bits_per_component - 8) / 2 == 1) { min_table = minqp422_10b; max_table = maxqp422_10b; }
            if ((bits_per_component - 8) / 2 == 2) { min_table = minqp422_12b; max_table = maxqp422_12b; }
            if ((status = rc_qp_table_value(min_table, i, idx, &cfg->rc_range_parameters[i].range_min_qp, error)) != SUBC_OK)
                return status;
            if ((status = rc_qp_table_value(max_table, i, idx, &cfg->rc_range_parameters[i].range_max_qp, error)) != SUBC_OK)
                return status;
            if (bits_per_pixel <= 12.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und6[i];
            else if (bits_per_pixel <= 14.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und6[i] + (int)((bits_per_pixel - 12.0) * (ofs_und7[i] - ofs_und6[i]) / 2.0 + 0.5);
            else if (bits_per_pixel <= 16.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und7[i];
            else if (bits_per_pixel <= 20.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und7[i] + (int)((bits_per_pixel - 16.0) * (ofs_und10[i] - ofs_und7[i]) / 4.0 + 0.5);
            else
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und10[i];
        }
        else
        {
            static const int ofs_und6[] = { 0, -2, -2, -4, -6, -6, -8, -8, -8, -10, -10, -12, -12, -12, -12 };
            static const int ofs_und8[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -10, -12, -12, -12 };
            static const int ofs_und12[] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -10, -12, -12, -12 };
            static const int ofs_und15[] = { 10, 8, 6, 4, 2, 0, -2, -4, -6, -8, -10, -10, -12, -12, -12 };

            idx = (int)(2 * (bits_per_pixel - 6.0));
            min_table = minqp444_8b; max_table = maxqp444_8b;
            if ((bits_per_component - 8) / 2 == 1) { min_table = minqp444_10b; max_table = maxqp444_10b; }
            if ((bits_per_component - 8) / 2 == 2) { min_table = minqp444_12b; max_table = maxqp444_12b; }
            {
                int min_qp, max_qp;
                if ((status = rc_qp_table_value(min_table, i, idx, &min_qp, error)) != SUBC_OK)
                    return status;
                if ((status = rc_qp_table_value(max_table, i, idx, &max_qp, error)) != SUBC_OK)
                    return status;
                cfg->rc_range_parameters[i].range_min_qp = SUBC_MAX(0, min_qp - (use_yuv_input && (dsc_version_minor == 1)));
                cfg->rc_range_parameters[i].range_max_qp = SUBC_MAX(0, max_qp - (use_yuv_input && (dsc_version_minor == 1)));
            }
            if (bits_per_pixel <= 6.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und6[i];
            else if (bits_per_pixel <= 8.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und6[i] + (int)(0.5 * (bits_per_pixel - 6.0) * (ofs_und8[i] - ofs_und6[i]) + 0.5);
            else if (bits_per_pixel <= 12.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und8[i];
            else if (bits_per_pixel <= 15.0)
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und12[i] + (int)((bits_per_pixel - 12.0) * (ofs_und15[i] - ofs_und12[i]) / 3.0 + 0.5);
            else
                cfg->rc_range_parameters[i].range_bpg_offset = ofs_und15[i];
        }
        /* The following code was added in 1.57g (parameter sanity check) */
        if ((status = range_check(error, "range_max_qp", cfg->rc_range_parameters[i].range_max_qp,
                                  0, 15 + 2 * (bits_per_component - 8))) != SUBC_OK)
            return status;
        if (dsc_version_minor == 1 && use_yuv_input == 1 &&
            cfg->rc_range_parameters[i].range_max_qp > 12 + 2 * (bits_per_component - 8))
            return fail(error, SUBC_ERR_INVALID_CONFIG,
                        "In DSC 1.1 mode with YCbCr, the max QP for range must be limited", 0, 0);
    }
    return SUBC_OK;
}

/* Reference set_defaults(), codec_main.c:222-300 (configuration subset). */
void subc_config_set_defaults(subc_config_input_t *input)
{
    static const int default_rcofs[15] = { 2, 0, 0, -2, -4, -6, -8, -8, -8, -10, -10, -12, -12, -12, -12 };
    static const int default_minqp[15] = { 0, 0, 1, 1, 3, 3, 3, 3, 3, 3, 5, 5, 5, 7, 13 };
    static const int default_maxqp[15] = { 4, 4, 5, 6, 7, 7, 7, 8, 9, 10, 11, 12, 13, 13, 15 };
    static const int default_threshold[14] = { 896, 1792, 2688, 3584, 4480, 5376, 6272, 6720, 7168, 7616, 7744, 7872, 8000, 8064 };
    int i;

    memset(input, 0, sizeof(*input));
    input->rc_model_size = 8192;
    input->bits_per_pixel = 8.0f;
    input->bits_per_component = 8;
    input->enable_422 = 0;
    input->simple_422 = 0;
    input->bp_enable = 1;
    input->initial_fullness_ofs = 6144;
    input->initial_delay = 170;
    input->first_line_bpg_ofs = -1;
    input->slice_width = 0;
    input->slice_height = 0;
    input->use_yuv_input = 0;
    input->bit_depth_conv_rounding = 0;
    input->line_buffer_bpc = 9;
    input->enable_vbr = 0;
    input->native_420 = 0;
    input->native_422 = 0;
    input->second_line_bpg_ofs = -1;
    input->second_line_ofs_adj = 0;
    input->dsc_version_minor = 2;
    input->tgt_offset_hi = 3;
    input->tgt_offset_lo = 3;
    input->rc_edge_factor = 6;
    input->quant_incr_limit0 = 11;
    input->quant_incr_limit1 = 11;
    input->flatness_min_qp = 3;
    input->flatness_max_qp = 12;
    input->flatness_det_thresh = 2;
    input->full_ich_err_precision = 0;
    input->pic_width = 1920;  /* Default for YUV input */
    input->pic_height = 1080;
    input->auto_slice_height_algorithm = 0;
    input->generate_rc_parameters = 0;
    for (i = 0; i < 15; ++i)
    {
        input->rc_offset[i] = default_rcofs[i];
        input->rc_min_qp[i] = default_minqp[i];
        input->rc_max_qp[i] = default_maxqp[i];
        if (i < 14)
            input->rc_buf_thresh[i] = default_threshold[i];
    }
}

/* Reference populate_pps(), codec_main.c:1047-1260. */
subc_status_t subc_populate_pps(const subc_config_input_t *input,
                                subc_pps_result_t *result,
                                subc_error_t *error)
{
    subc_dsc_cfg_t *cfg;
    int target_bpp_x16;
    int prev_min_qp, prev_max_qp, prev_thresh, prev_offset;
    int i;
    int pixels_per_group, num_ssps;
    int simple_422;
    int sliceh;
    rc_context_t ctx;
    subc_status_t status;

    if (!input || !result)
        return fail(error, SUBC_ERR_ARGUMENT, "subc_populate_pps: null argument", 0, 0);
    cfg = &result->cfg;
    memset(cfg, 0, sizeof(*cfg));
    result->warning_count = 0;

    memset(&ctx, 0, sizeof(ctx));
    ctx.bits_per_pixel = input->bits_per_pixel;
    ctx.use_yuv_input = input->use_yuv_input;
    ctx.first_line_bpg_ofs = input->first_line_bpg_ofs;
    ctx.second_line_bpg_ofs = input->second_line_bpg_ofs;
    ctx.initial_fullness_ofs = input->initial_fullness_ofs;
    ctx.initial_delay = input->initial_delay;
    ctx.result = result;

    cfg->native_420 = input->native_420;
    cfg->native_422 = input->native_422;
    if (cfg->native_422 && cfg->native_420)
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "NATIVE_420 and NATIVE_422 modes cannot both be enabled at the same time", 0, 0);

    cfg->dsc_version_minor = input->dsc_version_minor;
    cfg->full_ich_err_precision = input->full_ich_err_precision;
    if (input->dsc_version_minor == 1 && input->full_ich_err_precision)
        return fail(error, SUBC_ERR_INVALID_CONFIG,
                    "Alternate ICH selection only supported in DSC 1.2 mode", 0, 0);
    cfg->second_line_ofs_adj = (input->dsc_version_minor == 1) ? 0 : input->second_line_ofs_adj;
    /* The reference only range-checks pic_width/pic_height when function==3
     * prints the PPS (codec_main.c:1069-1072); the checks themselves apply. */
    if ((status = range_check(error, "pic_width", input->pic_width, 1, 65535)) != SUBC_OK)
        return status;
    if ((status = range_check(error, "pic_height", input->pic_height, 1, 65535)) != SUBC_OK)
        return status;
    cfg->pic_width = input->pic_width;
    cfg->pic_height = input->pic_height;
    simple_422 = input->simple_422 || input->enable_422; /* codec_main.c:1348 */
    cfg->simple_422 = simple_422;
    if ((status = range_check(error, "simple_422", cfg->simple_422, 0, 1)) != SUBC_OK)
        return status;
    cfg->bits_per_component = input->bits_per_component;
    cfg->rcb_bits = 0;
    if (input->dsc_version_minor == 1) /* DSC 1.1 */
    {
        cfg->linebuf_depth = input->line_buffer_bpc;
        if ((status = range_check(error, "linebuf_depth", cfg->linebuf_depth, 8, 13)) != SUBC_OK)
            return status;
        if (cfg->bits_per_component != 8 && cfg->bits_per_component != 10 && cfg->bits_per_component != 12)
            return fail(error, SUBC_ERR_INVALID_CONFIG, "bits_per_component must be either 8, 10, or 12", 0, 0);
    }
    else /* DSC 1.2 */
    {
        cfg->linebuf_depth = input->line_buffer_bpc;
        if ((status = range_check(error, "linebuf_depth", cfg->linebuf_depth, 8, 16)) != SUBC_OK)
            return status;
        if (cfg->bits_per_component != 8 && cfg->bits_per_component != 10 && cfg->bits_per_component != 12 &&
            cfg->bits_per_component != 14 && cfg->bits_per_component != 16)
            return fail(error, SUBC_ERR_INVALID_CONFIG, "bits_per_component must be either 8, 10, 12, 14, or 16", 0, 0);
    }

    /* Removed from PPS in v1.44: */
    cfg->very_flat_qp = 1 + (2 * (cfg->bits_per_component - 8));
    cfg->somewhat_flat_qp_delta = 4;
    cfg->somewhat_flat_qp_thresh = 7 + (2 * (cfg->bits_per_component - 8));
    if (cfg->bits_per_component <= 10)
        cfg->mux_word_size = 48;
    else
        cfg->mux_word_size = 64; /* 16bpc needs some minor syntax modifications to ensure this works */

    cfg->convert_rgb = !input->use_yuv_input;
    cfg->rc_tgt_offset_hi = input->tgt_offset_hi;
    if ((status = range_check(error, "rc_tgt_offset_hi", cfg->rc_tgt_offset_hi, 0, 15)) != SUBC_OK)
        return status;
    cfg->rc_tgt_offset_lo = input->tgt_offset_lo;
    if ((status = range_check(error, "rc_tgt_offset_lo", cfg->rc_tgt_offset_lo, 0, 15)) != SUBC_OK)
        return status;
    target_bpp_x16 = (int)(ctx.bits_per_pixel * 16 + 0.5);
    cfg->bits_per_pixel = target_bpp_x16;

    if ((status = range_check(error, "bits_per_pixel (*16)", target_bpp_x16, 96, 1023)) != SUBC_OK)
        return status;

    cfg->rc_edge_factor = input->rc_edge_factor;
    if ((status = range_check(error, "rc_edge_factor", cfg->rc_edge_factor, 0, 15)) != SUBC_OK)
        return status;
    if (input->rc_edge_factor < 2)
        warn_add(result, "The rate control will not work as designed with rc_edge_factor < 2.");
    cfg->rc_quant_incr_limit1 = input->quant_incr_limit1;
    if ((status = range_check(error, "rc_quant_incr_limit1", cfg->rc_quant_incr_limit1, 0, 31)) != SUBC_OK)
        return status;
    cfg->rc_quant_incr_limit0 = input->quant_incr_limit0;
    if ((status = range_check(error, "rc_quant_incr_limit0", cfg->rc_quant_incr_limit0, 0, 31)) != SUBC_OK)
        return status;
    prev_min_qp = input->rc_min_qp[0];
    prev_max_qp = input->rc_max_qp[0];
    prev_thresh = input->rc_buf_thresh[0];
    prev_offset = input->rc_offset[0];
    /* The following line was added in v1.57g: */
    for (i = 0; i < SUBC_NUM_BUF_RANGES; ++i)
    {
        if (!input->generate_rc_parameters)
        {
            cfg->rc_range_parameters[i].range_bpg_offset = input->rc_offset[i];
            if ((status = range_check(error, "range_bpg_offset", cfg->rc_range_parameters[i].range_bpg_offset, -32, 31)) != SUBC_OK)
                return status;
            if ((i > 0) && (prev_offset < input->rc_offset[i]))
                warn_add(result, "The RC_OFFSET values should not increase as the range increases");
            cfg->rc_range_parameters[i].range_max_qp = input->rc_max_qp[i];
            if ((status = range_check(error, "range_max_qp", cfg->rc_range_parameters[i].range_max_qp,
                                      0, 15 + 2 * (input->bits_per_component - 8))) != SUBC_OK)
                return status;
            if (input->dsc_version_minor == 1 && input->use_yuv_input == 1 &&
                cfg->rc_range_parameters[i].range_max_qp > 12 + 2 * (input->bits_per_component - 8))
                return fail(error, SUBC_ERR_INVALID_CONFIG,
                            "In DSC 1.1 mode with YCbCr, the max QP for range must be limited", 0, 0);
            if ((i > 0) && (prev_max_qp > input->rc_max_qp[i]))
                warn_add(result, "The RC_MAX_QP values should not decrease as the range increases");
            cfg->rc_range_parameters[i].range_min_qp = input->rc_min_qp[i];
            if ((status = range_check(error, "range_min_qp", cfg->rc_range_parameters[i].range_min_qp,
                                      0, 15 + 2 * (input->bits_per_component - 8))) != SUBC_OK)
                return status;
            if ((i > 0) && (prev_min_qp > input->rc_min_qp[i]))
                warn_add(result, "The RC_MIN_QP values should not decrease as the range increases");
        }
        if (i < SUBC_NUM_BUF_RANGES - 1)
        {
            cfg->rc_buf_thresh[i] = input->rc_buf_thresh[i];
            if ((status = range_check(error, "rc_buf_thresh", cfg->rc_buf_thresh[i], 0, input->rc_model_size)) != SUBC_OK)
                return status;
            if (cfg->rc_buf_thresh[i] & 0x3f)
                return fail(error, SUBC_ERR_INVALID_CONFIG, "All rc_buf_thresh must be evenly divisible by 64", 0, 0);
            if ((i > 0) && (prev_thresh > input->rc_buf_thresh[i]))
                warn_add(result, "The RC_BUF_THRESH values should not decrease as the range increases");
            prev_thresh = input->rc_buf_thresh[i];
        }
        prev_min_qp = input->rc_min_qp[i];
        prev_max_qp = input->rc_max_qp[i];
        prev_offset = input->rc_offset[i];
    }
    cfg->rc_model_size = input->rc_model_size;
    if ((status = range_check(error, "rc_model_size", cfg->rc_model_size, 0, 65535)) != SUBC_OK)
        return status;
    cfg->initial_xmit_delay = input->initial_delay;
    if ((status = range_check(error, "initial_xmit_delay", cfg->initial_xmit_delay, 0, 1023)) != SUBC_OK)
        return status;
    cfg->block_pred_enable = input->bp_enable;
    if ((status = range_check(error, "block_pred_enable", cfg->block_pred_enable, 0, 1)) != SUBC_OK)
        return status;
    cfg->initial_offset = input->initial_fullness_ofs;
    if ((status = range_check(error, "initial_offset", cfg->initial_offset, 0, input->rc_model_size)) != SUBC_OK)
        return status;
    cfg->xstart = 0;
    cfg->ystart = 0;
    cfg->flatness_min_qp = input->flatness_min_qp;
    if ((status = range_check(error, "flatness_min_qp", cfg->flatness_min_qp, 0, 31)) != SUBC_OK)
        return status;
    cfg->flatness_max_qp = input->flatness_max_qp;
    if ((status = range_check(error, "flatness_max_qp", cfg->flatness_max_qp, 0, 31)) != SUBC_OK)
        return status;
    cfg->flatness_det_thresh = input->flatness_det_thresh;
    if (cfg->rc_model_size <= cfg->initial_offset)
        return fail(error, SUBC_ERR_INVALID_CONFIG, "INITIAL_OFFSET must be less than RC_MODEL_SIZE", 0, 0);
    cfg->initial_scale_value = 8 * cfg->rc_model_size / (cfg->rc_model_size - cfg->initial_offset);
    if ((status = range_check(error, "initial_scale_value", cfg->initial_scale_value, 0, 63)) != SUBC_OK)
        return status;
    cfg->vbr_enable = input->enable_vbr;
    if ((status = range_check(error, "vbr_enable", cfg->vbr_enable, 0, 1)) != SUBC_OK)
        return status;

    /* Compute rate buffer size for auto mode */
    if (cfg->native_422)
    {
        num_ssps = 4;
        pixels_per_group = 3;
    }
    else {
        num_ssps = 3;
        pixels_per_group = 3;
    }

    /* Compute slice dimensions */
    result->slice_width = (input->slice_width ? input->slice_width : cfg->pic_width);
    sliceh = (input->slice_height ? input->slice_height : cfg->pic_height);

    cfg->slice_width = result->slice_width;
    if ((status = range_check(error, "slice_width", cfg->slice_width, 1, 65535)) != SUBC_OK)
        return status;
    cfg->slice_height = sliceh;
    if ((status = range_check(error, "slice_height", cfg->slice_height, 1, 65535)) != SUBC_OK)
        return status;

    if (input->generate_rc_parameters)
    {
        status = generate_rc_parameters(cfg, &ctx, error);
        if (status != SUBC_OK)
            return status;
    }

    if (!input->slice_height) /* Auto-detect optimal size height */
    {
        if (input->auto_slice_height_algorithm)
        {
            int candidate_sliceh = 0;
            int num_padding_lines;
            int found = 0;
            for (num_padding_lines = 0; num_padding_lines < cfg->pic_height && !found; num_padding_lines++)
            {
                /* The following line was changed in 1.57f: i < pic_height ==> i <= pic_height */
                for (i = 96; i <= cfg->pic_height; i += 1 + cfg->native_420)
                {
                    if (input->auto_slice_height_algorithm == 1)
                        candidate_sliceh = i;
                    else /* Slice height algorithm = 2 */
                    {
                        candidate_sliceh = cfg->pic_height + 96 - i;
                        if (cfg->native_420 && (cfg->pic_height & 1))
                            candidate_sliceh--;
                    }
                    if ((cfg->pic_height % candidate_sliceh) == num_padding_lines)
                    {
                        char message[SUBC_MESSAGE_SIZE];
                        int invalid = 0;
                        snprintf(message, sizeof(message), "Trying slice height = %d (%d padding lines required)",
                                 candidate_sliceh, num_padding_lines);
                        warn_add(result, message);
                        sliceh = cfg->slice_height = candidate_sliceh;
                        status = compute_rc_parameters(cfg, pixels_per_group, num_ssps, &ctx, &invalid, error);
                        if (status != SUBC_OK)
                            return status; /* reference UErr(): fatal even while searching */
                        if (!invalid)
                        {
                            found = 1;
                            break;
                        }
                    }
                }
            }
            if (!found)
                return fail(error, SUBC_ERR_INVALID_CONFIG, "Could not find valid PPS for any slice height", 0, 0);
        }
        else
        { /* Original slice height determination algorithm */
            while (sliceh)
            {
                int invalid = 0;
                status = compute_rc_parameters(cfg, pixels_per_group, num_ssps, &ctx, &invalid, error);
                if (status != SUBC_OK)
                    return status; /* reference UErr(): fatal */
                if (invalid)
                {
                    char message[SUBC_MESSAGE_SIZE];
                    snprintf(message, sizeof(message), "PPS was not valid for slice height = %d, trying smaller slice_height",
                             sliceh);
                    warn_add(result, message);
                    sliceh = (sliceh + 1) >> 1;
                    if (cfg->native_420) /* Add one if new slice height is odd */
                        sliceh = sliceh + (sliceh & 1);
                    cfg->slice_height = sliceh;
                }
                else
                    break;
            }
            if (!sliceh)
                return fail(error, SUBC_ERR_INVALID_CONFIG, "Could not find valid PPS for any slice height.", 0, 0);
        }
    }
    else
    {
        int invalid = 0;
        status = compute_rc_parameters(cfg, pixels_per_group, num_ssps, &ctx, &invalid, error);
        if (status != SUBC_OK)
            return status;
        if (invalid)
            return fail(error, SUBC_ERR_INVALID_CONFIG,
                        "One or more PPS parameters exceeded their allowed bit depth.", 0, 0);
    }
    result->slice_height = cfg->slice_height;
    check_qp_for_overflow(cfg, pixels_per_group, ctx.bits_per_pixel, result, error); /* codec_main.c:1259 */
    return SUBC_OK;
}

/* Reference putbits(), dsc_utils.c:81-101. */
static subc_status_t putbits(int val, int size, uint8_t *buf, int *bit_count, subc_error_t *error)
{
    int i;
    int curbit;
    int bitcntmod8;
    int bufidx;

    if (size > 32)
        return fail(error, SUBC_ERR_ARGUMENT, "putbits supports max of 32 bits", 0, 32);
    for (i = size - 1; i >= 0; --i)
    {
        bitcntmod8 = (*bit_count) % 8;
        bufidx = (*bit_count) >> 3;
        curbit = (val >> i) & 1;
        if (bitcntmod8 == 0)
            buf[bufidx] = 0; /* Zero current byte */
        if (curbit)
            buf[bufidx] |= (uint8_t)(1 << (7 - bitcntmod8));
        (*bit_count)++;
    }
    return SUBC_OK;
}

/* Reference getbits(), dsc_utils.c:109-138. */
static int getbits(int size, const uint8_t *buf, int *bit_count, int sign_extend)
{
    int i;
    int outval = 0;
    int bitcntmod8;
    int bufidx;
    int bit;
    int sign = 0;

    if (size == 0)
        return 0;
    for (i = 0; i < size; ++i)
    {
        bitcntmod8 = (*bit_count) % 8;
        bufidx = (*bit_count) >> 3;
        bit = buf[bufidx] >> (7 - bitcntmod8);
        bit &= 1;
        if (i == 0)
            sign = bit;
        outval = (outval << 1) | bit;
        (*bit_count)++;
    }
    if (sign_extend && sign)
    {
        int mask;
        mask = (1 << size) - 1;
        outval |= (~mask);
    }
    return outval;
}

/* Reference write_pps(), dsc_utils.c:514-595. */
subc_status_t subc_write_pps(uint8_t buf[SUBC_PPS_SIZE], const subc_dsc_cfg_t *cfg, subc_error_t *error)
{
    int nbits = 0;
    int i;
    subc_status_t status = SUBC_OK;

#define SUBC_PUTBITS(v, n) do { if (status == SUBC_OK) status = putbits((v), (n), buf, &nbits, error); } while (0)
    if (!buf || !cfg)
        return fail(error, SUBC_ERR_ARGUMENT, "subc_write_pps: null argument", 0, 0);
    /* Every reference caller zeroes the buffer first (codec_main.c:1370,
     * dsc_utils.c:700); do it here so bytes past the last field are
     * deterministic for any caller. */
    memset(buf, 0, SUBC_PPS_SIZE);

    SUBC_PUTBITS(1, 4); /* dsc_version_major */
    SUBC_PUTBITS(cfg->dsc_version_minor, 4);
    SUBC_PUTBITS(cfg->pps_identifier, 8);
    SUBC_PUTBITS(0, 8); /* reserved */
    SUBC_PUTBITS(cfg->bits_per_component, 4);
    SUBC_PUTBITS(cfg->linebuf_depth, 4);
    SUBC_PUTBITS(0, 2); /* reserved */
    SUBC_PUTBITS(cfg->block_pred_enable, 1);
    SUBC_PUTBITS(cfg->convert_rgb, 1);
    SUBC_PUTBITS(cfg->simple_422, 1);
    SUBC_PUTBITS(cfg->vbr_enable, 1);
    SUBC_PUTBITS(cfg->bits_per_pixel, 10);
    SUBC_PUTBITS(cfg->pic_height, 16);
    SUBC_PUTBITS(cfg->pic_width, 16);
    SUBC_PUTBITS(cfg->slice_height, 16);
    SUBC_PUTBITS(cfg->slice_width, 16);
    SUBC_PUTBITS(cfg->chunk_size, 16);
    SUBC_PUTBITS(0, 6); /* reserved */
    SUBC_PUTBITS(cfg->initial_xmit_delay, 10);
    SUBC_PUTBITS(cfg->initial_dec_delay, 16);
    SUBC_PUTBITS(0, 10); /* reserved */
    SUBC_PUTBITS(cfg->initial_scale_value, 6);
    SUBC_PUTBITS(cfg->scale_increment_interval, 16);
    SUBC_PUTBITS(0, 4); /* reserved */
    SUBC_PUTBITS(cfg->scale_decrement_interval, 12);
    SUBC_PUTBITS(0, 11); /* reserved */
    SUBC_PUTBITS(cfg->first_line_bpg_ofs, 5);
    SUBC_PUTBITS(cfg->nfl_bpg_offset, 16);
    SUBC_PUTBITS(cfg->slice_bpg_offset, 16);
    SUBC_PUTBITS(cfg->initial_offset, 16);
    SUBC_PUTBITS(cfg->final_offset, 16);
    SUBC_PUTBITS(0, 3); /* reserved */
    SUBC_PUTBITS(cfg->flatness_min_qp, 5);
    SUBC_PUTBITS(0, 3); /* reserved */
    SUBC_PUTBITS(cfg->flatness_max_qp, 5);

    /* RC parameter set */
    SUBC_PUTBITS(cfg->rc_model_size, 16);
    SUBC_PUTBITS(0, 4); /* reserved */
    SUBC_PUTBITS(cfg->rc_edge_factor, 4);
    SUBC_PUTBITS(0, 3); /* reserved */
    SUBC_PUTBITS(cfg->rc_quant_incr_limit0, 5);
    SUBC_PUTBITS(0, 3); /* reserved */
    SUBC_PUTBITS(cfg->rc_quant_incr_limit1, 5);
    SUBC_PUTBITS(cfg->rc_tgt_offset_hi, 4);
    SUBC_PUTBITS(cfg->rc_tgt_offset_lo, 4);

    for (i = 0; i < 14; ++i)
        SUBC_PUTBITS(cfg->rc_buf_thresh[i] >> 6, 8);
    for (i = 0; i < 15; ++i)
    {
        SUBC_PUTBITS(cfg->rc_range_parameters[i].range_min_qp, 5);
        SUBC_PUTBITS(cfg->rc_range_parameters[i].range_max_qp, 5);
        SUBC_PUTBITS(cfg->rc_range_parameters[i].range_bpg_offset, 6);
    }
    /* DSC 1.2 bits */
    if (cfg->dsc_version_minor == 2)
    {
        SUBC_PUTBITS(0, 6); /* Reserved */
        SUBC_PUTBITS(cfg->native_420, 1);
        SUBC_PUTBITS(cfg->native_422, 1);
        SUBC_PUTBITS(0, 3); /* Reserved (ignored) */
        SUBC_PUTBITS(cfg->second_line_bpg_ofs, 5);
        SUBC_PUTBITS(cfg->nsl_bpg_offset, 16);
        SUBC_PUTBITS(cfg->second_line_ofs_adj, 16);
    }
#undef SUBC_PUTBITS
    if (status == SUBC_OK && nbits > SUBC_PPS_SIZE * 8)
        return fail(error, SUBC_ERR_BOUNDS, "PPS exceeds 128 bytes", 0, SUBC_PPS_SIZE);
    return status;
}

/* Reference parse_pps(), dsc_utils.c:404-499. */
subc_status_t subc_parse_pps(const uint8_t buf[SUBC_PPS_SIZE], subc_dsc_cfg_t *cfg, subc_error_t *error)
{
    int nbits = 0;
    int i;

    if (!buf || !cfg)
        return fail(error, SUBC_ERR_ARGUMENT, "subc_parse_pps: null argument", 0, 0);
    memset(cfg, 0, sizeof(*cfg));

    if (getbits(4, buf, &nbits, 0) != 1)
        return fail(error, SUBC_ERR_PARSE, "PPS parser: Expected dsc_version_major=1", 0, 0);
    cfg->dsc_version_minor = getbits(4, buf, &nbits, 0);
    cfg->pps_identifier = getbits(8, buf, &nbits, 0);
    getbits(8, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->bits_per_component = getbits(4, buf, &nbits, 0);
    if (cfg->bits_per_component == 0)
        cfg->bits_per_component = 16;
    cfg->linebuf_depth = getbits(4, buf, &nbits, 0);
    if (cfg->linebuf_depth == 0)
        cfg->linebuf_depth = 16;
    getbits(2, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->block_pred_enable = getbits(1, buf, &nbits, 0);
    cfg->convert_rgb = getbits(1, buf, &nbits, 0);
    cfg->simple_422 = getbits(1, buf, &nbits, 0); /* enable_422 */
    cfg->vbr_enable = getbits(1, buf, &nbits, 0);
    cfg->bits_per_pixel = getbits(10, buf, &nbits, 0);
    cfg->pic_height = getbits(16, buf, &nbits, 0);
    cfg->pic_width = getbits(16, buf, &nbits, 0);
    cfg->slice_height = getbits(16, buf, &nbits, 0);
    cfg->slice_width = getbits(16, buf, &nbits, 0);
    cfg->chunk_size = getbits(16, buf, &nbits, 0);
    getbits(6, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->initial_xmit_delay = getbits(10, buf, &nbits, 0);
    cfg->initial_dec_delay = getbits(16, buf, &nbits, 0);
    getbits(10, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->initial_scale_value = getbits(6, buf, &nbits, 0);
    cfg->scale_increment_interval = getbits(16, buf, &nbits, 0);
    getbits(4, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->scale_decrement_interval = getbits(12, buf, &nbits, 0);
    getbits(11, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->first_line_bpg_ofs = getbits(5, buf, &nbits, 0);
    cfg->nfl_bpg_offset = getbits(16, buf, &nbits, 0);
    cfg->slice_bpg_offset = getbits(16, buf, &nbits, 0);
    cfg->initial_offset = getbits(16, buf, &nbits, 0);
    cfg->final_offset = getbits(16, buf, &nbits, 0);
    getbits(3, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->flatness_min_qp = getbits(5, buf, &nbits, 0);
    getbits(3, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->flatness_max_qp = getbits(5, buf, &nbits, 0);

    /* RC parameter set */
    cfg->rc_model_size = getbits(16, buf, &nbits, 0);
    getbits(4, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->rc_edge_factor = getbits(4, buf, &nbits, 0);
    getbits(3, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->rc_quant_incr_limit0 = getbits(5, buf, &nbits, 0);
    getbits(3, buf, &nbits, 0); /* Reserved (ignored) */
    cfg->rc_quant_incr_limit1 = getbits(5, buf, &nbits, 0);
    cfg->rc_tgt_offset_hi = getbits(4, buf, &nbits, 0);
    cfg->rc_tgt_offset_lo = getbits(4, buf, &nbits, 0);
    for (i = 0; i < 14; ++i)
        cfg->rc_buf_thresh[i] = getbits(8, buf, &nbits, 0) * 64;
    for (i = 0; i < 15; ++i)
    {
        cfg->rc_range_parameters[i].range_min_qp = getbits(5, buf, &nbits, 0);
        cfg->rc_range_parameters[i].range_max_qp = getbits(5, buf, &nbits, 0);
        cfg->rc_range_parameters[i].range_bpg_offset = getbits(6, buf, &nbits, 1);
    }

    /* DSC 1.2 bits */
    if (cfg->dsc_version_minor == 2)
    {
        getbits(6, buf, &nbits, 0); /* Reserved (ignored) */
        cfg->native_420 = getbits(1, buf, &nbits, 0);
        cfg->native_422 = getbits(1, buf, &nbits, 0);
        getbits(3, buf, &nbits, 0); /* Reserved (ignored) */
        cfg->second_line_bpg_ofs = getbits(5, buf, &nbits, 0);
        cfg->nsl_bpg_offset = getbits(16, buf, &nbits, 0);
        cfg->second_line_ofs_adj = getbits(16, buf, &nbits, 0);
    } else { /* DSC 1.1 mode */
        cfg->native_420 = 0;
        cfg->native_422 = 0;
        cfg->second_line_bpg_ofs = 0;
        cfg->nsl_bpg_offset = 0;
        cfg->second_line_ofs_adj = 0;
    }
    return SUBC_OK;
}
