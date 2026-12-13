# connections 迁移说明:ports schema_version 2(32 通道)→ schema_version 3 + connections.yaml

> 状态:设计基线修订记录。`contract/frozen-manifest.json` 未修改;本文件说明为什么原 32 端口冻结不足以支撑 15 类型/33 实例的整机互连,以及每项缺口如何关闭。
> 验证状态:NOT_RUN(连接审计通过不构成动态正确性证明)。

## 1. 为什么原 32 通道冻结不足够

原 `ports.yaml`(schema_version 2)只有模块级通道定义,没有实例级连接表。按 `scripts/check_generation_contract.py` 的规则(每个 input 恰一个生产者、output 必须有消费者/外部边界/未使用理由)逐条核对后,原冻结存在以下结构性缺口:

1. **控制面整体缺失**:slice_ctrl 只有 task/status 两个端口,而 `algorithm-fsm.yaml` 要求 23 态 FSM 对 13 个从模块(9 个功能单元 + 4 个 entropy)做命令/完成握手。
2. **多生产者违反单生产者规则**:substream_mux.chunk/metadata → frame_output(双核)、entropy×4.syntax → substream_mux.syntax、多个读请求方 → line_store.read_req,均无仲裁端口。
3. **ReconSample 无生产者**:block_prediction.recon、flatness.recon、slice_output.recon 三个输入在 32 通道中没有任何 ReconSample 输出端口可接。
4. **origLine 读者无通道**:PQR original、ICH qerr/SAD、flatness 窗口检测都读 origLine(owner 为 pixel_frontend),原冻结只有语义不符的 `pixel_frontend.orig_write`。
5. **决策/状态回传缺失**:leftRecon(mode_commit→pqr)、prevLinePred(block_prediction→pqr)、midpointSelected/ichSelected(mode_commit→entropy)、QP 调整(flatness→rate_control)、codedGroupSize(entropy/mux→rate_control)均无通道。
6. **外部边界不完整**:frame_input 无像素输入口,frame_output 无 DSC 码流出口,slice_ctrl.status/slice_output.status 无消费者。
7. **line_store 响应无法路由**:LineReadResp 无请求者标签。

## 2. schema_version 3 的端口变更

### 2.1 保留不变的冻结 payload

PqrRequest、PqrResult(FROZEN_PQR_FIELD_ORDER,pqr-cycle.yaml 批准的 PQR 周期契约不受影响)、PixelSample、Chunk、ChunkMetadata、Status、ConfigWord、LineWrite、ModeCommit、QpBroadcast、SyntaxElement、ReconSample。拓扑保持 15 类型/33 实例不变。

### 2.2 移除的端口及理由

| 移除端口 | 理由 |
|---|---|
| `pixel_frontend.orig_write` | 唯一 LineWrite 接收方是 line_store.write,但 memory.yaml 规定 origLine 属 pixel_frontend;按 payload 同名配对会把原图样本写进 curr/prevLine。origLine 改为内部 RAM + 显式读服务(orig_req/orig_resp)。 |
| `block_prediction.recon` | C 证据:BlockPredSearch 在行末作用于 prevLine(group_p05.c:556-559 传 prevLine),不需要 currLine 重建流;BP 经 line_store.req_bp 读 prevLine。 |
| `flatness.recon` | IsOrigFlatHIndex 读 origLine 而非重建(group_p03.c:613,640);改为 orig_req_flat/orig_resp_flat。 |
| `rate_control.group`(RcCommit) | 原 payload 把 RC 自有状态(scale/offset/buffer_fullness)伪装成外部输入;组提交数据(coded_bits/group_size)改由 slice_ctrl 经 ModuleCommand 聚合送达,scale/offset 由 rate_control 内部 CalcFullnessOffset 计算。 |

### 2.3 新增的端口类别

- **控制面(每核 26 条)**:slice_ctrl 对 13 个从模块各有 `cmd_<slave>`(ModuleCommand)与 `resp_<slave>`(ModuleResponse)。ModuleCommand/ModuleResponse 为通用值 payload,controller 用它聚合 qp、模式决定、ichLookup、flatness 旗标、coded size 等**模块自有结果**,不引入共享可写状态、不旁路模块(各模块仍拥有自己的状态与 RAM)。
- **带 tag 的读服务**:LineReadReq/LineReadResp 增加 4-bit tag。line_store 提供 req_pqr/req_ich/req_bp 三个请求口与对应响应口;pixel_frontend 提供 orig_req_pqr/orig_req_ich/orig_req_flat。仲裁规则写入 ports.yaml `arbitration` 节(line:pqr>ich>bp;orig:pqr>ich>flat;FSM 阶段不重叠,优先级是安全网)。
- **决策/状态发布**:mode_commit.left_recon→pqr(LeftRecon)、block_prediction.pred_map→pqr(PredMap)、mode_commit.recon→slice_output、mode_commit.line_write→line_store(唯一外部 currLine 写者)。
- **仲裁端口**:substream_mux.syntax0..3(entropy→mux 按 ssp 升序,对应 per-SSP encBalanceFifo);frame_output.chunk_c0/c1、metadata_c0/c1、status_c0/c1(双核独立端口,frame_output 按带内 y 后 x 仲裁)。
- **外部边界**:frame_input.pixel_in(像素入口)、frame_output.dsc_out(有序 DSC 码流出口)、frame_output.status_c0/c1(核状态汇聚)、slice_ctrl.status 直连外部(errorOccurred)。
- **配置分发**:config.config_read_response 扇出到 slice_ctrl_c0/c1.task、frame_input.task、frame_output.task;host 回读不在本期范围(见 §3-U1)。

## 3. 只读分析遗留裁决项的处理

| 项 | 裁决 |
|---|---|
| U1 config 回读 vs task 分发 | config_read_response 专用于验证后配置分发;host 回读移出范围并记录。 |
| U2 OutPort 扇出/过滤 | 允许一个 output 扇出到多个 input(校验器允许);pqr.result→entropy 由实例按 payload.unit/unitSspMap 过滤,连接 evidence 中显式标注;多生产者一律改独立端口,不用广播合并。 |
| U3 orig_write 误配 | 端口移除(§2.2),origLine 读者走显式读服务。 |
| U4 flatness.recon 语义 | 确认平坦度检测消费原图;端口替换为 orig 读服务。 |
| U5 RcCommit 携带 RC 内部状态 | 端口移除;组提交经 ModuleCommand,RC 状态不出模块。 |
| U6 第 4 个 entropy 实例 | 33 实例固定;entropy_cN_i3 仅 native_422(unitsPerGroup=4/numSsps=4,group_p01.c:143-156)激活,3-SSP 格式下保持空闲,cmd/resp 端口仍连接。 |
| U7 prevLine 行传输执行者 | line_store 内部完成(currLine→prevLine 的 SampToLineBuf 与 padding 复制,group_p05.c:543-553),由 slice_ctrl cmd_line_store 触发;不占用外部 write 端口,避免与 mode_commit 写形成多生产者。 |

## 4. 修订后规模与审计结果

- ports.yaml schema_version 3:114 个模块级通道定义(原 32);payload 类型 17 种(新增 ModuleCommand、ModuleResponse、LeftRecon、PredMap;LineReadReq/Resp 加 tag)。
- connections.yaml(schema_version 1,status APPROVED):**124 条实例级连接 + 2 条外部输入 + 4 条外部输出,0 条 unused**;每核 61 条,共享 2 条(config→frame_input/frame_output.task)。
- `python3 scripts/check_generation_contract.py`:connections 校验 **0 错误**;总状态当前 LIMITED 是因为其余 13 项 `abi_review` 尚未 APPROVED;PQR/line_store 已有独立子 C 差分证据。
- 所有连接 delay=1(timing.yaml `default_connection_delay`,`delay_zero_channels: []`);队列深度取接收侧 QueueDepth。
- 复现:`python3 scripts/derive_connection_draft.py && python3 scripts/check_generation_contract.py`。

## 5. 明确未声明的内容

- 本连接表是设计基线,不是动态通过证明;整机 P0/P1/P2、reset/背压矩阵仍为 NOT_RUN。
- ModuleCommand 的 opcode 命名空间、各从模块 arg/value 字语义需在各自模块规格中定义,当前只冻结 payload 结构与流向。
- 反馈可见性(RC 组 N→N+1、行末 final recon→line_store→BP→下行预测)由 algorithm-fsm.yaml 的阶段顺序保证;连接均为 delay=1 的时序通道,不构成同拍组合回环。
