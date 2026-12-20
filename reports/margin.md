# 双核 DSCE 在 4 ns 下还剩多少时序裕量

本文记录上一轮测量。最新结果见[帧输出与模式提交改版](pipeline.md)。

**双核整机布局前最差建立裕量从 +0.061189 ns 提高到 +0.232794 ns，增加 171.605 ps。** 寄存器间的最差裕量提高到 +0.405252 ns。现在最紧的是码流输出端口。五个关键模块分别做了局部放置和全局布线，修复后最小建立裕量为 +0.211390 ns。输出端口和跨模块长线尚未做整机物理验证，250 MHz 仍有布线风险。

## 整机在同一约束下的变化

固定输入为 96×64 RGB444、8 bpc、CBR，切片大小 32×32，双核开启紧凑 PQR 与行存储。Yosys 0.68+118 和 ABC 以 4,000 ps 为目标映射到 ORFS Nangate45 的 NangateOpenCellLibrary，采用 TT、1.1 V、25 °C。OpenROAD 26Q2-1164 内嵌的 OpenSTA 在理想时钟下分析整机。[本轮 SDC](evidence/margin/250MHz.sdc)与[初版 SDC](evidence/clock-4ns/250MHz.sdc)逐字节一致，输入和输出延迟各 2 ns，负载 20 fF，同步复位受约束，无假路径或多周期例外。

| 指标 | [初版 4 ns](clock-4ns.md) | 本版 4 ns |
|---|---:|---:|
| 最差建立裕量 | +0.061189 ns | [+0.232794 ns](evidence/margin/250MHz-setup.rpt) |
| 寄存器间建立 | +0.061189 ns | [+0.405252 ns](evidence/margin/250MHz-reg2reg_setup.rpt) |
| 输入建立 | +0.341684 ns | [+0.341684 ns](evidence/margin/250MHz-input_setup.rpt) |
| 输出建立 | +0.232794 ns | [+0.232794 ns](evidence/margin/250MHz-output_setup.rpt) |
| 最差保持裕量 | +0.085868 ns | [+0.085868 ns](evidence/margin/250MHz-hold.rpt) |
| 标准单元面积 | 3.796756 mm² | [3.794392 mm²](evidence/margin/area.csv) |
| 标准单元数 | 2,173,219 | [2,168,793](evidence/margin/cell_usage.rpt) |
| DFF 数 | 348,603 | 348,511 |

[整机检查与门级回放](evidence/margin/timing.json)使用同一网表。建立与保持的总负裕量均为 0，未约束端点、缺失输入输出延迟和驱动规则违例均为 0。[输入保持](evidence/margin/250MHz-input_hold.rpt)和[输出保持](evidence/margin/250MHz-output_hold.rpt)均通过，[输入直达输出](evidence/margin/250MHz-io_setup.rpt)无路径。面积按 OpenROAD 单元直方图与 Nangate45 库面积相乘后求和，减少 2,364.208 µm²，约 0.062%。本版模块表的复用器数量汇总全部 MUX2 驱动规格，早期表只列 X1。没有使用 SRAM 宏，未计入时钟树、布线空间或局部实验额外插入的缓冲器。

**关键路径已经转移。** 码流输出从帧输出寄存器到 `dsc_out_data[0]` 用时 1.767206 ns。4 ns 周期里，外部接收端预留了 2 ns，内部余量只有 232.794 ps。最慢的寄存器间路径从 `channel_030` 到子码流复用器。结合[第二次整机 STA 的 168 组终点](evidence/margin/endpoint-slack.csv)，下一步应优先验证帧输出到端口的线长、输出驱动与时钟偏斜，再检查复位树和跨模块通道。局部试验没有覆盖这些边界。

## 哪些改动带来了裕量

[初版终点记录](evidence/clock-4ns/endpoint-slack.csv)显示，RC、PQR、块预测、模式提交和平坦度检测离 4 ns 都不到 160 ps。只改最慢的 RC，PQR 随即会限制整机。

- **预测、量化与重建（PQR）**。原来先计算滤波差值，再限幅，最后加回中心样本。现在平均值、上下限候选值并行计算，比较结束后直接选择。量化器直接取原图响应的数据，响应握手控制采样使能。保留有符号 32 位回绕和算术右移。
- **码率控制（RC）**。紧凑整机的控制器在每个切片开头初始化，每组最多更新一次。固定配置每行有 ⌈32/3⌉ 组，每片共 352 组。缩放值最多为 max(19, 9) + 352 = 371，调整计数器最多为 353，两者都能装入 9 位。参与运算时扩展回 32 位，仿真中检查截断，通用模式仍保留 32 位状态。
- **五个模块的驱动选择**。OpenROAD 按局部放置估计线长和负载，在 4 ns 下以额外 0.5 ns 建立裕量为优化目标。逐一核对两核 322,224 个单元的实例和类型，按[驱动表](evidence/margin/drive-plan.csv)替换 2,546 个组合单元。Yosys SAT 验证 50 种单元替换的布尔等价性，逐行核对替换范围，保留触发器、连线和端口。整机沿用原有驱动缓冲、复位树和常量输出处理。

| 模块终点，两核取较小值 | 初版整机 | 本版整机 | 每核调整数，含相连队列 |
|---|---:|---:|---:|
| RC | +0.061189 ns | +0.553438 ns | 356 |
| PQR | +0.069009 ns | +0.661733 ns | 29 |
| 块预测 | +0.106789 ns | +0.724158 ns | 141 |
| 模式提交 | +0.117173 ns | +0.544622 ns | 580 |
| 平坦度检测 | +0.152675 ns | +0.663700 ns | 167 |

## 布线会吃掉多少裕量

为观察物理影响，分别提取第一核的五个模块。PQR 保留五个计算叶子，其余四个模块各带深度为 2 的命令和响应队列。每个局部设计独立放置，核心利用率目标为 45%。模式提交、RC 和 PQR 采用时序驱动放置，目标密度 0.60。块预测与平坦度检测采用默认放置算法，目标密度 0.58。内部接口假设输入延迟 0.30 ns、输出延迟 0.22 ns、负载 8 fF，复位延迟 2.15 ns。它们只用于模拟片内相邻逻辑。上面的整机结果始终使用原始外部约束。

下表给出同一模块随物理实现步骤变化的建立裕量，单位为 ns。前两列来自[详细放置及寄生估算](evidence/margin/local-placement.csv)。后两列为[两次独立的局部全局布线](evidence/margin/local-routing.csv)，都从调整驱动后的合法放置出发，采用 Nangate45 的金属层和 RC 参数，信号使用 metal2 至 metal10，OpenROAD 通过 `estimate_parasitics -global_routing` 估计寄生。

| 局部设计 | 初次放置 | 调整驱动后 | 直接全局布线 | 加缓冲并重布线 | 电气违例数变化 |
|---|---:|---:|---:|---:|---:|
| 模式提交 | −0.993265 | +0.041533 | [−2.049698](evidence/margin/mc-td-route.rpt) | [+0.211390](evidence/margin/mc-td-clean.rpt) | 1,305 → 0 |
| RC | −0.314917 | +0.328324 | [+0.227182](evidence/margin/rc-td-route.rpt) | [+0.325250](evidence/margin/rc-td-clean.rpt) | 152 → 0 |
| PQR | +0.224352 | +0.484383 | [+0.358801](evidence/margin/pqr-td-route.rpt) | [+0.355798](evidence/margin/pqr-td-clean.rpt) | 73 → 0 |
| 块预测 | −0.641259 | +0.479420 | [+0.390948](evidence/margin/bp-route.rpt) | [+0.385642](evidence/margin/bp-clean.rpt) | 55 → 0 |
| 平坦度检测 | −0.401368 | +0.445561 | [+0.338249](evidence/margin/flat-route.rpt) | [+0.334220](evidence/margin/flat-clean.rpt) | 38 → 0 |

**模式提交说明了只看布局前时序的风险。** 直接全局布线后，两级 AOI21 单元及其负载分别带来 1.249 和 1.422 ns 延迟，整条路径的数据到达时间为 6.011 ns。第二次实验先按 160 µm 的长线目标加缓冲，再按全局布线估计修复时序、电容和转换时间，每次重新合法化并增量布线。模式提交局部单元面积从 104,673 增至 110,641 µm²，增加 5.70%。五个模块最终保持裕量均为正。其余四个模块即使有正裕量也会出现电气违例，部分路径修复后略慢。

这些局部实验使用理想时钟，没有完整芯片的引脚位置、供电网络和跨模块拥塞。整机采用的是驱动表，未直接套用局部布线时额外插入的缓冲。评估流片时序仍需整机时钟树综合、详细布线、寄生提取及多角分析。

## 功能与存储核对

- [8 项子集](evidence/margin/first-subset.csv)通过后扩展至[全部 83 项](evidence/margin/rtl-matrix.csv)，包括 58 项功能、24 项内部反压和 1 项重建实例复位。码流、重建结果、Chronon 事件与周期数均通过对照。[固定帧](evidence/margin/frame.json)仍为 1,008,286 拍，250 MHz 下折算 4.033 ms。独立的[同实例复位与输出停顿测试](evidence/margin/recovery.json)核对了全部 785 个输出拍。
- [零延迟门级回放](evidence/margin/gate.txt)核对 18,432 个输入分量和 6,276 个输出字节。结束周期从 0 计为 1,008,285。它验证固定帧的逻辑功能，时序由 STA 单独检查。
- [PQR 状态转移对照](evidence/margin/pqr-transition.csv)逐核展开 PQR 和五个计算叶子，切开触发器，以相同输入与当前状态证明输出及下一状态一致。每核核对 75 组状态。[常规 RC](evidence/margin/rc-compare.csv)与[紧凑 RC](evidence/margin/compact-compare.csv)各对照 3 个配置、36 万拍，后者累计 336 次达到切片更新次数边界。[14 组无豁免 Verilator 复查](evidence/margin/lint-summary.csv)没有新增警告，仍有既有的扩展、截断等警告。
- Yosys 与 slang 对[178 个模块](evidence/margin/storage-modules.csv)重新统计，RAM 313,154 位，ROM 1,920 位，独立寄存器 49,562 位，总计 364,636 位。[352 个阵列](evidence/margin/storage-review.csv)的容量、字宽与逻辑端口均未改变。深度超过 16 的阵列字宽最多 64 位，68 个短队列宽于 128 位。[两核 RC 的四个状态寄存器](evidence/margin/rc-scale-storage.csv)各省 23 位，合计减少 92 个 DFF。[事件队列](evidence/margin/rc-event-storage.csv)仍有 128 个 40 位逻辑字，每字高 4 位接零，实际使用 36 个 DFF。
