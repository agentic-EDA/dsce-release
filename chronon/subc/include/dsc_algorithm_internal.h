/***************************************************************************
*    Copyright (c) 2013-2016, Broadcom Ltd.
*    All rights reserved.
*
*  Statement regarding contribution of copyrighted materials to VESA:
*
*  This code is owned by Broadcom Limited and is contributed to VESA
*  for inclusion and use in its VESA Display Stream Compression specification.
*  Accordingly, VESA is hereby granted a worldwide, perpetual, non-exclusive
*  license to revise, modify and create derivative works to this code and
*  VESA shall own all right, title and interest in and to any derivative 
*  works authored by VESA.
*
*  Terms and Conditions
*
*  Without limiting the foregoing, you agree that your use
*  of this software program does not convey any rights to you in any of
*  Broadcom’s patent and other intellectual property, and you
*  acknowledge that your use of this software may require that
*  you separately obtain patent or other intellectual property
*  rights from Broadcom or third parties.
*
*  Except as expressly set forth in a separate written license agreement
*  between you and Broadcom, if applicable:
*
*  1. TO THE MAXIMUM EXTENT PERMITTED BY LAW, THE SOFTWARE IS PROVIDED
*  "AS IS" AND WITH ALL FAULTS AND BROADCOM MAKES NO PROMISES,
*  REPRESENTATIONS OR WARRANTIES, EITHER EXPRESS, IMPLIED, STATUTORY, OR
*  OTHERWISE, WITH RESPECT TO THE SOFTWARE.  BROADCOM SPECIFICALLY
*  DISCLAIMS ANY AND ALL IMPLIED WARRANTIES OF TITLE, MERCHANTABILITY,
*  NONINFRINGEMENT, FITNESS FOR A PARTICULAR PURPOSE, LACK OF VIRUSES,
*  ACCURACY OR COMPLETENESS, QUIET ENJOYMENT, QUIET POSSESSION OR
*  CORRESPONDENCE TO DESCRIPTION. YOU ASSUME THE ENTIRE RISK ARISING
*  OUT OF USE OR PERFORMANCE OF THE SOFTWARE.
* 
*  2. TO THE MAXIMUM EXTENT PERMITTED BY LAW, IN NO EVENT SHALL
*  BROADCOM OR ITS LICENSORS BE LIABLE FOR (i) CONSEQUENTIAL, INCIDENTAL,
*  SPECIAL, INDIRECT, OR EXEMPLARY DAMAGES WHATSOEVER ARISING OUT OF OR
*  IN ANY WAY RELATING TO YOUR USE OF OR INABILITY TO USE THE SOFTWARE EVEN
*  IF BROADCOM HAS BEEN ADVISED OF THE POSSIBILITY OF SUCH DAMAGES; OR (ii)
*  ANY AMOUNT IN EXCESS OF THE AMOUNT ACTUALLY PAID FOR THE SOFTWARE ITSELF
*  OR U.S. $1, WHICHEVER IS GREATER. THESE LIMITATIONS SHALL APPLY
*  NOTWITHSTANDING ANY FAILURE OF ESSENTIAL PURPOSE OF ANY LIMITED REMEDY.
***************************************************************************/


/* Auto-derived from the frozen VESA DSC 1.63 reference; see extraction-manifest.json. */
#ifndef DSCE_V2_ALGORITHM_INTERNAL_H
#define DSCE_V2_ALGORITHM_INTERNAL_H
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <memory.h>
#include <assert.h>
#include "dsc_utils.h"
#include "dsc_codec.h"
#include "dsc_types.h"
#include "multiplex.h"
#define PRINT_DEBUG_VLC 0
#define PRINT_DEBUG_RC 0
#define PRINT_DEBUG_RECON 0
extern int g_verbose;
extern FILE *g_fp_dbg;
extern const int QuantDivisor[];
extern const int QuantOffset[];
extern int qlevel_luma_8bpc[], qlevel_chroma_8bpc[];
extern int qlevel_luma_10bpc[], qlevel_chroma_10bpc[];
extern int qlevel_luma_12bpc[], qlevel_chroma_12bpc[];
extern int qlevel_luma_14bpc[], qlevel_chroma_14bpc[];
extern int qlevel_luma_16bpc[], qlevel_chroma_16bpc[];

void ErrorHandler(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int hPos, int vPos, pic_t *op);
int MapQpToQlevel(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int qp, int cpnt);
int QuantizeResidual(int e, int qlevel);
int MaxResidualSize(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int cpnt, int qp);
int GetQpAdjPredSize(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int unit);
int SamplePredict(
	dsc_state_t *dsc_state,
	int* prevLine,          // reconstructed samples for previous line
	int* currLine,          // reconstructed samples for current line
	int hPos,               // horizontal position for sample to predict
	PRED_TYPE predType,     // predictor to use
	int qLevel,
	int unit);
int EstimateBitsForGroup(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state);
int EscapeCodeSize(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int qp);
int UsingMidpoint(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int unit, int cpnt);
int IchDecision(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int adj_predicted_size,	int alt_pfx, int alt_size_to_generate);
void HistoryLookup(dsc_cfg_t *dsc_cfg, dsc_state_t* dsc_state, int entry, unsigned int *p, int hPos, int first_line_flag, int is_odd_line);
int IsOrigWithinQerr(dsc_cfg_t* dsc_cfg, dsc_state_t *dsc_state, int hPos, int vPos, int qp, int sampModCnt);
void UpdateHistoryElement(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, unsigned int *recon);
int PickBestHistoryValue(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int hPos, unsigned int *orig);
void UpdateICHistory(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int **currLine, int hPos, int vPos);
void UseICHistory(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int **currLine);
void UpdateMidpoint(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int **currLine, int hPos);
int FindMidpoint(dsc_state_t *dsc_state, int cpnt, int qlevel);
void BlockPredSearch(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int cpnt, int **currLine, int hPos);
int FindResidualSize(int eq);
int IsFlatnessInfoSent(dsc_cfg_t *dsc_cfg, int qp);
int IsOrigFlatHIndex(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int hPos);
void RemoveBitsEncoderBuffer(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state);
void RateControl( dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int throttle_offset, int bpg_offset, int group_count, int scale, int group_size );
int PredictSize(dsc_cfg_t *dsc_cfg, int *req_size);
void VLCUnit(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int unit, int *quantized_residuals, int force_p1_ich2);
void VLCGroup(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, unsigned char **byte_out_p, int force_p1_ich2);
void VLDUnit(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int unit, int *quantized_residuals, unsigned char **byte_in_p);
void VLDGroup(dsc_cfg_t* dsc_cfg, dsc_state_t* dsc_state, unsigned char** byte_in_p);
int SampToLineBuf( dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int x, int cpnt);
dsc_state_t *InitializeDSCState( dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state );
void CalcFullnessOffset(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int vPos, int group_count, int *scale, int *bpg_offset);
void PopulateOrigLine(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, pic_t *ip, int vPos);
void PredictionLoop(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int hPos, int vPos, int sampModCnt, int qp);
void FlatnessAdjustment(dsc_cfg_t *dsc_cfg, dsc_state_t *dsc_state, int hPos, int qp, int new_quant);
int DSC_Algorithm(int isEncoder, dsc_cfg_t* dsc_cfg, pic_t* ip, pic_t* op, unsigned char* cmpr_buf, pic_t **temp_pic, int *chunk_sizes);
int DSC_Encode(dsc_cfg_t *dsc_cfg, pic_t *p_in, pic_t *p_out, unsigned char *cmpr_buf, pic_t **temp_pic, int *chunk_sizes);
void DSC_Decode(dsc_cfg_t *dsc_cfg, pic_t *p_out, unsigned char *cmpr_buf, pic_t **temp_pic);
#endif
