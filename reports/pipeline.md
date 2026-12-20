# 4 ns 下的帧输出与模式提交改版

**帧输出加寄存器后，整机最差建立裕量从 +0.232794 ns 增至 +0.472222 ns。** 输出端口的最差裕量达到 +1.640775 ns，当前限制频率的是子码流复用器内部的寄存器路径。固定帧仍需 1,008,286 拍，250 MHz 下约 4.03 ms。

## 相同约束下的整机结果

使用 96×64 RGB444、8 bpc、CBR、32×32 切片，开启紧凑 PQR 和行存储。Yosys 0.68+118 与 ABC 按 4,000 ps 映射至 ORFS Nangate45 的 NangateOpenCellLibrary，典型角 TT、1.1 V、25 °C。OpenROAD 26Q2-1164 内嵌 OpenSTA 使用理想时钟。[本轮约束](evidence/pipeline/250MHz.sdc)与[上一轮](evidence/margin/250MHz.sdc)逐字节相同，输入输出延迟各 2 ns，输出负载 20 fF，同步复位受约束，无时序例外。

| 指标 | [上轮](margin.md) | 本轮 | 测量来源 |
|---|---:|---:|---|
| 最差建立裕量 | +0.232794 ns | +0.472222 ns | [OpenSTA 建立路径](evidence/pipeline/250MHz-setup.rpt) |
| 寄存器间建立 | +0.405252 ns | +0.472222 ns | [子码流复用器](evidence/pipeline/250MHz-reg2reg_setup.rpt) |
| 输入建立 | +0.341684 ns | +0.683848 ns | [复位到通道寄存器](evidence/pipeline/250MHz-input_setup.rpt) |
| 输出建立 | +0.232794 ns | +1.640775 ns | [像素输入就绪端口](evidence/pipeline/250MHz-output_setup.rpt) |
| 最差保持裕量 | +0.085868 ns | +0.085868 ns | [OpenSTA 保持路径](evidence/pipeline/250MHz-hold.rpt) |
| 标准单元面积 | 3.794392 mm² | 3.775588 mm² | [OpenROAD 按模块统计](evidence/pipeline/area.csv) |
| 单元数 | 2,168,793 | 2,142,097 | [OpenROAD 库单元计数](evidence/pipeline/cell_usage.rpt) |
| DFF 数 | 348,511 | 348,644 | 同上 |

[整机复测](evidence/pipeline/timing.json)使用同一网表。建立和保持总负裕量均为零，未约束端点和电气违例均为零。面积下降约 0.50%，仅计标准单元，未使用 SRAM 宏。各模块可查[最差端点](evidence/pipeline/endpoint-slack.csv)。

## 三处局部调整

1. **帧输出。** 原来需要在一个周期内完成载荷或头部选择、字节使能和输出驱动。现在收集结束时就把首拍装入输出寄存器，内部游标指向下一拍。接收端停顿时，数据、有效位和边界信息一起保持。最后一拍被接收后才报告状态。同步复位边沿的握手应忽略。
2. **模式提交。** 旧逻辑先把当拍到达的 PQR 结果合入已有候选，再做选择。现在 12 个已存候选与当拍输入分别求值，重叠写入仍以最新值为准。第 13 个候选使用组合逻辑，无需扩充候选队列。
3. **子码流复用。** 组末的计数检查和数据处理并行计算，统一用提交条件控制写入。组末请求需要重试时不会重复写入。复用器仍是当前整机最紧的路径。

代价集中在帧输出状态和两张浅表。[Yosys 存储清单](evidence/pipeline/storage-modules.csv)中独立寄存器从 49,562 位增至 49,698 位。映射后整机净增 133 个 DFF。RAM 313,154 位、ROM 1,920 位，三者合计 364,772 位。深度超过 16 的阵列最宽 64 位。[逐表核查](evidence/pipeline/storage-review.csv)显示，两组 3×64 位 ICH 像素表从 16 读 5 写变为 17 读 5 写，两组 3×1 位有效范围表从 16 读 7 写变为 17 读 7 写。这些是并行组合读取的逻辑端口。写口数和阵列容量均未增加。[RC 事件存储](evidence/pipeline/rc-event-storage.csv)每字仍为 36 个 DFF，[缩放寄存器](evidence/pipeline/rc-scale-storage.csv)仍为 9 位。

## 布线风险

OpenROAD 分别对六个模块做[局部放置](evidence/pipeline/local-placement.csv)和[全局布线](evidence/pipeline/local-routing.csv)。本轮重测模式提交，新增切片输出，其余四项沿用上轮未改动模块的数据。核对 338,422 个单元后，将 [2,714 个组合门的驱动选择](evidence/pipeline/drive-plan.csv)用于整机，对 51 种替换做 SAT 等价检查。局部布线新增的长线缓冲只计入局部面积。

| 模块 | 直接布线建立裕量 | 修复后建立裕量 | 修复后保持裕量 | 修复后面积 |
|---|---:|---:|---:|---:|
| 模式提交 | [−1.126925 ns](evidence/pipeline/mc-td-route.rpt) | [+0.287732 ns](evidence/pipeline/mc-td-clean.rpt) | +0.093121 ns | 114,224 µm² |
| 切片输出 | [+0.388995 ns](evidence/pipeline/so-td-route.rpt) | [+0.425538 ns](evidence/pipeline/so-td-clean.rpt) | +0.100576 ns | 9,553 µm² |

模式提交修复后比上轮多出 76.342 ps，但面积也由 110,641 µm² 增至 114,224 µm²。六个模块修复后均无负裕量或电气违例。局部测试使用内部接口预算，未覆盖整机复用器和跨模块布线。整机仍需放置、时钟树综合、详细布线和寄生提取才能判定 250 MHz 是否可交付。

## 验证范围

- [8 项子集](evidence/pipeline/first-subset.csv)和[83 项完整回归](evidence/pipeline/rtl-matrix.csv)通过。58 项功能、24 项内部反压和 1 项复位用例的周期数均与上轮一致。比对内容包括码流、重建和 Chronon 控制事件。[固定帧门级回放](evidence/pipeline/gate.txt)采用零延迟。
- [帧输出定向测试](evidence/pipeline/frame-bank.txt)覆盖 CBR、VBR、停顿中复位及非法 CBR 行。[同实例恢复](evidence/pipeline/recovery.json)在三个阶段复位，785 个输出拍全部匹配，另有 588 拍码流停顿和 5 拍状态停顿。
- [常规](evidence/pipeline/mode-compare.csv)和[紧凑](evidence/pipeline/modecompact-compare.csv)模式共对照 14,400 次提交，其中 7,200 次输入同时到达。[复用器对照](evidence/pipeline/mux-compare.csv)覆盖 141,687 拍，包括溢出、下溢和重试。
- [Verilator 检查](evidence/pipeline/lint-summary.csv)覆盖 14 组配置与模式组合，无新增警告。最后一处显式整数转换修正了位宽扩展警告。[映射与最终回归所用的 178 个模块](evidence/pipeline/frontend-comparison.csv)中，176 个 RTLIL 文件逐字节相同，另外两个仅源码位置属性不同。
