# G1：Functional C 基线

状态：**PASS（仅限已声明的 58 项功能域）**
覆盖：**LIMITED（未覆盖其他几何、码率、1080p、周期、PQR、Chronon 或 RTL）**

## 输入与独立实现

- 50 个基础组合：RGB444、YCbCr444、simple422、native422、native420 × 8/10/12/14/16bpc × CBR/VBR；
- 8 个新定向 case：平坦、棋盘、右/底残片、重复色块、高色深随机、native420 边缘、full ICH precision 和 BP 关闭；
- 所有配置均先由原始 C `populate_pps` 接受，58/58 PPS 几何、bpc 和 bpp 字段匹配；非法输入证据见 G0；
- 原始 reference 从 `${DSCE_ROOT}` 只读构建；split 的算法由 FM-Agent 功能分组生成，支撑 C/H 直接从冻结 reference 按字节导入，未读取旧 `functional_per_module`；
- split 编译输入全部位于 `dsce-v2/functional_c`，不链接原始 C 源或对象；生成 C/H 和提取 manifest 被 `.gitignore` 排除，可重放生成。

## FM-Agent 与源码审核

- codec：38/38 功能规格和依赖文件通过审计，5 个功能分析组，不解释成 5 个硬件模块；
- support：40/40 功能规格和依赖文件通过审计；
- `functional_review_status=APPROVED`，approval 前后所有 C/H 散列不变；
- `contract/source-review.md` 记录关键接口、PQR、RC、行存储、BP、PPS、色彩转换和 DSCF 的源码复核；
- G2 硬件契约仍为 DRAFT，Chronon/RTL/XLS 映射、RAM 延迟和周期语义未冻结。

## 动态结果

approved 运行：`/tmp/dsce-v2/G1/approved-matrix/`。

- reference 和独立 split 各执行 58 次，**58/58 PASS，0 失配**；
- 共 304 个 slice、9,728 个 chunk；
- 独立复核未重跑仿真，直接从原始产物重算 **10,438 项比较，58/58 PASS、0 失配**；
- 比较对象包括 DSCF、最终 YUV、独立 128B PPS、编码端 reconstruction、逐 slice/chunk 字节、尺寸、偏移和 post-mux bits；
- 汇总见 `reports/g1-summary.json`、`reports/g1-revalidation.json`、`reports/g1-approval.json`；
- FM-Agent codec/support 动态汇总均为 **P0=PASS、58 case，P1 PQR=NOT_RUN**，没有把整帧输出通过写成 PQR 事务通过。

## 干净重建

从提交 `20af29d` 的 `git archive` 建立空临时树，只使用提交文件重新生成被忽略的 C/H，随后全格式 58/58 再次通过，合计 304 slice、9,728 chunk。证明提交不依赖工作区残留生成物，见 `reports/clean-rebuild.json`。

## 过程问题

首次 observer 冒烟失败是检查器误把 PPS 偏移设为 0；实际 DSCF 为 `DSCF || PPS || payload`。已修正为 `[4:132]` 并重跑通过，不计为算法失配。

G1 PASS 只证明上述功能 C 配置和输出，不证明周期、队列、reset/backpressure、PQR、Chronon、RTL、综合或物理正确性。
