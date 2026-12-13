# DSCE RTL 实现质量对比（本版 vs 旧工程）与 token 审计

日期：2026-12-08（2026-12-09 更新：最终修复工作树 83/83 PASS）
状态：**分析报告（ANALYSIS）**，不改变任何阶段的 PASS/FAIL 结论。
对比对象：

- **本版**：`/home/zys/devdisk/dsce-v2/rtl/arch2code`（arch2code 生成结构 + 用户实现
  `user/*.svh` + 直接算术叶子 `rtl/direct_leaves.sv`），证据来自
  `reports/G5-rtl.md`、`reports/G6-synth-sta.md`。
- **旧工程 RTL**：`/home/zys/devdisk/chronon_dsce/arch2code/stage06/rtl`
  （`yaml/` 下的 23 个模块与 `*_impl.svh`，以及标量化顶层
  `dsce_verilator_top.sv`），证据来自旧工程 `reports/06-rtl-verilator.md`、
  `07-synthesis-timing.md`、`08-final-verification.md`、`logs/stage-06/07`、
  `repairs/physical-01/`。
- **`rtl-uvmf-environment`**：它不是独立的 DSCE RTL 实现，而是 UVM/Verilator
  验证环境；其 DSC 示例以旧工程的 `dsce_frame_top` 为 DUT
  （`examples/dsc/prepare.py` 中 `TOP = "dsce_frame_top"`），提供全帧
  scoreboard、VCD 审计与 CK→仿真工作流。

## 1. 代码与结构对比

| 维度 | 本版 dsce-v2 | 旧工程 chronon_dsce stage06 |
|---|---|---|
| 模块/实例 | 15 种单元类型、33 个实例、124 条实例级连接；另 8 个显式 fanout 适配器与按目的端口深度实例化的延迟通道 | 报告口径 18 种类型、48 个真实算法实例；23 个模块（含 1rw_ram/fifo_ram/delay_queue/merge4_queue） |
| RTL 文件/行数 | 76 文件、14,604 行：生成 `rtl/*.sv` 3,059；用户 `*.svh` 6,906；用户 `.sv` 651；直接叶子 3,988 | 23 模块 7,482 行（module `.sv` 3,145 + `_impl.svh` 4,102）+ 1,430 行 Verilator 顶层 |
| 接口 | `rdy_vld_if`，扁平化后 185 个接口端口；连接由 YAML/arch2code 显式生成 | `rdy_vld_if`；连接清单 `wiring-stage06.json`；自研队列原语 |
| 架构粒度 | 细：PQR、mode_commit、entropy、线存储等独立单元，fanout 与每目的端口队列显式建模 | 较粗：`pred_quant_recon`、`mode_select`、`encoder` 等合并数据通路 |
| 配置专化 | `dsce_case_config_pkg` 由冻结配置生成，RTL 按 case 常量特化 | YAML/包常量，类似但未见同一 case 包的显式生成链 |
| Lint | Verilator 0 warning / 0 error；依赖 256 条“规则+文件+消息模式”逐站点 waiver | 报告声明最终 lint 0 错误、0 警告；未见 waiver 清单，需以旧日志复核 |

## 2. 验证证据对比

| 维度 | 本版 | 旧工程 |
|---|---|---|
| 功能矩阵 | 单 case PASS：271,922 控制事件、18,432 recon 事件 **0 失配**；最终 83 项矩阵由同一最终工作树完整执行，**83/83 PASS**（功能 58/58、背压 24/24、三重复位 1/1）；首轮 71/83 的 11 项 SIMPLE422 与 1 项 native420 定向失败已修复并重跑，不拼接计数 | 58/58 功能 C；166 次 Chronon（功能+背压+复位）；**83 次 RTL 全部通过** |
| 逐拍证据 | 最终 83 项逐通道汇总为参考/RTL 各 **20,839,574** 条事件，0 失配、0 缺失、0 多余；recon 逐拍各 **1,406,976** 条，0 失配、0 缺失、0 多余。背压 24/24、三重复位 1/1、SIMPLE422 11/11 与全部 native 用例均 PASS | Chronon↔优化 RTL **15,129,373** 个逐拍接口事件 0 处拍号/payload 差异 |
| 大图 | 1920×1080 **未执行** | 1920×1080 优化 RTL：**739,664,665 拍**，DSC/recon 全对 |
| 模块级 | PQR 模块 94/94、native420 6/6；fanout/通道模块随机背压+复位 | 旧工程无同名模块级清单，但有完整 UVM 全帧环境 |
| UVM/系统级 | 无 UVM；Verilator 差分 + 自研 TB | `rtl-uvmf-environment` 提供 UVM/Verilator 全帧 scoreboard、VCD 独立解码、负例注入（1 字节篡改检出 1 mismatch）等 |

## 3. 综合、时序、存储与物理

| 维度 | 本版 | 旧工程 |
|---|---|---|
| 综合对象 | 关键模块逐个综合（12/15 可 elaborate；line_store、substream_mux 前端资源超限，pixel_frontend 触发 yosys-slang 断言） | 整机 Yosys 综合：pre-techmap 109,655 cells（107,245 逻辑 + 2,410 RAM）；mapped 3,597,655 cells |
| 时序 | **模块级、理想互连、无布局**；约束 ABC（buffer/upsize/dnsize）：pqr RAM 160,753 µm²、寄存器间 **10.25 ns**；mode_commit 531,280 µm²、寄存器间 **3.00 ns**，残余 I/O 路径 -4.65 ns；**判定 10 ns / ABC 优化目标 8 ns（`-D 8000`）** | **整机** 10 ns STA：max arrival 22,812,966 ns、slack **-22,812,956 ns（未收敛）**；报告明确归因于极大扇出、输入转换与 Liberty 外推 |
| 存储器 | pqr predictions 2048×8 同步 1R1W；OpenRAM 宏映射，**DRC 0 违例、LVS Netlists match**；Liberty 为解析延迟（2048 深 SPICE 特征化单次瞬态 >30 min，LIMITED）；其余缓存仍为触发器 | 保留 1,106 RAM / 4,354,351,680 bit；小阵列转触发器；256×8 硬宏有 GDS/LEF/SPICE/PEX/RC，但 PEX 读失败仍在修复（`physical-01` 明确未签核） |
| 物理 | 仅宏级签核与理想互连 STA；无 PEX、布局、CTS、布线 | 有 SRAM 硬宏、PEX/RC、floorplan 研究；Liberty/CTS/布线/SPEF/STA **未完成** |
| 证据治理 | G5 = **PASS（最终 83/83）**、G6 = **LIMITED** 明示；首轮 71/83 的 12 项 FAIL、SIMPLE422 参考观测风险、修复内容和 6132 个底部填充样本计数均保留 | 阶段 00–08 记为流程/证据 pass，但时序与物理 signoff 明确未完成 |

### 3.1 时序与面积口径限制（必读）

本节表格中的时序与面积**不构成等时序条件下的 PPA 比较**，原因：

- **两侧均未完成 Pre-CTS 时序收敛**：本版 G7 = `NOT_RUN`（`physical/` 为空），
  根本不存在 Pre-CTS STA；旧工程只有 16×8 FF-RAM 小块的完整 post-route STA
  与纯逻辑 STA，`P00-physical-feasibility.md` 明确“尚不能宣称全 DSCE 已完成
  RAM 物理实现或时序闭合”。
- **时钟周期目标不一致**：9 月版 `dsce_rtl_cmodel` 的 `constraints/fhd60.sdc`
  为 **4.000 ns**（文件自述“no implemented STA is implied”）；11 月版
  `chronon_dsce` 为 **10 ns**（`ff_ram_16x8.sdc` 与运行期生成的
  `p04_fulltop.sdc` 单行占位）；本版**判定 10 ns、ABC 优化目标 8 ns**
  （`-D 8000`）。三版之间与本版内部都不统一。
- **面积口径不同**：本版为**模块级** µm²（pqr、mode_commit），旧工程为
  **整机** cells；范围不同，不可直接相减或比大小。
- **约束文件状态**：本版仓库内**无 `.sdc`、无 STA `.tcl`**（约束只在运行目录
  `/home/zys/devdisk/dsce-runs/G6/synth/*/sta.tcl`）；旧工程唯一的 `read_sdc`
  在 `repairs/physical-01/tests/ff_ram_16x8_flow.tcl`，加载的是 16×8 小测试块
  SDC，`p04_fulltop.sdc` 为 10 ns 占位且无任何流程加载。
- **宏时序**：本版 2048×8 宏 liberty 为解析延迟（SPICE 特征化 LIMITED）；
  旧工程 256×8 硬宏的 PEX 读失败仍在修复（`physical-01` 未签核）。

因此面积/时序对比只作“方法与量级”参考；任何“更快/更小”的结论都必须先统一
时钟目标、完成 Pre-CTS 收敛并对齐面积口径。

## 4. 实现质量评估（定性）

**旧工程更强之处**

- 验证完备性与补充证据：旧工程仍有 1080p 大图、UVM 全帧 scoreboard/VCD 审计和
  独立解码负例；本版最终 83 项矩阵已达 **83/83**，但 1080p 与 UVM 仍缺失。
  两侧逐拍事件总量因通道定义和矩阵口径不同，不按数量直接判优劣。
- 存储/物理探索深度：整机 RAM 保留清单、硬宏 GDS/LEF/PEX/RC、物理容量规划。

**本版更强之处**

- 结构显式化：124 条实例级连接、8 个 fanout 适配器、按目的端口深度实例化的
  延迟通道，使连接和队列语义可由生成物审计；旧工程部分数据通路合并、
  自研队列原语与模块边界耦合度更高。
- 生成一致性：case 配置包特化、接口扁平化前端、可复现的生成/审计链。
- 模块级时序工程：约束 ABC 缓冲流把 pqr 从 WNS -119.87 ns 收敛到 -0.25 ns、
  寄存器间 10.25 ns；旧工程整机时序未做同类缓冲优化且远未收敛。
- 宏级签核：OpenRAM 2048×8 1R1W 宏 DRC 0 违例、LVS match，报告与散列完整。

**本版主要质量风险**

- **1080p 与 UVM 仍缺失**：G5 的 83/83 门槛已达到，但大图、任意几何和系统级
  scoreboard/VCD 覆盖不能与旧工程等同。SIMPLE422 的 11 项已在最终矩阵通过；
  首轮参考 observer 越界/冲突观测仍保留为风险，不据此声称原 C observer 对任意输入
  无 UB。底部 partial-slice 只按窄化规则排除并计数填充行，范围内错误仍硬失败。
- Lint 依赖 256 条 waiver：站点或规则漂移时必须重新审计，不能用全局 `-Wno-*`。
- RAM 映射仅在单一模块验证；宏 Liberty 无 SPICE 特征化，无 PEX/布局。

**结论**：本版在最终 83 项 RTL 矩阵上已达到 **83/83**，与旧工程的该项数量门槛持平；
旧工程在 1080p、UVM/独立解码和物理探索上仍有额外优势，本版在结构显式化、
生成一致性与模块级时序方法上更好。两个版本都不是时序/物理 signoff 完成体，
且本版 G6/G7 结论不受 G5 PASS 影响。

## 5. 本版 token 消耗（Claude 会话记录审计）

范围：`~/.claude/projects/-home-zys-devdisk-dsce-v2` 下全部 `*.jsonl`
（134 个会话文件；按 `message.id + requestId` 去重，共 7,745 个有效 API
response）。快照时间窗：2026-11-27T13:20Z 至 2026-12-07T16:14Z；
当前会话仍在进行，故状态为 **LIMITED**（快照，不是最终总计）。
审计产物：`reports/token-usage-dsce-v2.json`。

| 模型 | input | output | cache creation | cache read | observed total |
|---|---:|---:|---:|---:|---:|
| kimi-k3.1-pro | 19,506,775 | 2,928,953 | 0 | 2,141,647,533 | 2,164,083,261 |
| deepseek-flash | 3,087,408 | 1,913,410 | 0 | 1,191,349,376 | 1,196,350,194 |
| kimi-for-coding | 1,622,836 | 928,874 | 0 | 75,593,322 | 78,145,032 |
| `<synthetic>` | 0 | 0 | 0 | 0 | 0 |
| **合计** | **24,217,019** | **5,771,237** | **0** | **3,408,590,231** | **3,438,578,487** |

说明与限制：

- `observed total` 是四类记录值的算术和；`cache read` 在多次请求中重复覆盖
  相同上下文，**不能**解释为独立新 token，也不能直接当作账单 token。
- 本批会话记录中 `cache_creation_input_tokens` 及 5m/1h 细分均为 0
  （提供方未报告或未记录），因此缓存写入成本无法从记录中审计。
- 统计包含本项目的交互会话与子代理（sidechain）记录；`<synthetic>` 为
  无 usage 的合成消息。
- **费用金额：null**。项目规则要求只有取得适用于实际账户与模型的输入、
  输出、缓存写入/读取及其时长的计费规则后，才能换算金额；当前没有该类
  规则，故不提供美元/人民币估算，避免伪精确数字。若提供计费规则，可按
  上表四类 token 直接计算。
- 对照：旧工程 `chronon_dsce` 自报（`logs/stage-08/token-summary.json`，
  模型 `k3.1-pro`、reasoning max）阶段 00–07 已结算
  prompt 1,150,327,503（其中 cached 1,143,088,501）、completion 1,511,426、
  total **1,151,838,929**；含 stage08 探测为 **1,242,315,015**。该口径来自
  旧工程的 Kimi/FM-Agent 审计，与本报告 Claude 会话口径（模型、缓存记账和
  会话范围均不同）**不可直接相加或对比**。

## 6. 建议

1. 本版最终 83 项矩阵已 **83/83 PASS**；下一项验证缺口是至少一个真实 1080p 运行，
   并补充 UVM/独立解码等系统级证据。首轮 12 项 FAIL 已分别修复并由同一最终工作树
   完整重跑，不再作为当前 G5 阻塞项；其历史证据仍保留。
2. 保持 256 条 lint waiver 的逐站点复核机制，禁止改成全局规则关闭。
3. 复用旧工程/`rtl-uvmf-environment` 的 UVM 全帧 scoreboard 与 VCD 审计
   作为本版系统级补充，而不是重新发明。
4. 时序继续沿约束 ABC 路线推进；pqr 的 0.25 ns 与 mode_commit I/O 路径
   需 RTL 流水/结构优化。
5. token 账单需另行提供计费规则后计算；本报告只交付可复核的会话用量。
6. 时序/面积口径治理：把 STA 约束落成仓库内文件（`.sdc` 或随仓库提交的
   `sta.tcl`），统一 ABC `-D` 与 STA 判定周期，并在所有面积/时序结论旁标注
   “模块级/整机、理想互连/布线后、判定周期”；跨版本比较前先对齐这三项。
