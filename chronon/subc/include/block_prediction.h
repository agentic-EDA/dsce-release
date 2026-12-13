/*
 * DSCE v2 sub-C: block_prediction 模块（C11，显式状态）。
 *
 * 来源：G1 functional C group_p03.c 的 BlockPredSearch（原始 reference
 * dsc_codec.c:855-1004）以及 group_p02.c SamplePredict 的 PT_BLOCK 分支。
 * 本模块是从冻结功能契约重写的独立 C11 实现：不链接原始 C 编码对象，
 * 不读取旧 Chronon 实现，不包含整帧入口。
 *
 * 状态所有权：predErr/lastErr/bpCount/lastEdgeCount/edgeDetected 与
 * prevLinePred（供下一行 PredictionLoop 消费）由本模块独占。
 * currLine 行存储不属于本模块：调用方以只读方式传入带 PADDING_LEFT
 * 的当前重建行，本模块绝不写行存储。
 *
 * 调用契约：
 *  - subc_bp_init() 对应 slice 起点（InitializeDSCState + prevLinePred 清零）。
 *  - 每个重建样本按分量升序调用 subc_bp_process_sample()；hpos==0 的
 *    行首累加器复位在函数内部完成（与 reference 相同）。
 *  - native_420 只处理分量 0/1；cpnt>1 的调用不改动任何状态。
 *  - 行尾不完整块（partial group 尾部）永不提交，prevLinePred 保持
 *    slice 起点写入的 PT_MAP。
 */
#ifndef SUBC_BLOCK_PREDICTION_H
#define SUBC_BLOCK_PREDICTION_H

#ifdef __cplusplus
extern "C" {
#endif

#define SUBC_BP_RANGE 13
#define SUBC_BP_SIZE 3
#define SUBC_BP_PRED_BLK_SIZE 3
#define SUBC_BP_MAX_COMPONENTS 4
#define SUBC_BP_PADDING_LEFT 5
#define SUBC_BP_EDGE_STRENGTH 32
#define SUBC_BP_EDGE_COUNT 3
#define SUBC_BP_MAX_WIDTH 4096
#define SUBC_BP_MAX_BLOCKS ((SUBC_BP_MAX_WIDTH + SUBC_BP_PRED_BLK_SIZE - 1) / SUBC_BP_PRED_BLK_SIZE)

/* PRED_TYPE 子集：BP 只产生 PT_MAP 或 PT_BLOCK+candidate。 */
#define SUBC_BP_PT_MAP 0
#define SUBC_BP_PT_LEFT 1
#define SUBC_BP_PT_BLOCK 2

typedef struct {
    int block_pred_enable;
    int native_420;
    int bits_per_component;
    int num_components;                                  /* 3 或 4 */
    int cpnt_bit_depth[SUBC_BP_MAX_COMPONENTS];
    int slice_width;                                     /* 内部 slice 宽度 */
} subc_bp_cfg_t;

typedef struct {
    int pred_blocks;                                     /* (slice_width+2)/3 */
    int pred_err[SUBC_BP_MAX_COMPONENTS][SUBC_BP_RANGE];
    int last_err[SUBC_BP_MAX_COMPONENTS][SUBC_BP_SIZE][SUBC_BP_RANGE];
    int bp_count;
    int last_edge_count;
    int edge_detected;
    unsigned char prev_line_pred[SUBC_BP_MAX_BLOCKS];    /* PRED_TYPE 值 */
} subc_bp_state_t;

/* slice 起点初始化：清零全部自有状态并把 prevLinePred 置为 PT_MAP。 */
void subc_bp_init(subc_bp_state_t *state, const subc_bp_cfg_t *cfg);

/*
 * 处理一个重建样本（对应一次 BlockPredSearch 调用）。
 * curr_line_padded 指向该分量带 PADDING_LEFT 的完整行数组（只读）。
 * 返回 1 表示本次调用提交了 prevLinePred[hpos/3]（*committed_pred 输出
 * 提交值），0 表示未提交或被 native_420 分量规则跳过，-1 表示参数非法。
 */
int subc_bp_process_sample(subc_bp_state_t *state, const subc_bp_cfg_t *cfg,
                           int cpnt, int hpos, const int *curr_line_padded,
                           int *committed_pred);

#ifdef __cplusplus
}
#endif

#endif /* SUBC_BLOCK_PREDICTION_H */
