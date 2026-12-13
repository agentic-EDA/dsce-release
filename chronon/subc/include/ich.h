/*
 * DSCE v2 sub-C: ich 模块（C11，显式状态）。
 *
 * 来源：G1 functional C 的 HistoryLookup / IsOrigWithinQerr /
 * UpdateHistoryElement / PickBestHistoryValue / UpdateICHistory
 * （group_p03.c，原始 dsc_codec.c:474-756）。本模块是从冻结功能契约重写
 * 的独立 C11 实现：不链接原始 C 编码对象，不读取旧 Chronon 实现，不包
 * 含整帧入口。
 *
 * 状态所有权：32 项 ICH 历史（valid + pixels，MRU 组织）与当前组的
 * origWithinQerr 标志由本模块独占。prevLine/currLine/origLine 行存储不
 * 属于本模块：一律以只读指针传入（带 PADDING_LEFT）。
 *
 * 调用契约（与 DSC_Algorithm 组循环对应）：
 *  - subc_ich_init()：slice 起点，valid 全 0，pixels 置为分量中点值。
 *  - subc_ich_begin_group()：每组起点把 origWithinQerr[0..2] 预置 1
 *    （DSC_Algorithm 在 sampModCnt==0 的初始化）。
 *  - subc_ich_update()：组起点调用，先用左侧组的最终重建更新历史
 *    （UpdateICHistory，含多 slice 行首清空与行末组不更新规则）。
 *  - subc_ich_orig_within_qerr() / subc_ich_pick_best() /
 *    subc_ich_lookup()：逐样本查询（编码器路径）。
 *
 * 仅覆盖编码器路径；解码器按码流索引恢复的路径不在本模块范围。
 */
#ifndef SUBC_ICH_H
#define SUBC_ICH_H

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_ICH_BITS 5
#define SUBC_ICH_SIZE (1 << SUBC_ICH_BITS) /* 32 */
#define SUBC_ICH_PIXELS_ABOVE 7
#define SUBC_ICH_MAX_COMPONENTS 4
#define SUBC_ICH_MAX_PREV_ROWS 5 /* native_420 色度奇偶行各占一行 */
#define SUBC_ICH_PADDING_LEFT 5
#define SUBC_ICH_MAX_GROUP_PIXELS 3
#define SUBC_ICH_ALL_MISS 99 /* PickBestHistoryValue 全 miss 的返回值 */

typedef struct {
    int native_420;
    int native_422;
    int dsc_version_minor;
    int num_components;                                  /* 3 或 4 */
    int slice_width;                                     /* 内部 slice 宽度 */
    int multi_slice_per_line;                            /* slice_width != pic_width */
    int bits_per_component;
    int cpnt_bit_depth[SUBC_ICH_MAX_COMPONENTS];
    const int *quant_table_luma;
    const int *quant_table_chroma;
    int pixels_in_group;                                 /* 3 */
} subc_ich_cfg_t;

typedef struct {
    int valid[SUBC_ICH_SIZE];
    unsigned pixels[SUBC_ICH_MAX_COMPONENTS][SUBC_ICH_SIZE];
    int orig_within_qerr[SUBC_ICH_MAX_GROUP_PIXELS];
} subc_ich_state_t;

/* slice 起点初始化：valid 全 0，pixels[i][*] = init_values[i]。 */
void subc_ich_init(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                   const int *init_values);

/* 每组起点：origWithinQerr[0..2] 预置 1（DSC_Algorithm sampModCnt==0）。 */
void subc_ich_begin_group(subc_ich_state_t *state);

/*
 * 历史查找（HistoryLookup）：entry < 25 为 MRU 历史，entry >= 25 为上一行
 * 保留项（首行/native_420 第二行不可用，由调用方以 first_line_flag 控制）。
 * prev_line[cpnt] 为带 PADDING_LEFT 的上一行重建；native_420 需要
 * prev_line[2]（偶行色度）与 prev_line[3]（奇行色度），is_odd_line 选择。
 */
void subc_ich_lookup(const subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                     int entry, unsigned *p, int hpos, int first_line_flag,
                     int is_odd_line, const int *const prev_line[]);

/*
 * 原始样本是否落在量化误差内（IsOrigWithinQerr）。副作用与 reference
 * 一致：非首行时把上一行保留项 valid 置 1；结果写入
 * orig_within_qerr[samp_mod_cnt]。返回命中标志，参数非法返回 -1。
 */
int subc_ich_orig_within_qerr(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                              int hpos, int vpos, int qp, int samp_mod_cnt,
                              const int *const orig_line[],
                              const int *const prev_line[]);

/*
 * 加权 SAD 最优历史项（PickBestHistoryValue）：native_422 为 2/1/1/2 加权，
 * 非 native_420 或 DSC 1.1 为 2/1/1，native_420+DSC 1.2 为等权。
 * 全 miss 返回 SUBC_ICH_ALL_MISS（reference 同时打印，本模块不打印）。
 */
int subc_ich_pick_best(const subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                       int hpos, const unsigned *orig, const int *const prev_line[],
                       int vpos);

/*
 * MRU 插入（UpdateHistoryElement）：命中（编码器 ich_selected 时）移动到
 * MRU，否则替换 LRU/空项。lookup_hpos 为 reference dsc_state->hPos（上一
 * 组提交的 padded 组末），仅影响与 UL/U/UR 的比较基准。
 */
void subc_ich_update_element(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                             const unsigned *recon, int lookup_hpos, int vpos,
                             int ich_selected, const int *const prev_line[]);

/*
 * 组边界历史更新（UpdateICHistory）：hpos 为本组起点（组内样本 i 由
 * 调用方展开为 hpos+i 逐次调用或直接使用本函数的 3 样本封装）。
 * hpos==0 时按 slice 起点/多 slice 行首清空 valid；hpos-3 < 0 时不更新
 * （每行最后一组不由本函数更新）。curr_line[cpnt] 为带 PADDING_LEFT 的
 * 最终重建行（只读）。
 */
void subc_ich_update(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                     int hpos, int vpos, int lookup_hpos, int ich_selected,
                     const int *const curr_line[], const int *const prev_line[],
                     int *cleared, int *updated);

/* 单样本版本：供逐 sample 的 Chronon 控制器在对应 PQR 提交后调用。 */
void subc_ich_update_sample(subc_ich_state_t *state, const subc_ich_cfg_t *cfg,
                            int hpos, int vpos, int lookup_hpos, int ich_selected,
                            const int *const curr_line[], const int *const prev_line[],
                            int *cleared, int *updated);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_ICH_H */
