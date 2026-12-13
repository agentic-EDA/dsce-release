# Functional C / FM-Agent 源码复核记录

本记录写于 G2 硬件契约草拟期间。当时功能复核状态为 `FUNCTIONAL_REVIEW_CONFIRMED`，硬件契约状态为 `DRAFT`。

## 已复核的关键契约

### `DSC_Encode`

- 每次调用编码一个 slice。返回值 `postMuxNumBits` 以 bit 为单位。整帧组织和 PPS 传输由外层处理。
- `p_out` 必须是最终 reconstruction；普通 PQR 重建之后仍可能发生 MPP 和 ICH 覆盖。
- VBR 模式下分别核对 `chunk_sizes`、slice 码流和重建图像。
- 与原始 `DSC_Encode` 包装及 v2 observer 行为一致：observer 在真实编码返回后、decoder 覆盖前捕获。

### `PredictionLoop`

- 原始样本、普通/中点残差、普通/中点重建必须分列，事务键为 `(slice,hpos,vpos,sample,unit,qp)`。
- `currLine` 在本函数写入的是基础重建，不一定是最终公开重建；`leftRecon` 和下一行预测必须消费最终 MPP/ICH 提交值。
- 解码器从 VLD 取得残差。编码器原始样本和独立中点候选在解码侧标为不可用。
- 保留同一事务的每次 PQR 观测，逐拍比较。最终 DSC 码流和重建图像另行核对。

### `populate_pps`

- 原始 C 在进程内完成配置投影、bpp×16 定点计算、slice 几何计算和 RC 参数推导。
- 函数可能修改全局变量 `firstLineBpgOfs`、`secondLineBpgOfs` 和 `initialFullnessOfs`。搜索候选配置或重复调用时，前一次调用可能影响下一次结果。
- 本 v2 的 G0 探针每个配置使用独立进程，因此不会把前一配置的全局修改隐藏到下一配置。
- 后续 Chronon/RTL 必须在 frame/slice 边界接收经 `populate_pps` 验证的稳定配置版本，禁止把进程级全局变量镜像成多模块可写状态。
- 配置失败时可能已有部分字段写入。丢弃这些配置，并在 G0 记录非零退出码。

### `rgb2ycocg`

- 转换顺序必须为 `co=r-b; t=b+(co>>1); cg=g-t; y=t+(cg>>1)`；有符号右移不能改成向零除法。
- 当前原始快照实际定义 `REDUCE_CHROMA_16BPC`，16bpc 的 Co/Cg 使用指定缩减和上限路径，非16bpc不做通用饱和。
- 输入/输出平面、slice 区域裁剪和位深是功能前置条件；该转换没有周期或全局状态语义。

### `RateControl` / `SampToLineBuf` / `BlockPredSearch`

- RC 根据进入本组时的 `prevRange` 决策，在组末提交新的 range 和 QP。结果延迟一组生效，具体拍数由硬件调度决定。
- `SampToLineBuf` 只做最终重建到行存储表示的降位、舍入、饱和和刻度恢复，不写 RAM；实际 `prevLine` 写者必须由后续契约唯一确定。
- 行末顺序是先形成最终重建、再更新 `prevLine`、再执行 `BlockPredSearch`，下一行才能消费 `prevLinePred`。BP 只在完整块终点提交，非完整尾块保持 MAP/既有回退；native420 仅搜索亮度路径。
- 为 `DSC_Algorithm` 中的 RC、行存储和 BP 分别指定状态写入者。

## 原始 C 与拆分 C 的功能对比

- 5 格式 × 5 色深 × CBR/VBR + 8 新定向 case 均已通过 reference/独立 split 差分；
- 58/58、304 slice、9,728 chunk、10,438 项复核比较零失配；

### `write_dsc_data`

- 完整 DSCF 的 `DSCF` 四字节 magic 和 128B PPS 由外围写入，本函数负责 band payload；v2 observer 的 `[4:132]` PPS 检查与该结构一致。
- chunk 顺序是 band 内先 `slice_y`、再 `slice_x`，VBR 使用两字节大端长度，CBR 无流内长度头。
- 多个 slice 核即使先后完成的顺序不同，Chronon 和 RTL 也要按上述 y/x 顺序输出。

## 映射归并审查

- codec 的 38 个 eligible 函数和 support 的 40 个 eligible 函数均已进入 `contract/mapping.yaml`，总计 78 个唯一 C 函数；
- support 中 8 个函数承担多个分析角色，保留完整 `functional_groups`；
- 另有 5 个 support 函数处理命令行或配置文件，未分配 `analysis_groups`。软件分类为 `AUXILIARY_SOFTWARE`，硬件映射为 `NOT_APPLICABLE`。
- 当时 6 份 YAML 已通过结构检查（`reports/contract-validation.json` 记录为 `LIMITED`）。Chronon/RTL/XLS 映射、状态写入者、RAM 延迟和周期行为仍待确认。

## 规格完整性复核

- codec 38/38 规格和 38/38 依赖文件通过 FM-Agent 与独立 artifact 审计；无缺失、无额外函数、无重复函数；
- support 40/40 规格和 40/40 依赖文件通过独立 artifact 审计；无缺失或无效头部；
- 两侧的动态汇总均为 P0=PASS、58 case，P1 PQR=NOT_RUN；
- 源码复核覆盖关键接口、PQR、RC、行存储、BP、PPS、色彩转换和 DSCF。

## 候选硬件架构复核

- 根据 FM-Agent 规格、状态归属和存储访问方式划分模块。
- 候选方案有 15 种类型、33 个实例：2 个 slice core，entropy 每核最多 4 SSP，config/frame_input/frame_output 共享；
- ICH lookup/update 合并为单一 history 写者，RC offset/buffer 合并为单一 RC 提交单元；line_store 统一 curr/prevLine 物理写入，mode_commit 统一 MPP/ICH 最终重建和 leftRecon；
- 59 个编码硬件函数唯一映射，9 个 reference-only、10 个辅助函数排除；覆盖审计无漏项、重复或排除重叠；

## 评审时的后续工作

- 逐项检查功能组与硬件模块、状态、RAM 和事务的映射。
- 用 `chronon` 插件生成周期规格，仿真检查 tick、队列、RAM、复位、背压和输出顺序。
