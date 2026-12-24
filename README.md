# DSCE v2 开发报告

DSCE 是显示流压缩编码器（Display Stream Compression Encoder）。它接收像素和编码参数，把图像切成可独立编码的矩形区域（slice）并分别编码，最后按规定的顺序输出压缩码流。

## 硬件指标

**[切片引擎从 24 个减到 18 个](reports/tri.md)，FHD 编码周期从 3,493,697 降到 3,349,695。** 三带版使用 `DSCE_RUNTIME_WORKERS=3`。[Verilator 整帧仿真](reports/evidence/tri/parallel.csv)输出 2,073,732 字节，与 C Model 逐字节一致。单引擎[平均行内组间隔](reports/evidence/tri/cadence.csv)从 102.60 降到 72.63 拍，组处理速率提高 41.28%。按 250 MHz 折合 **74.63 fps**，60 fps 需要约 201 MHz。输入允许反压。

[三类行存储](reports/evidence/tri/banks3.csv)包含 18 个 640×24 位输入槽、18 个 640×24 位原图阵列、54 个 640×8 位重建低位阵列和 18 个 256×6 位色度高位阵列。逻辑容量 **104.625 KiB**，宏分配 **126 KiB**。[R6 单端口 256×8 位宏](reports/evidence/tri/r6.csv)从 726 个减至 504 个，按 LEF 外形节省 **1.586 mm²**。[Yosys / ABC](reports/evidence/tri/cells.csv) 用 Nangate45 典型角库映射适配层、原图前端和重建行逻辑，计入行存储宏后，这部分面积从 5.355 降到 **3.724 mm²**，减少 **30.47%**。再计入 [ICH、块预测、模式提交和切片控制器](reports/evidence/tri/area.csv)，覆盖范围内的面积估计从 11.369 降至 7.933 mm²。整机面积仍待测量。

[OpenROAD 和 OpenSTA 的模块检查](reports/evidence/tri/margin.csv)使用 4 ns 周期、输入输出各 2 ns、20 fF 负载，无时序例外。六个模块的寄存器间建立裕量最小为 +0.826 ns，五个模块的接口路径仍有建立违例。上述帧率为周期折算，整机 250 MHz 和不可反压的视频输入尚未验证。脚本默认的[水平版](reports/runtime.md)保留 6 个引擎。

此前的优化依次涉及[窗口复用](reports/window.md)、[并行调度](reports/schedule.md)、[ICH 与块预测流水化](reports/response-pipe.md)、[提前检测平坦度](reports/early-flat.md)、[模式配置合并](reports/mode.md)、[PQR 结果间隔](reports/pqr-interval.md)、[组内并发调度](reports/group.md)、[三分量 PQR](reports/vector.md)、[切片对并行](reports/stripes.md)、[ICH、模式提交与码率反馈](reports/feedback.md)、[逐行缓存](reports/rows.md)和[共享行槽与高位打包](reports/packed.md)。

[优化前的运行时配置顶层](reports/runtime.md)已在同一实例连续完成 VGA → 720p → FHD → 800×600，帧间无需重编译或外部复位。采用 RGB444、8 bpc、8 bpp CBR 和 320×8 切片。FHD 用 337,321,635 拍。下列面积和时序属于固定配置版本。

**固定 FHD 配置**采用 1920×1080 RGB444、8 bpc、8 bpp CBR 和 960×8 切片。Verilator 输出 2,073,732 字节，与参考 C Model 完全一致。编码耗时 328,725,849 拍，按 250 MHz 折算约 1.315 秒，尚不能实时编码。[Yosys 存储审计](reports/evidence/frame-sizes/fhd-storage.csv)统计 RAM 80.86 KiB，深度超过 16 的阵列位宽均不超过 64 bit。

FHD 在 Nangate45 TT 上经 Yosys / ABC 映射和缓冲修复后，标准单元面积为 9.052152 mm²。OpenSTA [4 ns 布局前分析](reports/evidence/frame-sizes/buffered.json)的建立裕量为 **+0.026687 ns**，保持裕量 +0.084994 ns。最紧路径位于像素前端，布线后能否达到 250 MHz 仍待验证。

**96×64 历史基线**在 4 ns（250 MHz）下的整机布局前建立裕量从 +0.232794 ns 提高到 +0.472222 ns，标准单元面积 3.775588 mm²。 固定帧仍用 1,008,286 拍，折算 4.03 ms。最紧的路径位于子码流复用器，整机布线后的时序仍待验证。

[Linux 帧尺寸矩阵](reports/frame-sizes.md)保留 83 项、日常 8 项。25 种 VGA 至 FHD 配置通过 C 模型对照和帧接口测试。日常 6 项通过 G5，另 2 项通过整帧外部码流对照。新矩阵尚未完成全量 G5。

下表的硬件测试配置为 96×64 RGB444、8 bpc、CBR，切片大小为 32×32，开启紧凑 PQR 和行存储。采用 OpenROAD-flow-scripts 的 Nangate45 平台与 NangateOpenCellLibrary 标准单元库，典型角（TT）、1.1 V、25 °C。

| 整机指标 | 96×64 历史基线 | 工具与证据 |
|---|---|---|
| 标准单元 | 2,142,097 个，含 348,644 个 DFF | Yosys / ABC 映射，OpenROAD [单元统计](reports/evidence/pipeline/cell_usage.rpt)与[模块面积](reports/evidence/pipeline/area.csv) |
| 250 MHz，4 ns | 建立 +0.472222 ns，保持 +0.085868 ns | OpenSTA [建立路径](reports/evidence/pipeline/250MHz-setup.rpt)与[保持路径](reports/evidence/pipeline/250MHz-hold.rpt) |
| 寄存器间建立 | +0.472222 ns | OpenSTA [子码流复用器路径](reports/evidence/pipeline/250MHz-reg2reg_setup.rpt) |
| 建立与保持总负裕量 | 均为 0 ns，未约束端点 0 个 | OpenSTA [整机分析](reports/evidence/pipeline/timing.json) |
| 单帧性能 | 1,008,286 拍，4 ns 下折算 4.03 ms | Verilator [固定帧统计](reports/evidence/pipeline/frame.json) |
| 上轮功能验证 | 58 项功能、24 项内部反压、1 项重建实例复位 | Verilator [逐项结果](reports/evidence/pipeline/rtl-matrix.csv)与固定帧[零延迟门级回放](reports/evidence/pipeline/gate.txt) |

[4 ns 裕量与局部布线报告](reports/pipeline.md)记录了帧输出寄存、模式提交和子码流复用器的改动。整机的输入和输出延迟各 2 ns，负载 20 fF，无时序例外。面积只计标准单元，未使用 SRAM 宏。码流和帧状态输出同步复位，接收端须忽略复位边沿的握手。

OpenROAD 对六个关键模块分别做了[局部放置](reports/evidence/pipeline/local-placement.csv)和[全局布线](reports/evidence/pipeline/local-routing.csv)。模式提交直接布线后建立裕量为 −1.127 ns，增加长线缓冲并修复电气违例后为 +0.288 ns。实验采用理想时钟，额外缓冲仅计入局部面积。

[性能报告](reports/performance.md)介绍窗口取数和流水化写入。[同实例复位与反压补测](reports/evidence/pipeline/recovery.json)的 785 个输出拍全部匹配，连续送帧前仍需复位。[无豁免 Verilator 检查](reports/evidence/pipeline/lint-summary.csv)覆盖 14 组配置与模式组合，没有新增警告。

此前基于上一版的 [RTLScout 整机复测](reports/scout-predict.md)显示移位候选仅节省 0.0064% 面积，整机最差时序和吞吐率未变，保留原 RTL。

### 存储容量与位宽

Yosys 0.68+118 与 slang 对 178 个模块重新统计。整机推断 **RAM 38.227 KiB，ROM 0.234 KiB**，加上 49,698 位独立寄存器，共 364,772 位。[全部阵列规格](reports/evidence/pipeline/storage-review.csv)按同类型合并，1 KiB 为 8,192 位。

| 主要存储 | 数量 | 每组深度 × 位宽 | 每组逻辑端口 | 合计 |
|---|---:|---:|---|---:|
| RGB 原图 | 6 | 384 × 64 位 | 1 读 1 写 | 18 KiB |
| 帧输出载荷 | 16 | 408 × 8 位 | 1 读 1 写 | 6.375 KiB |
| 块预测历史 | 2 | 3 × 117 位 | 1 读 1 写 | 702 位 |
| 子码流输出 | 64 | 34 × 8 位 | 1 读 1 写 | 2.125 KiB |
| 比特平衡缓冲 | 12 | 24 × 64 位 | 2 读 1 写 | 2.250 KiB |
| 模式提交重建行 | 6 | 32 × 32 位 | 1 读 1 写 | 0.750 KiB |
| PQR 残差 | 2 | 4 × 34 位 | 1 读 9 写 | 272 位 |
| 模式提交残差 | 2 | 4 × 51 位 | 3 读 9 写 | 408 位 |
| 模式提交的 ICH 候选像素 | 2 | 3 × 64 位 | 17 读 5 写 | 384 位 |
| 模式提交有效范围 | 2 | 3 × 1 位 | 17 读 7 写 | 6 位 |
| RC 事件队列（映射前） | 32 | 4 × 40 位 | 1 读 1 写 | 5,120 位 |

[逐字核对映射网表](reports/evidence/pipeline/rc-event-storage.csv)后，RC 事件队列每字高 4 位均接常零，实际每字使用 36 个触发器，整机共 4,608 个，与上一版相同。[RC 缩放值与调整计数器](reports/evidence/pipeline/rc-scale-storage.csv)仍为 9 位。

本配置的非通道阵列字宽均不超过 **117 位**，深度超过 16 的阵列均不超过 **64 位**。仍有 68 个短队列保存 144 至 232 位的完整通道消息。[存储优化报告](reports/single-write.md)说明 352 个阵列的统计方法和变化。

固定配置下每个像素前端分四拍预取，单拍读取从 768 位降至 192 位。全机单个阵列的逻辑写端口最多 12 个，帧载荷按切片奇偶分组，冲突时补写一拍。未验证对应的 SRAM 宏。

## C Model 基线与下载方式

开发基线是 **DSC C Model V1.63**（2021 年 6 月 23 日发布）。DSC 1.2 指编码标准版本，1.63 指参考软件版本。

Agent 从原始 C 程序和码率配置出发，生成测试输入，先用原程序产生预期码流和重建样本，再独立构建拆分后的 C 实现。50 个基础组合与 8 个定向用例共完成 10,438 项比较，全部匹配。旧 RTL 未作为设计输入，随附的RTL 是本次开发产物。[基线范围与检查方法](reports/workflow.md)

1. 在 [VESA Display Compression Codecs](https://vesa.org/VESA%20Display%20Compression%20Codecs/) 的 **Download the Specs** 下选择 **Download Now**，或直接打开 [VESA 公开下载登记表](https://fs16.formsite.com/VESA/form714826558/secure_index.html)。
2. 勾选 **DSC** 并按页面要求登记。进入下载区后查找 DSC 的 C Model 软件包。公开登记页没有列出历史软件版本，无法确认当前是否仍提供 V1.63。
3. 解压后检查 `CHANGELOG.TXT` 的版本，再按[输入清单](SPEC/contract/input-manifest.json)核对源码和码率配置。[复现说明](reports/reproduce.md)附有 93 个文件的校验命令。

本快照以开发提交 `42874e3` 为基线，另合入帧输出改版 `d8afa07`、存储改版 `30be5a7` 及后续位宽优化（开发提交 `0eaac6f`）和[性能优化](reports/performance.md)（开发提交 `5038181`）及[存储端口优化](reports/ports.md)（开发提交 `c2be5e5`）、[单写端口改版](reports/single-write.md)、[预测与列号优化](reports/frequency.md)、[ICH 与码率控制优化](reports/ich-rc.md)、[4 ns 整机优化](reports/clock-4ns.md)、[裕量改进](reports/margin.md)和[帧输出与模式提交改版](reports/pipeline.md)（RTL 截至开发提交 `3c9bb3f`），包含 [Chronon 模型](chronon/)、[RTL 工程](rtl/)、[设计契约与实测记录](SPEC/) 和[各模型的 Token 统计](token-usage.json)。运行随附示例无需另行下载原始 C 模型。

## Agent 活跃时间与各模型的 Token 用量

**Agent 调用与运行合计约 149.9 小时**，包括模型响应和工具执行。统计将并行区间合并，同一时刻只计一次，排除会话之间的休息、等待新指令和可识别的人工答复时间。

- 有回合计时或配对工具调用记录的区间合计约 **86.93 小时**。长时间运行的工具按调用到返回计时。运行机器 CPU 型号 为 AMD RYZEN AI MAX+ 395 Radeon 8060S，CPU 最高主频 5.185 GHz，系统可见内存 62.44 GiB（约 67.0 GB）。
- 对缺少计时的部分，仅补入同一会话中以模型响应或调用报错结束、相邻事件间隔不超过 5 分钟的区间，新增约 **9.94 小时**；后续时序收敛、验收与报告整理的运行时间按估算另计 **53 小时**。阈值改为 3 分钟或 10 分钟时，总量分别约为 149.8 和 150.7 小时。

统计覆盖 2026 年 11 月 27 日至 12 月 21 日（UTC）。同一段上下文每次从缓存读取都会计入读取量。缓存写入量缺失，表中仅列出有记录的三项。[下载按模型统计的数据](token-usage.json)。

| 模型 | 输入 | 输出 | 缓存读取 |
|---|---:|---:|---:|
| `kimi-k3.1-pro` | 37,905,913 | 6,343,521 | 3,292,237,303 |
| `deepseek-flash` | 6,440,176 | 3,223,075 | 1,835,466,880 |
| `MiniMax-M4` | 1,994,849 | 574,020 | 98,969,312 |
| `deepseek-v4-pro` | 4,590,759 | 1,301,427 | 424,290,688 |
| `kimi-for-coding` | 188,147 | 48,260 | 14,135,839 |

## 结果一览

| 想了解的问题 | 本次结果 |
|---|---|
| [Agent 每一步拿到什么，交付什么？](reports/workflow.md) | 从 78 份函数规格整理出 15 类硬件模块、33 个实例和 124 条实例连接。Chronon 与 arch2code 共用这份连接定义。 |
| [哪些 RTL 由工具生成？](reports/rtl.md) | arch2code 生成模块接口和实例连线。状态机与队列控制在用户代码中实现。12 个算术函数另做 XLS 和手写 RTL 对照，共用 59,686 组输入。 |
| [如何判断该改模型、RTL 还是测试台？](reports/verification.md) | 最终通过 58 项功能、24 项反压和 1 项三重复位测试。门级零延迟回放另测一帧，6,276 字节全部匹配。 |
| [局部布线之后还剩多少裕量？](reports/pipeline.md) | 比较整机映射结果和六个模块的局部布线，说明模式提交的长线延迟及修复代价。 |
| [DSCE 如何达到 250 MHz？](reports/clock-4ns.md) | [早期设计](reports/word-width.md)在复位与寄存器间路径上都有违例。调整 ICH、RC、PQR 和输出复位后，4 ns 下建立和保持均通过布局前检查。 |
| [快照能复现哪些实验？](reports/reproduce.md) | 可构建 C++ 与 RTL 并比较一帧输出，也可从工程 YAML 重绘实例图。开发期全量测试与综合结果以记录为准。 |

## 架构与数据流

帧输入模块按切片分发像素。像素前端和行存储为预测提供数据，熵编码和子码流复用模块把结果组织成压缩数据块，最后由帧输出模块汇集。

下图展示预测、量化与重建（PQR）模块如何分发结果。每次计算的结果要送给模式提交模块和四个熵编码实例。深绿色模块负责同时分发，浅绿色的五个队列让接收端各自决定何时取走结果。

![从 arch2code 实例图提取的 PQR 结果广播路径](reports/figures/pqr.svg)

如果其中一个队列满了，其他四路也要等。这样上游重试时，已经空闲的接收端不会拿到重复结果。[逐拍示例](reports/rtl.md)说明这一等待何时解除。[打开 arch2code 完整实例图（SVG）](reports/figures/dsce.svg)可查看其余模块与队列。

## 给 Agent 安排的工作流

这个项目也考察了一个 AI 硬件设计问题。**给 Agent 一份能正确压缩图像的 C 程序，还需要补充哪些信息，才能判断它写出的硬件是否正确？** 例如，C 程序能算出重建像素，却没有规定下游停顿时哪个模块应保留结果。开发流程要求 Agent 先明确模块间的传输规则，再独立实现周期模型和 RTL，最后对照两边每一次收发。

先用原始 C 程序固定预期输出。随后把工作分成两条路径，一条用 Chronon 在软件中模拟每拍的状态变化，另一条用 arch2code 搭建 RTL 结构。两边共用接口定义，因此还要保留原始 C 作为独立参照，防止两边以相同方式理解错算法。

```mermaid
flowchart TD
    C["VESA DSC C Model 1.63 + 码率配置"] --> F["G0–G1 · 固定输入，拆分 C 函数"]
    C --> R["参考码流、参数集和重建样本"]
    F --> H["G2 · 定义模块、状态、存储与通道"]
    H --> M["G3 · Chronon 周期模型"]
    H --> A["G5 · arch2code 生成接口和连线"]
    F --> X["G4 · XLS 与手写算术逐值比较"]
    X --> V["手写状态机与算术接入 RTL"]
    A --> V
    V --> T["Verilator 仿真"]
    R --> D{"整帧结果一致？<br/>模型与 RTL 收发逐拍一致？"}
    M --> D
    T --> D
    D -->|有差异| B["定位首个分歧，修正实现或检查逻辑"]
    B -->|重新运行| D
    D -->|通过| S["G6 · Yosys / ABC 映射，门级回放与 OpenSTA"]
    S -.-> P["G7 · 布局布线与寄生参数提取，尚未开展"]
```
