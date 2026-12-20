# 双核 DSCE 的 4 ns 整机时序与验证

本页保留首次达到 4 ns 的基线。后续驱动调整、局部布线和整机复测见[4 ns 裕量报告](margin.md)。

**双核 DSCE 在 4 ns（250 MHz）下通过布局前时序检查，标准单元面积 3.797 mm²。** 与[200 MHz 版](ich-rc.md)相比，固定帧仍用 1,008,286 拍，按通过的时钟周期折算从 5.04 ms 缩短至 4.03 ms，耗时减少 20%。最差建立裕量为 +0.061189 ns，保持裕量为 +0.085868 ns。这一结论限于固定配置和理想时钟，尚未进行布局布线。

## 从 5 ns 到 4 ns，哪一拍最紧

[200 MHz 版](ich-rc.md)把 ICH 比较分到了两个已有的状态中。把同一网表的时钟收紧到 4 ns，整机最差建立裕量为 −0.860329 ns，建立总负裕量为 −17,243.77 ns。[关键路径](evidence/ich-rc/250MHz-setup.rpt)从命令队列发出，经过码率控制（RC）的缓冲区模型和事件判断，到达事件队列。单独优化 ICH 无法消除这里的违例。

这次调整利用数据就绪到消费之间已有的周期。图中的寄存器都在原有时钟边沿采样。两核的握手、请求次数和每组像素的处理拍数保持不变。

```mermaid
flowchart LR
  subgraph I["ICH 候选选择"]
    direction LR
    A["原图分量收齐"] --> B["8 组并行<br/>每组 4 项比两层"]
    B --> C["寄存 8 个得分与索引"]
    C --> D["再比三层<br/>同分选小索引"]
    A --> E["独立检查误差阈值"] --> F["寄存命中"]
    D --> G["选择像素"]
    F --> G
  end
  subgraph R["码率控制"]
    direction LR
    K["上一次更新后的状态"] --> L["并行计算首行、次行、其余行偏移"]
    L --> M["寄存 3 个偏移"]
    M --> N["选择本行偏移"]
    O["新命令的行号"] --> N
    N --> P["缓冲区模型与事件判定"] --> Q["写入事件队列"]
  end
```

- [ICH](../rtl/arch2code/user/ich_impl.svh) 将 4 组各 8 项调整成 8 组各 4 项。绝对差和加权求和所在的第一拍少做一层比较。紧凑配置的距离计算使用无符号 16 位样本，在响应入口和比较时检查高位。通用配置保留有符号 32 位输入。更新历史表时，用并行前缀运算定位第一个空位或匹配项。
- [RC](../rtl/arch2code/user/rate_control_impl.svh) 先计算三种可能的行偏移。后续命令到达时只需按行号选择，乘法和溢出检测能更早启动。复位时初始化所有候选，处理连续命令时使用刚更新的分数余量、扣减值和钳位状态。

### 其余关键路径

| 模块 | 缩短组合路径的方法 | 核对的行为 |
|---|---|---|
| [预测、量化与重建](../rtl/arch2code/user/pqr_impl.svh) | 当前行返回时先滤波，等待原图期间更新中点 | 左侧重建值与原图同拍返回时，使用更新前的左值 |
| [模式提交](../rtl/arch2code/user/mode_commit_impl.svh) | 并行求残差位数，再选槽位。非负误差按位或后求位数，与最大值的位数相同 | 按最后写入者选择残差，保存状态仍用精确最大值 |
| [块预测](../rtl/arch2code/user/block_prediction_impl.svh)与[平坦度检测](../rtl/arch2code/user/flatness_impl.svh) | 并行比较预测候选，按窗口内相对位置选样 | 同分优先级和边界样本保持一致 |
| [子流复用](../rtl/arch2code/user/substream_mux_impl.svh) | 并行计算各子流的补充起点。完成一次补充后，直接按整字宽度判断余量 | 空间不足时保留已提交字节数、错误顺序和重试行为 |
| [帧输出](../rtl/arch2code/user/frame_output_impl.svh) | CBR 用行号乘以固定块长定位，VBR 保留逐切片偏移 | 稀疏字节使能、同组冲突重放及背压期间数据稳定 |

### 接口复位约定

原先 `rst_n` 直接门控压缩码流和帧状态的有效信号。输入与输出各预留 2 ns 后，4 ns 周期里这两条直通路径已没有组合逻辑预算。[原最差路径](evidence/ich-rc/250MHz-io_setup.rpt)差 0.294671 ns。

新版用同步复位清除输出状态和待发送标志。**接收端必须在采样到低电平复位的边沿忽略握手。** 在该边沿之前，背压下保持的有效信号仍可能为高。复位边沿之后有效信号清零，旧帧的待写数据同时失效。要求复位一拉低就立即撤销有效信号的接收端，需要先确认接口兼容性。

OpenSTA 对[输入直达输出](evidence/clock-4ns/250MHz-io_setup.rpt)明确返回 `No paths found.`。表中此项记为无路径，不赋予数值裕量。同步复位输入仍受约束，所有输入到寄存器和寄存器到输出的建立与保持报告均须有实际路径。缺失文件、空报告或截断路径会使审查失败。

## 整机时序

测试采用 96×64 RGB444、8 bpc、CBR，切片为 32×32，启用紧凑 PQR 和行存储。Yosys 与 ABC 在 OpenROAD-flow-scripts 的 Nangate45 平台用 4,000 ps 目标映射，工艺库为 NangateOpenCellLibrary，TT、1.1 V、25 °C。合并两核和全部通道后，完成驱动缓冲、复位树和常量输出处理，再使用 OpenROAD 内嵌的 OpenSTA 检查整机。

[本次约束](evidence/clock-4ns/250MHz.sdc)与[上一版 4 ns 约束](evidence/ich-rc/250MHz.sdc)一致。输入和输出延迟各 2 ns，输出负载 20 fF，没有假路径或多周期例外。下表列出两个版本在 4 ns 下的最差裕量。

| 路径 | 200 MHz 版按 4 ns 复测 | 本版按 4 ns 实测 |
|---|---:|---:|
| 建立 | [−0.860329 ns](evidence/ich-rc/250MHz-setup.rpt) | [+0.061189 ns](evidence/clock-4ns/250MHz-setup.rpt) |
| 保持 | [+0.085868 ns](evidence/ich-rc/250MHz-hold.rpt) | [+0.085868 ns](evidence/clock-4ns/250MHz-hold.rpt) |
| 寄存器间建立 | [−0.860329 ns](evidence/ich-rc/250MHz-reg2reg_setup.rpt) | [+0.061189 ns](evidence/clock-4ns/250MHz-reg2reg_setup.rpt) |
| 输入建立 | [−0.356175 ns](evidence/ich-rc/250MHz-input_setup.rpt) | [+0.341684 ns](evidence/clock-4ns/250MHz-input_setup.rpt) |
| 输出建立 | [−0.442732 ns](evidence/ich-rc/250MHz-output_setup.rpt) | [+0.232794 ns](evidence/clock-4ns/250MHz-output_setup.rpt) |
| 输入直达输出建立 | [−0.294671 ns](evidence/ich-rc/250MHz-io_setup.rpt) | [无路径](evidence/clock-4ns/250MHz-io_setup.rpt) |

[时序和门级联合结果](evidence/clock-4ns/timing.json)中，建立与保持的总负裕量均为 0，未约束端点、缺失输入输出延迟、驱动规则违例均为 0。[输入保持](evidence/clock-4ns/250MHz-input_hold.rpt)和[输出保持](evidence/clock-4ns/250MHz-output_hold.rpt)也分别检查。

**最后 10 条建立违例都在 PQR。** 第一次合并两核并完成驱动修复后，[最差 20 条路径中有 10 条违例](evidence/clock-4ns/before-pqr-setup.rpt)，均从复位输入进入 PQR，最差裕量 −0.323555 ns。原因是左侧重建值的就绪信号等于 `rst_n`，把它放在中点旁路的选择条件里，会让复位穿过有符号余数运算。中点寄存器已有优先级更高的同步清零分支，可以删掉旁路选择中的重复判断。

用 Yosys 展开两个版本的 PQR 及各自的五个叶子，切开触发器，将相同输入和当前状态送入两个版本。[SAT 对照](evidence/clock-4ns/pqr-transition.csv)逐核验证模块输出和下一状态一致，每核对应 75 组状态端口。检查范围仅限此次 PQR 改动。复位期间的内部组合值可有差异，例如左侧样本同时到达时，旁路值可能不同，但复位边沿采样的中点仍为零。

[最终最慢路径](evidence/clock-4ns/250MHz-setup.rpt)从命令队列 `channel_052` 的读指针开始，到 RC 事件存储的 `event_bank[8].entries[2][7]` 结束。数据到达时间为 3.900023 ns，要求时间为 3.961212 ns。RC 和 PQR 的最小裕量分别只有 61 ps 和 69 ps。布线和时钟树带来的额外延迟可能耗尽这部分裕量，250 MHz 仍需物理实现验证。

[本版按终点归类的最差建立裕量](evidence/clock-4ns/endpoint-slack.csv)来自同网表第二次 4 ns 分析。下表选取每种逻辑在两核中的较小值。旧版数值由[5 ns 终点报告](evidence/ich-rc/endpoint-slack.csv)减去 1 ns 折算，输入输出延迟不变。

| 终点所在模块 | 上一版折算至 4 ns | 本版实测 4 ns |
|---|---:|---:|
| RC | −0.860329 ns | +0.061189 ns |
| ICH | −0.615550 ns | +0.667164 ns |
| PQR | −0.653685 ns | +0.069009 ns |
| 模式提交 | −0.455925 ns | +0.117173 ns |
| 平坦度 | −0.173016 ns | +0.152675 ns |
| 块预测 | −0.001576 ns | +0.106789 ns |
| 子流复用 | −0.113584 ns | +0.405252 ns |
| RC 响应队列 | −0.746793 ns | +0.183974 ns |

## 面积与存储代价

OpenROAD [单元清单](evidence/clock-4ns/cell_usage.rpt)记录了 2,173,219 个标准单元，其中 348,603 个触发器。用 Liberty 库单元面积乘以数量，按[模块](evidence/clock-4ns/area.csv)汇总。下表给出两核合计值，PQR 行合计控制模块与 5 个计算叶子，便于比较滤波逻辑移动前后的总面积。对应的[旧版清单](evidence/ich-rc/area.csv)采用相同口径。未使用 SRAM 宏，未计入走线与布局留白。

| 模块 | 上一版面积（mm²） | 本版面积（mm²） | 变化 |
|---|---:|---:|---:|
| RC | 0.082457 | 0.081326 | −1.37% |
| ICH | 0.265620 | 0.271467 | +2.20% |
| PQR | 0.053413 | 0.054672 | +2.36% |
| 模式提交 | 0.194677 | 0.197074 | +1.23% |
| 平坦度 | 0.068078 | 0.047599 | −30.08% |
| 块预测 | 0.052540 | 0.051938 | −1.15% |
| 子流复用 | 0.600917 | 0.591976 | −1.49% |
| 帧输出 | 0.503230 | 0.496823 | −1.27% |
| 全部通道 | 0.358316 | 0.358316 | +0.00% |
| 整机 | 3.824815 | 3.796756 | −0.73% |

Yosys 和 slang 在映射前统计 178 个模块，得到 [352 个存储阵列](evidence/clock-4ns/storage-review.csv)。RAM 共 313,154 位（38.227 KiB），ROM 共 1,920 位（0.234 KiB）。深度超过 16 的阵列最宽 64 位。非通道阵列最宽 117 位，68 个浅队列保留 144 至 232 位的完整通道消息。逻辑写端口最多 12 个，集中在按组并行更新的浅表。

[独立寄存器](evidence/clock-4ns/storage-modules.csv)由 49,406 位变为 49,654 位，净增 248 位。ICH 增加 290 位，RC 增加 198 位，帧输出减少 192 位，子流复用减少 48 位。与 RAM、ROM 相加为 364,728 位。此处记录映射前的逻辑容量，映射后的触发器数还受常量折叠和存储展开影响。

[按信号核对 RC 触发器](evidence/clock-4ns/rc-offset-storage.csv)可以解释每核增加的 99 位。三种行偏移在当前配置下只需要两组 32 位寄存器，次行与后续行共用一组。扣减值从 18 位变为 32 位，分数余量从 11 位变为 32 位，因此还需计入 14 位和 21 位，合计 64 + 14 + 21 = 99 位。

两核 RC 事件队列共 32 组，深度 4，每字 40 位，单读单写。对[两版网表逐字核查](evidence/clock-4ns/rc-event-storage.csv)，每字均有 4 位接常零，128 个字合计使用 4,608 个触发器。[83 项数值范围](evidence/clock-4ns/ranges.csv)覆盖像素、ICH 和残差的紧凑表示。

## 怎样判断改动没有增加帧周期

1. 候选版本先跑 [8 项子集](evidence/clock-4ns/first-subset.csv)。本轮关键节点扩展到 [83 项](evidence/clock-4ns/rtl-matrix.csv)，其中包括 58 项功能、24 项内部反压和 1 项重建实例复位。逐例核对压缩码流、重建样本、Chronon 通道事件和上一版周期数。
2. [同实例复位和外部反压](evidence/clock-4ns/recovery.json)另行统计。在输入、编码、输出阶段分别复位，最终帧经历 588 拍码流停顿和 5 拍状态停顿，785 个输出拍全部匹配。连续处理下一帧前仍需复位。[帧存储测试](../tests/frame_bank/frame_test.sv)另覆盖 CBR 和 VBR 的输出停顿中复位、状态有效时复位和冲突重放前复位。
3. [RC 新旧实现逐拍对照](evidence/clock-4ns/rc-compare.csv)覆盖 360,000 拍、280,580 条接受命令和 72,299 个事件。[复用器对照](evidence/clock-4ns/mux-compare.csv)覆盖 141,687 拍，包括特意构造的超长元素、溢出、欠载和重试。两项均用 RGB444 8 bpc CBR、RGB444 16 bpc VBR 和 Native 4:2:2 8 bpc CBR 三种配置。错误计数表示测试触发的次数。
4. [Verilator 去除豁免后对照](evidence/clock-4ns/lint-summary.csv)共 7 个用例、各两种配置。没有新增警告，也没有超宽拼接或越界选择。紧凑配置仍有 51 条截断、47 条扩展警告，可按[具体源码行](evidence/clock-4ns/lint.csv)复核。
5. [门级固定帧](evidence/clock-4ns/gate.txt)使用与 STA 相同的网表。零延迟仿真核对 18,432 个输入分量和 6,276 个输出字节，结束周期从 0 编号，末拍编号 1,008,285。只有固定帧做了门级回放，83 项矩阵在 RTL 层运行。

### 复核方法

在仓库根目录运行下列命令。前两项使用 Icarus Verilog。新旧实现对照需要 Verilator，传入 200 MHz 版的两个实现文件和同一份用例配置包。多个包可按顺序追加。

```bash
python3 tests/test_lookup_rate.py
python3 tests/test_frequency_datapath.py
python3 tests/compare_rate_control.py "$PREVIOUS_RC" "$CASE_PACKAGE"
python3 tests/compare_mux.py "$PREVIOUS_MUX" "$CASE_PACKAGE"
python3 tests/check_hardware_evidence.py
```
