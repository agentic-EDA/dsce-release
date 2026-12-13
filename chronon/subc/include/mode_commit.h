/*
 * DSCE v2 sub-C: mode_commit 模块（C11，显式状态）。
 *
 * 来源：G1 functional C 的组级模式决策与最终重建提交逻辑——
 *   VLCGroup 的 force-MPP  stuffing 判定（group_p04.c，原始
 *     dsc_codec.c:1641-1730 的缓冲模型部分）、
 *   VLCUnit 的 ICH/MPP 选择语义（不含码流写出；原始
 *     dsc_codec.c:1425-1634 的决策部分）、
 *   EstimateBitsForGroup / UsingMidpoint / IchDecision / EscapeCodeSize
 *     （group_p03.c / group_p04.c）、
 *   UpdateMidpoint / UseICHistory（group_p04.c，原始
 *     dsc_codec.c:806-830 / 763-798）、
 *   DSC_Algorithm 组末 leftRecon 提交（原始 dsc_codec.c:2742）。
 * 本模块是从冻结功能契约重写的独立 C11 实现：不链接原始 C 编码对象，
 * 不读取旧 Chronon 实现，不包含整帧入口，也不产生码流（熵编码属于
 * 下游 DSU/VLC 模块；本模块只输出其决策所需的 rcSizeUnit/predictedSize）。
 *
 * 状态所有权：prevIchSelected/ichSelected 与每组 rcSizeUnit 由本模块
 * 独占。predictedSize（DSU 尺寸预测）与 stQp/bufferFullness 等 RC 状态
 * 只作为输入读取；predictedSize 的新值以输出返回，由调用方提交。
 *
 * currLine 写纪律：本模块绝不直接写行存储。MPP/ICH 覆盖以
 * subc_mc_write_t 写请求列表返回，由 line_store 按序提交；leftRecon
 * 建议值在假设写请求按序生效后计算。
 *
 * 仅覆盖编码器路径；VLD/解码器语法恢复不在本模块范围（NOT_RUN）。
 */
#ifndef SUBC_MODE_COMMIT_H
#define SUBC_MODE_COMMIT_H

#include "flatness.h"

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_MC_MAX_UNITS 4
#define SUBC_MC_SAMPLES_PER_UNIT 3
#define SUBC_MC_MAX_COMPONENTS 4
#define SUBC_MC_PADDING_LEFT 5
#define SUBC_MC_ICH_BITS 5
#define SUBC_MC_ICH_LAMBDA 4
#define SUBC_MC_GROUPS_PER_SUPERGROUP 4
#define SUBC_MC_MAX_WRITES 24 /* MPP 4x3 + ICH 3x4 上界 */
#define SUBC_MC_MAX_GROUP_PIXELS 3

typedef struct {
    int dsc_version_minor;                               /* 1 或 2 */
    int native_420;
    int native_422;
    int bits_per_component;
    int bits_per_pixel;                                  /* 4 bit 小数定点 bpp */
    int chunk_size;                                      /* 字节 */
    int vbr_enable;
    int initial_xmit_delay;
    int slice_width;                                     /* 内部 slice 宽度 */
    int num_components;                                  /* 3 或 4 */
    int units_per_group;                                 /* 3 或 4 */
    int unit_ctype[SUBC_MC_MAX_UNITS];
    int unit_start_hpos[SUBC_MC_MAX_UNITS];
    int pixels_in_group;                                 /* 3 */
    int ich_indices_in_group;                            /* 3 */
    int cpnt_bit_depth[SUBC_MC_MAX_COMPONENTS];
    const int *quant_table_luma;
    const int *quant_table_chroma;
    const subc_flat_cfg_t *flatness;                     /* DSC 1.2 IchDecision 平坦门限 */
} subc_mc_cfg_t;

typedef struct {
    int prev_ich_selected;
    int ich_selected;
    int rc_size_unit[SUBC_MC_MAX_UNITS];                 /* 每组模式尺寸结果 */
} subc_mc_state_t;

typedef struct {
    int hpos;                                            /* padded 组末 hpos */
    int samp_mod_cnt;                                    /* 本组真实样本数 1..3 */
    int qp;                                              /* primaryQp */
    int prev_primary_qp;
    int group_count;
    int force_p1_ich2;                                   /* 0 正常 / 1 禁 ICH / 2 强制 ICH */
    /* RC 只读视图（本模块不写 RC 状态） */
    int buffer_fullness;
    int num_bits_chunk;
    int pixel_count;
    /* PQR/DSU 输入 */
    int predicted_size[SUBC_MC_MAX_UNITS];
    int quantized_residual[SUBC_MC_MAX_UNITS][SUBC_MC_SAMPLES_PER_UNIT];
    int midpoint_recon[SUBC_MC_MAX_UNITS][SUBC_MC_SAMPLES_PER_UNIT]; /* PQR 中点重建 */
    int max_error[SUBC_MC_MAX_UNITS];
    int max_mid_error[SUBC_MC_MAX_UNITS];
    int max_ich_error[SUBC_MC_MAX_UNITS];
    /* ICH 组事务输入 */
    int orig_within_qerr[SUBC_MC_MAX_GROUP_PIXELS];
    unsigned ich_pixels[SUBC_MC_MAX_GROUP_PIXELS][SUBC_MC_MAX_COMPONENTS];
    /* DSC 1.2 flatness gate: use_orig_is_flat selects an explicit decision
     * from the flatness module; otherwise evaluate orig_line as before. */
    int use_orig_is_flat;
    int orig_is_flat;
    /* 行存储只读视图 */
    const int *const *orig_line;                         /* optional when orig_is_flat >= 0 */
    const int *const *curr_line;                         /* 覆盖前重建（leftRecon 基底） */
} subc_mc_group_t;

typedef struct {
    int cpnt;
    int index;                                           /* 带 PADDING_LEFT 的行内索引 */
    int value;
} subc_mc_write_t;

typedef struct {
    int force_mpp;
    int ich_selected;
    int midpoint_selected[SUBC_MC_MAX_UNITS];
    int rc_size_unit[SUBC_MC_MAX_UNITS];
    int predicted_size[SUBC_MC_MAX_UNITS];               /* P 模式各 unit 新预测尺寸 */
    subc_mc_write_t writes[SUBC_MC_MAX_WRITES];          /* currLine 写请求（按序） */
    int write_count;
    int left_recon[SUBC_MC_MAX_COMPONENTS];              /* 组末 leftRecon 提交值 */
} subc_mc_result_t;

/* slice 起点初始化：prevIchSelected/ichSelected/rcSizeUnit 清零。 */
void subc_mc_init(subc_mc_state_t *state);

/*
 * 组级模式提交：force-MPP 判定 → 平坦度语法簿记 → ICH/MPP 决策 →
 * 生成 MPP/ICH 覆盖写请求 → leftRecon 提交值。
 * 返回 0 成功，-1 参数非法（不改动状态）。
 */
int subc_mc_commit_group(subc_mc_state_t *state, const subc_mc_cfg_t *cfg,
                         const subc_mc_group_t *group, subc_mc_result_t *result);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_MODE_COMMIT_H */
