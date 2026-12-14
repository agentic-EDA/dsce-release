# Functional C / FM-Agent 源码复核记录

状态：FUNCTIONAL_REVIEW_CONFIRMED；G2 硬件契约仍为 DRAFT。

## 已复核的关键契约

### `DSC_Encode`

- 入口是**单 slice**编码，不是整帧或 PPS 传输；返回值为 `postMuxNumBits`，单位是 bit，不是 byte 或 cycle。
- `p_out` 必须是最终 reconstruction；普通 PQR 重建之后仍可能发生 MPP 和 ICH 覆盖。
- VBR 的 `chunk_sizes`、slice 码流和 reconstruction 是不同产物，不能用其中一项替代其他验收。
- 与原始 `DSC_Encode` 包装及 v2 observer 行为一致：observer 在真实编码返回后、decoder 覆盖前捕获。

### `PredictionLoop`

- 原始样本、普通/中点残差、普通/中点重建必须分列，事务键为 `(slice,hpos,vpos,sample,unit,qp)`。
- `currLine` 在本函数写入的是基础重建，不一定是最终公开重建；`leftRecon` 和下一行预测必须消费最终 MPP/ICH 提交值。
- decoder 的残差来自 VLD，不拥有 encoder 原始样本或独立中点候选，相关观测字段应标为不可用而非伪造。
- PQR 多重观测与最终 DSC/reconstruction 是不同证据层，不允许静默去重或用码流一致替代逐拍一致。

### `populate_pps`

- 配置投影、bpp×16 定点、slice 几何和 RC 派生均来自原始进程级 C，不是纯函数式硬件配置包。
- 规格正确指出：全局 `firstLineBpgOfs`、`secondLineBpgOfs`、`initialFullnessOfs` 等可能被修改；自动候选搜索和重复调用不能假定无历史状态。
- 本 v2 的 G0 探针每个配置使用独立进程，因此不会把前一配置的全局修改隐藏到下一配置。
- 后续 Chronon/RTL 必须在 frame/slice 边界接收经 `populate_pps` 验证的稳定配置版本，禁止把进程级全局变量镜像成多模块可写状态。
- 原错误路径允许部分写入后终止，不支持把失败配置当作原子成功；G0 的非法配置保留非零退出证据。

### `rgb2ycocg`

- 转换顺序必须为 `co=r-b; t=b+(co>>1); cg=g-t; y=t+(cg>>1)`；有符号右移不能改成向零除法。
- 当前原始快照实际定义 `REDUCE_CHROMA_16BPC`，16bpc 的 Co/Cg 使用指定缩减和上限路径，非16bpc不做通用饱和。
- 输入/输出平面、slice 区域裁剪和位深是功能前置条件；该转换没有周期或全局状态语义。

### `RateControl` / `SampToLineBuf` / `BlockPredSearch`

- RC 使用进入时的旧 `prevRange` 决策，并在组末提交新 range/QP；这是**一组功能延迟**，不能直接当成一个硬件 tick。
- `SampToLineBuf` 只做最终重建到行存储表示的降位、舍入、饱和和刻度恢复，不写 RAM；实际 `prevLine` 写者必须由后续契约唯一确定。
- 行末顺序是先形成最终重建、再更新 `prevLine`、再执行 `BlockPredSearch`，下一行才能消费 `prevLinePred`。BP 只在完整块终点提交，非完整尾块保持 MAP/既有回退；native420 仅搜索亮度路径。
- RC、行存储和 BP 不能因都位于原 `DSC_Algorithm` 中就合并成一个无所有者的硬件状态块。

## 动态证据对照

- 5 格式 × 5 色深 × CBR/VBR + 8 新定向 case 均已通过 reference/独立 split 差分；
- 58/58、304 slice、9,728 chunk、10,438 项复核比较零失配；
- 这些结果证明当前声明域的**功能输出一致**，不证明周期、队列、reset/backpressure、RTL、综合或物理正确性。

### `write_dsc_data`

- 完整 DSCF 的 `DSCF` 四字节 magic 和 128B PPS 由外围写入，本函数负责 band payload；v2 observer 的 `[4:132]` PPS 检查与该结构一致。
- chunk 顺序是 band 内先 `slice_y`、再 `slice_x`，VBR 使用两字节大端长度，CBR 无流内长度头。
- 后续双 slice/多 slice 的 Chronon/RTL 保序必须依据该事务顺序，不能用核完成顺序替代最终 y/x 顺序。

## 映射归并审查

- codec 的 38 个 eligible 函数和 support 的 40 个 eligible 函数均已进入 `contract/mapping.yaml`，总计 78 个唯一 C 函数；
- support 中 8 个函数承担多个分析角色，保留完整 `functional_groups`，未静默去重；
- 另有 5 个 support 函数没有 `analysis_groups` 归属，已核实为命令行/配置文件辅助软件，明确标为 `AUXILIARY_SOFTWARE` 和硬件 `NOT_APPLICABLE`，不能用编码模块名称掩盖；
- 当前 6 份契约 YAML 均为 DRAFT，Chronon/RTL/XLS 映射、状态唯一写者、RAM 延迟和周期语义尚未冻结；`reports/contract-validation.json` 的 LIMITED 只是结构审查通过。

## 规格完整性复核

- codec 38/38 规格和 38/38 依赖文件通过 FM-Agent 与独立 artifact 审计；无缺失、无额外函数、无重复函数；
- support 40/40 规格和 40/40 依赖文件通过独立 artifact 审计；无缺失或无效头部；
- 两侧的动态汇总均为 P0=PASS、58 case，P1 PQR=NOT_RUN；
- 本记录包含对关键接口、PQR、RC、行存储、BP、PPS、色彩转换和 DSCF 的源码复核；未把“所有文件存在”误当作全部硬件语义已审核。

## 候选硬件架构复核

- 候选由 FM-Agent 规格和上述状态/存储复核独立推导，没有读取旧 18 类型/48 实例契约；
- 当前为 15 种类型、33 个实例：2 个 slice core，entropy 每核最多 4 SSP，config/frame_input/frame_output 共享；
- ICH lookup/update 合并为单一 history 写者，RC offset/buffer 合并为单一 RC 提交单元；line_store 统一 curr/prevLine 物理写入，mode_commit 统一 MPP/ICH 最终重建和 leftRecon；
- 59 个编码硬件函数唯一映射，9 个 reference-only、10 个辅助函数排除；覆盖审计无漏项、重复或排除重叠；
- 15/33 仍是候选而非冻结结论，必须经新 Chronon 的周期契约和动态证据证明队列、RAM、reset/backpressure 与保序可行。

## 待复核

- 功能分组到硬件模块/状态/RAM/事务的独立映射，不能直接把 5 个分析组或旧 18 模块冻结为硬件架构；
- 新 Chronon C++ 的 tick、队列、reset/backpressure 和逐拍契约，以及对应的 `chronon` 插件规格和动态证据。
