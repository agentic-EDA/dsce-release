# ICH 候选比较与码率控制事件生成

**双核在 5 ns（200 MHz）下通过布局前时序检查。** [上一版](frequency.md)通过的时钟周期是 6 ns。两版固定帧都用 1,008,286 拍，按各自通过的周期折算，单帧编码耗时从 6.05 ms 降到 5.04 ms。同一帧按时钟折算的耗时缩短 16.7%。 4 ns（250 MHz）仍有 0.860 ns 建立违例。

## 最长的两条路径为何一起改

上一版的[终点统计](evidence/frequency/endpoint-slack.csv)显示，在 6 ns 下，索引颜色历史（ICH）的最小建立裕量为 0.119 ns，码率控制（RC）为 0.179 ns。把目标收紧到 5 ns，两处分别差 0.881 ns 和 0.821 ns。即使解决 ICH 的查表延迟，RC 也会限制时钟。

### ICH 利用读完原图后的一个周期

[ICH](../rtl/arch2code/user/ich_impl.svh)对 32 个候选计算加权绝对差之和（SAD）。旧实现把五层最小值比较和最终像素选择都放在一拍内。原图的最后一个分量返回后，状态机本来就要用一拍判断是否继续取数。此时所有候选、原图和请求参数已经稳定，可以先做前三层比较。

```mermaid
flowchart LR
    O["原图最后一个分量就绪"] --> A["ICH_ADVANCE<br/>4 组各 8 个候选<br/>每组 3 层比较"]
    O --> H["检查任一候选<br/>是否满足误差阈值"]
    A --> R["寄存 4 组 SAD 与索引"]
    R --> B["ICH_ADVANCE_PHASE<br/>2 层比较选出最小值"]
    H --> V["寄存命中标志"]
    B --> C["取出候选像素"]
    C --> D["返回响应"]
    V --> D
```

比较始终按原索引顺序进行。左右分支同分时取左边，跨组同分也保留较小索引。阈值检查独立于最小值比较。任何有效候选达标时，返回所有有效候选中 SAD 最小的一项。未命中时保留上次的索引和像素。上一行的窗口中心坐标先限制在切片范围内，再做除以 3 的分组运算，边缘取样规则不变。

### RC 把像素扣减、溢出判定与写入位置分开

[码率控制](../rtl/arch2code/user/rate_control_impl.svh)每次处理 1 到 3 个像素。旧实现逐像素更新缓冲区，每产生一个事件就更新计数，再用计数选择下一个事件的写入位置。模型溢出判定要等缓冲区和缩放计算完成，因而会拖晚后续事件的地址选择。

- **并行计算本组应扣的位数。** 固定帧每像素 8 位，32 个像素正好构成 32 字节的 chunk。若只有后两个像素达到发送延迟，本组就扣 16 位。三个位置分别与延迟门限比较，加总后一次扣减。仅当 CBR 码率为整比特、一个 chunk 无填充且切片宽度至少为 3 时启用。其他配置保留逐像素计算。
- **提前保存下次偏移计算所需的扣减量。** 组更新结束后，已知累计像素数和本组实际前进量，可提前算好下一次偏移调整中与初始发送延迟相关的项。单独移出一像素的命令不改变累计像素数。
- **先确定事件槽位。** 偏移事件和 chunk 完成事件之后，最多再写两项。第一项优先放模型溢出，第二项可放缓冲区溢出、CBR 下溢或 VBR 钳位。仅有缓冲区事件时直接放在第一项。用两个有效标志计算新增数量，保留原来的 64 项队列、事件次序和响应计数语义。

## 整机时序

本轮使用 96×64 RGB444、8 bpc、CBR、32×32 切片的双核紧凑配置，开启紧凑 PQR 和行存储。Yosys、slang 和 ABC 以 4,000 ps 为映射目标。更新的两个 ICH 和两个 RC 实例重新映射，内容、工艺库和映射脚本一致的模块可复用已验证结果。合并 178 个模块后，由 OpenROAD 修复驱动并使用内置 OpenSTA 分析两档时钟。

工艺平台为 Nangate45，标准单元库为 NangateOpenCellLibrary，典型角 TT、1.1 V、25 °C。两档使用[同一网表](evidence/ich-rc/timing.json)，输入和输出各预留 2 ns，输出负载 20 fF，同步复位参与检查。没有假路径或多周期例外。两档均无未约束端点或驱动规则违例。

| 时钟约束 | 最差建立裕量 | 建立总负裕量 | 最差保持裕量 |
|---|---:|---:|---:|
| [5 ns](evidence/ich-rc/verified.sdc) | [+0.139671 ns](evidence/ich-rc/verified-setup.rpt) | 0 ns | [+0.085868 ns](evidence/ich-rc/verified-hold.rpt) |
| [4 ns](evidence/ich-rc/250MHz.sdc) | [−0.860329 ns](evidence/ich-rc/250MHz-setup.rpt) | −17,243.77 ns | [+0.085868 ns](evidence/ich-rc/250MHz-hold.rpt) |

### 为什么模块和整机的裕量不同

用 OpenROAD 内置的 OpenSTA 对单核模块独立测量，只取两端都在模块内的寄存器路径，时钟均为 5 ns。ICH 的最慢路径现在终止于第 4 组的 SAD 寄存器。RC 的最慢内部路径仍终止于事件队列。

| 模块内部路径 | 改动前 | 改动后 |
|---|---:|---:|
| ICH | [−0.881364 ns](evidence/ich-rc/ich-before.rpt) | [+0.384450 ns](evidence/ich-rc/ich-after.rpt) |
| RC | [−0.821364 ns](evidence/ich-rc/rate_control-before.rpt) | [+0.538865 ns](evidence/ich-rc/rate_control-after.rpt) |

整机统计还包含跨模块路径。以 5 ns 比较同类终点。旧版按 6 ns 结果减去 1 ns 推算，新版取[整机各终点实例的最差建立裕量](evidence/ich-rc/endpoint-slack.csv)。两核分别检查，下表列出较小值。

| 终点 | 上一版折算 | 本版实测 | 改善 |
|---|---:|---:|---:|
| ICH | −0.881364 ns | +0.384450 ns | +1.265814 ns |
| RC | −0.821364 ns | +0.139671 ns | +0.961035 ns |
| RC 响应通道 | −0.700153 ns | +0.253207 ns | +0.953360 ns |
| 预测、量化与重建（PQR） | +0.346315 ns | +0.346315 ns | +0.000000 ns |

[最慢的寄存器间路径](evidence/ich-rc/verified-reg2reg_setup.rpt)由命令通道的读指针发起，经 `arg0[2]` 的选择逻辑进入 RC，在事件存储的写入端结束。只看模块内部寄存器会漏掉命令队列的选择延迟。继续提频时，值得先检查命令头能否提前选出，以及该选择如何影响反压时序。

4 ns 下，输入到寄存器、寄存器到输出和输入直达输出的最差建立裕量分别为 [−0.356175 ns](evidence/ich-rc/250MHz-input_setup.rpt)、[−0.442732 ns](evidence/ich-rc/250MHz-output_setup.rpt)和 [−0.294671 ns](evidence/ich-rc/250MHz-io_setup.rpt)。若继续缩短周期，除了 RC 的命令选择，还要处理接口预算。所有数字来自理想时钟下的布局前分析，尚未计入时钟树、布线寄生或多角变化。

## 面积、寄存器与存储

面积按 OpenROAD [单元清单](evidence/ich-rc/cell_usage.rpt)中的数量乘以 Liberty 库单元面积后求和，包含双核及帧级逻辑。存储使用标准单元实现，未替换为 SRAM 宏。详细对照见[上一版](evidence/frequency/area.csv)和[本版](evidence/ich-rc/area.csv)。

| 范围 | 上一版面积（mm²） | 本版面积（mm²） | 变化 |
|---|---:|---:|---:|
| ICH 双核 | 0.271361 | 0.265620 | −2.12% |
| RC 双核 | 0.088641 | 0.082457 | −6.98% |
| 整机 | 3.836740 | 3.824815 | −0.31% |

整机有 2,191,808 个标准单元，含 348,379 个触发器。映射前，Yosys 和 slang 统计的[独立寄存器](evidence/ich-rc/storage-modules.csv)从 49,378 位变为 49,406 位。每核保存四组 32 位 SAD、7 位索引和一个命中标志，合计 157 位。两核逻辑上最多需要 314 位。按映射前清单，ICH 增加 252 位。RC 侧减少 224 位，合计净增 28 位。

[352 个阵列](evidence/ich-rc/storage-review.csv)的数量、深度和端口与上一版相同。深度超过 16 的阵列最宽 64 位。映射前推断 RAM 共 313,154 位（38.227 KiB），ROM 共 1,920 位（0.234 KiB）。RAM 统计比上一版增加 512 位，全部来自 RC 事件队列。

两核共有 32 组单读单写事件存储，每组深度 4。RTL 用 8 位表示事件类型，32 位保存数值。Yosys 的存储收集阶段以前已消去事件类型的 4 个常零位，这次保留至工艺映射。[逐字检查两版整机网表](evidence/ich-rc/rc-event-storage.csv)确认，128 个字各有 36 个触发器，新版每字的高 4 位接常零。两版事件存储均用 4,608 个触发器。

## 验证覆盖

- 先跑 [8 项子集](evidence/ich-rc/first-subset.csv)，在整机验收时扩展到 [83 项](evidence/ich-rc/rtl-matrix.csv)。58 项功能、24 项内部反压、1 项重建实例复位全部通过。逐项比较码流、重建样本与 Chronon 事件，每项帧周期数均与上一版相同。[固定帧](evidence/ich-rc/frame.json)输出 6,276 字节。
- [同实例复位和外部反压](evidence/ich-rc/recovery.json)中，码流端停顿 588 拍，状态端停顿 5 拍，785 个输出拍全部匹配。连续送帧仍需复位。[零延迟门级回放](evidence/ich-rc/gate.txt)检查同一网表的固定帧功能，频率由 STA 独立判定。
- [定向测试](../tests/test_lookup_rate.py)覆盖 1,024 种 ICH 索引配对、全无效、随机得分、坐标边界和未收齐分量时的寄存器保持。RC 部分用每像素 10 位、宽 12 像素的切片，逐像素核对 6,912 种组位置、事件前缀和异常组合。
- [新旧 RC 逐拍对照](../tests/rc_compare.sv)各运行 120,000 拍，检查接口握手、QP、关键状态和新增事件的类型、数值与顺序。随机输入包含无效组长和停顿，作为额外压力测试，单独统计。
- [去掉豁免后](evidence/ich-rc/lint-summary.csv)，7 份配置各检查两种模式，无新增警告。固定帧紧凑模式仍有 [51 条截断、48 条扩展警告](evidence/ich-rc/lint.csv)，没有 WIDTHCONCAT 或 SELRANGE。

| [RC 对照配置](evidence/ich-rc/rc-compare.csv) | 接受命令 | 事件 | 多事件命令 | 无效组长 |
|---|---:|---:|---:|---:|
| RGB444 8 bpc CBR | 93,635 | 24,552 | 1,432 | 4,087 |
| RGB444 16 bpc VBR | 93,219 | 19,927 | 1,205 | 4,335 |
| Native 4:2:2 8 bpc CBR | 93,726 | 27,820 | 1,621 | 4,024 |

在仓库根目录运行以下命令。定向测试需要 Icarus Verilog。对照测试需要 Verilator、上一版的 `rate_control_impl.svh` 和同一配置的参数包，后者可依次传入多份。

```bash
python3 tests/test_lookup_rate.py
python3 tests/compare_rate_control.py "$PREVIOUS_RC" "$CASE_PACKAGE"
python3 tests/check_hardware_evidence.py
```
