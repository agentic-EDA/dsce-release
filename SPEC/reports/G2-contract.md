# G2：共同硬件契约

分析链、Clang/codegraph 覆盖和 SPEC 证据边界详见 [fm-agent-analysis-2026-12-02.md](fm-agent-analysis-2026-12-02.md)。

状态：**LIMITED（硬件设计基线和显式实例连接已形成；`slice_ctrl` ABI、完整 Chronon 周期契约及动态验证尚未关闭）**。

注意：78 个功能 SPEC 的结构化测试计划 artifact 已形成并通过 schema 校验，但 550 个测试点仍为 `PLANNED`；设计冻结和计划生成均不能写成动态验证通过。

2026-12-04 正向生成复核已区分 `design_baseline_frozen=true` 与 `generation_contract_ready=false`：`ports.yaml` 已扩展为 114 个模块级通道，`connections.yaml` 已审核 124 条实例连接，`subc-mapping.yaml` 已覆盖 78/78 eligible 函数。目前 14/15 个模块 ABI 已批准，剩余结构错误仅为 `slice_ctrl.abi_review 未 APPROVED`。早期 15/33/32、无连接的骨架结论见 `reports/G3-frontend.md`，不是当前拓扑状态。

functional C 的 FM 推导链 CK 见 `reports/G2-functional-ck.json`；可重建源码/二进制检查点另见 `evidence/G2-functional-c/` 和其 manifest，均不进入 Git。

## 测试计划 artifact（2026-12-04）

- 复用 2026-12-01 已审核的函数 SPEC，只追加 `# Test plan`；`chronon-fm` 自旧运行以来对 functional 插件的唯一改动是提交 `967a70c` 的测试计划要求、导出器和 validator。
- 78/78 旧 SPEC 除缺少 `# Test plan` 外均通过新 validator，因此没有重新生成函数契约，避免语义漂移。
- 结果：**78 个单元、550 个测试点**（codec 38/280，support 40/270），插件 schema 校验 0 问题，追加前后契约前缀逐字节一致。
- 所有 case 仍为 `PLANNED`，`execution_status=NOT_RUN`；本轮没有执行 P0/P1/P2、PQR 事务、周期或 RTL 验证。
- 证据：`reports/G2-testplans.md`、`reports/G2-testplan-codec.json`、`reports/G2-testplan-support.json`、`reports/G2-testplan-token-usage.json`；归档见 `evidence/G2-testplans-*.tar.gz`。
- `test_plan_artifact_status=PASS`，但 G2 总体仍为 **LIMITED**，`verification_status=NOT_RUN`。不能把本轮写成 FM-Agent 全流水线重跑或 G2 验证通过。

## FM-Agent 推导范围

- codec：原始 `dsc_codec.c`，38/38 功能规格和依赖文件完成，5 个功能分析组；
- support：原始 `dsc_utils.c`、`multiplex.c`、`fifo.c`、`codec_main.c`，40/40 功能规格和依赖文件完成，6 个功能分析组；
- 使用当前 `chronon-fm/plugins/functional`，模型固定为 `~/.claude/settings.json` 派生覆盖层中的 `kimi-k3.1-pro[1m]`；
- 不输入旧 M00–M17 清单，不预设 8 或 18 模块，不把分析阶段数当硬件模块数；
- 规格是 source-only，动态结果单独发布，不能回写为模型原结论。

## 已完成的结构与动态证据

- 功能源码映射覆盖 78/78 个 eligible C 函数；8 个 support 多角色函数保留全部角色，5 个命令行辅助函数标为 `AUXILIARY_SOFTWARE` 和硬件 `NOT_APPLICABLE`；
- `contract/{mapping,transactions,state,memory,ports,timing}.yaml` 已生成 DRAFT，未虚构硬件端口、RAM 延迟或 tick；
- 独立候选硬件架构已生成并冻结为 Chronon 实现基线：15 种类型、33 个实例、32 条 ready/valid 通道；59 个编码硬件函数唯一映射，9 个 reference-only、10 个辅助函数明确排除。实例数由 2 个 slice core、每核最多 4 个 entropy SSP 和 3 个共享模块计算，不是预设旧 18/48；
- `reports/hardware-candidate-validation.json` 与 `reports/contract-validation.json`：78 函数无漏项、无重复、无排除重叠，设计区 `UNMAPPED/DRAFT=0`；
- `contract/frozen-manifest.json` 固定架构、端口、状态、存储、事务、映射和时序文件散列；RAM 读延迟、FIFO 容量公式、reset、反馈和 y/x 保序均为显式设计参数；
- **冻结只表示设计基线完整，不表示实现或动态正确性已经证明**；
- 全格式独立 split 的 approved 矩阵 58/58 PASS，304 slice、9,728 chunk、10,438 项原始文件复核零失配，已发布到 codec/support FM 工作区；
- 这些动态结果只证明功能 C，不证明 Chronon、周期或 RTL。

## 执行问题与修正

- 模型两次生成的 phases 缺少标准 `file_extensions` 和 `phase` 结构；已保留原稿并做结构修复，未改写功能语义；
- support 使用 `modules[].functions`，codec 使用 `phase.functions`，已统一归一化并保留备份；
- codec 的 codegraph 初始化长时间无进展，已终止本次子进程并由 FM-Agent 回退 regex；依赖层仍覆盖 38 函数，最终以规格审计为准；
- 原总纲要求在新 Chronon 编写前分析其 C++ 周期语义存在顺序矛盾，现已改为：功能契约 → 新 Chronon 草案 → `chronon` 插件周期契约 → 动态 P0/P1/P2 → RTL，禁止读取旧 C++ 提前充数。

## 待完成

1. 按冻结基线实现其余 Chronon C++ 模块和整机 slice/frame 链路；
2. 执行完整 P0/P1/P2、PQR/RC/mode 和 reset/backpressure 动态验证；
3. 静态候选经真实 runner 复核，动态证据通过后才进入 RTL。

模型 token 采用逐调用 JSON result 和主会话分开审计；见 `reports/token-usage.json` 与 `reports/token-usage.md`。金额未获得计费规则前保持 `null`。

必要证据已收集到被忽略的 `evidence/G2/`，共 316 个文件；`evidence/G2.tar.gz` 的 SHA-256 为 `a6a02f3c270fb7efda245927a33a27dcb25fea2c200154c02fe4f58778f2c598`。归档不含私有 settings、完整主会话或大型 G1 原始轨迹，未提交、未发布。
