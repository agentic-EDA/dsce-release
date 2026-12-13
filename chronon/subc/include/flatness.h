/*
 * DSCE v2 sub-C: flatness 模块（C11，显式状态）。
 *
 * 来源：G1 functional C 的 IsOrigFlatHIndex（group_p03.c，原始
 * dsc_codec.c:1057-1126）、FlatnessAdjustment（group_p04.c，原始
 * dsc_codec.c:2441-2514）与 IsFlatnessInfoSent（group_p01.c）。本模块是
 * 从冻结功能契约重写的独立 C11 实现：不链接原始 C 编码对象，不读取旧
 * Chronon 实现，不包含整帧入口。
 *
 * 状态所有权：firstFlat/prevFirstFlat/flatnessType/prevFlatnessType/
 * origIsFlat/prevIsFlat 这组 supergroup 平坦度寄存器由本模块独占。
 *
 * 与 RC 的边界：本模块绝不读写 stQp/prevQp 等 RC 状态。QP 调整以
 * subc_flat_qp_suggestion_t 建议的形式返回（输入 RC 当前值，输出建议
 * 值），由调用方决定是否提交给 RC 模块。
 *
 * 仅覆盖编码器路径（reference 的 isEncoder 分支）；解码器从码流恢复
 * firstFlat/flatnessType 的 VLD 路径不在本模块范围（NOT_RUN）。
 */
#ifndef SUBC_FLATNESS_H
#define SUBC_FLATNESS_H

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_FLAT_MAX_COMPONENTS 4
#define SUBC_FLAT_GROUPS_PER_SUPERGROUP 4
#define SUBC_FLAT_PADDING_LEFT 5
#define SUBC_FLAT_NOT_FLAT 0
#define SUBC_FLAT_SOMEWHAT 1
#define SUBC_FLAT_VERY 2

typedef struct {
    int dsc_version_minor;                               /* 1 或 2 */
    int native_420;
    int num_components;                                  /* 3 或 4 */
    int slice_width;                                     /* 内部 slice 宽度 */
    int bits_per_component;
    int cpnt_bit_depth[SUBC_FLAT_MAX_COMPONENTS];
    const int *quant_table_luma;                         /* 2*bpc 项 QP→qlevel 表 */
    const int *quant_table_chroma;
    int flatness_min_qp;
    int flatness_max_qp;
    int flatness_det_thresh;
    int very_flat_qp;
    int somewhat_flat_qp_delta;
    int somewhat_flat_qp_thresh;
    int rc_last_range_max_qp;                            /* rc_range_parameters[14].range_max_qp */
} subc_flat_cfg_t;

typedef struct {
    int first_flat;                                      /* 初值 -1 */
    int prev_first_flat;                                 /* 初值 -1 */
    int flatness_type;
    int prev_flatness_type;
    int orig_is_flat;
    int prev_is_flat;
} subc_flat_state_t;

typedef struct {
    int st_qp;                                           /* QP 建议（未调整时等于输入） */
    int prev_qp;
    int adjusted;                                        /* 建议是否与输入不同 */
    int orig_is_flat;                                    /* 本组 origIsFlat */
    int branch;    /* 0 无检测；1 supergroup 末检测；2 supergroup 末但 QP 区间外
                      （prevFirstFlat 强制 -1）；3 supergroup 首锁存 firstFlat/type */
} subc_flat_qp_suggestion_t;

/* slice 起点初始化：firstFlat=-1、prevFirstFlat=-1，其余为 0。 */
void subc_flat_init(subc_flat_state_t *state);

/* flatness_min_qp <= qp <= flatness_max_qp。 */
int subc_flat_is_info_sent(const subc_flat_cfg_t *cfg, int qp);

/*
 * 双窗口原始像素平坦度检查（IsOrigFlatHIndex）：窗口 1 为 [hpos, hpos+4)，
 * 窗口 2 为 [hpos+1, hpos+7)，右端不足时提前返回 0。
 * orig_line[cpnt] 为带 PADDING_LEFT 的原始行（只读）。
 * 返回 SUBC_FLAT_NOT_FLAT / SUBC_FLAT_SOMEWHAT / SUBC_FLAT_VERY，参数非法返回 -1。
 */
int subc_flat_check_orig(const subc_flat_cfg_t *cfg, int primary_qp,
                         const int *const orig_line[], int hpos);

/*
 * 组末平坦度调整（FlatnessAdjustment 编码器路径）。
 * 更新 supergroup 簿记状态，并把 QP 调整作为建议输出；不触碰 RC 状态。
 * hpos 为本组最后一个真实样本位置，qp 为当前组 QP，primary_qp 为
 * dsc_state->primaryQp，group_count 为当前 groupCount。
 */
void subc_flat_adjust(subc_flat_state_t *state, const subc_flat_cfg_t *cfg,
                      const int *const orig_line[], int hpos, int qp, int primary_qp,
                      int group_count, int st_qp_in, int prev_qp_in,
                      subc_flat_qp_suggestion_t *out);

/*
 * supergroup 首组语法锁存（VLCUnit fpos 分支的状态副作用）：当
 * (group_count % 4)==0 且 firstFlat>=0 时，本组发送 firstFlat/flatnessType；
 * primary_qp 低于 somewhat_flat_qp_thresh 时 flatnessType 被钳为 0 并回写
 * 状态。输出 type_sent、type、first_flat；type_sent 表示本组是否发送
 * type 位。返回 1 表示本组发送 fpos 语法，0 表示不发送。
 */
int subc_flat_latch_syntax(subc_flat_state_t *state, const subc_flat_cfg_t *cfg,
                           int primary_qp, int group_count,
                           int *type_sent, int *type, int *first_flat);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_FLATNESS_H */
