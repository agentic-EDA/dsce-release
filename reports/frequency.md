# 从 120 MHz 向 250 MHz 收紧时序

## 为什么先改复用器和预测器

[前一次整机验收](ports.md)以 10 ns 做工艺映射，在同一份网表上把时钟改到 4 ns 后，最差建立裕量为 −4.142 ns。仅看最差路径，会把问题归结为同步复位的扇出。分开查看路径后，可以看到两个独立瓶颈。

- [复位到寄存器](evidence/ports/250MHz-setup.rpt)经过子码流复用器的输入接收判断、组处理和写入逻辑。输入数据在时钟沿后 2 ns 到达，内部组合逻辑只剩不到 2 ns。
- [寄存器到寄存器](evidence/ports/250MHz-reg2reg_setup.rpt)经过 PQR 的预测、量化和重建，建立裕量为 −4.047 ns。单独缓冲复位无法解决这条路径。

本轮把 ABC 的映射目标从 10,000 ps 收紧到 **4,000 ps**。用 Yosys、slang 和 ABC 映射 178 个特化模块，再以 OpenROAD 内置的 OpenSTA 检查整机。使用 Nangate45 平台、NangateOpenCellLibrary 典型角（1.1 V、25 °C），96×64 RGB444、8 bpc、CBR、32×32 切片的双核紧凑配置。输入、输出延迟各 2 ns，输出负载 20 fF，同步复位仍受约束。未设置假路径或多周期例外。

## 第一轮，在已有握手周期内拆开组合逻辑

开发提交 `df50194` 包含[单写端口改版](single-write.md)，保持原有外部时序。原图请求和应答原本就相隔至少一个时钟周期，PQR 可在发出请求时完成预测。

```mermaid
flowchart LR
    A["行缓存读完<br/>所需样本就绪"] --> B["发出原图请求<br/>锁存预测值"]
    B --> C["等待应答<br/>预测值保持"]
    C --> D["原图应答<br/>量化与重建"]
    D --> E["限幅与发送"]
```

- [PQR](../rtl/arch2code/user/pqr_impl.svh)在请求握手时寄存预测结果。原图应答晚到时，量化器仍能读到同一份预测值。
- [块预测](../rtl/arch2code/user/block_prediction_impl.svh)在块结束时写入最后一个分量的误差，在发送预测结果的周期内计算绝对差之和并选出最小值。下游阻塞期间保持历史和计数不变，只在握手时更新连续命中次数。
- [子码流复用器](../rtl/arch2code/user/substream_mux_impl.svh)按双核实际连线把每条熵编码通道固定到对应子码流。紧凑配置启用 `DSCE_FIXED_SSP`，Verilator 逐拍核对子码流编号。独立模块仍支持动态路由。复位控制状态提交，移出组合接收判断。只有此前各路均完成整字填充才会继续处理下一路，因此后续写偏移可以提前计算。

[8 项子集](evidence/frequency/first-subset.csv)逐拍比对通过。[第一轮网表](evidence/frequency/first-timing.json)在 [6.66 ns](evidence/frequency/first-verified-setup.rpt) 下通过，4 ns 的[最差路径](evidence/frequency/first-250MHz-setup.rpt)转移到切片编号到输出队列的列号计算。

## 第二轮，缩短取余路径和事件队列计数路径

开发提交 `860654d` 用常数乘法和移位求列号。设切片编号为 16 位无符号数 x，每行切片数为 D，取 K = 16 + ⌈log₂ D⌉。常数 M = ⌈2ᴷ / D⌉，商 q = ⌊xM / 2ᴷ⌋，列号为 x − qD。倒数向上取整引入的误差小于 1/D，无法跨过下一个整数。[定向测试](../tests/test_mux_column.py)在 15 种列数下各穷举 65,536 个切片编号。

[码率控制](../rtl/arch2code/user/rate_control_impl.svh)的事件 FIFO 有 64 个槽，读写指针各用 6 位自然回绕，占用量用 7 位以区分空和满，单批数量用 5 位表示 0 到 16。编码算法的有符号运算仍保留原精度。[事件队列测试](../tests/test_rc_event_banks.py)覆盖各起始位置和批长度。

## 整机结果

每行对应一次独立整机映射，每行两档时钟使用该行同一份网表。面积按 OpenROAD 的单元计数和 Liberty 库面积求和，含双核和全部帧级逻辑。第一轮同时包含单写端口改版和时序优化，因此面积变化反映两者的合计效果。

| 实现 | ABC 目标 | 已通过的周期 | 4 ns 建立裕量 | 4 ns 建立总负裕量 | 面积 mm² |
|---|---:|---:|---:|---:|---:|
| [整机基线](evidence/ports/timing.json) | 10 ns | 8.33 ns | −4.141967 ns | −105,911.56 ns | 4.051923 |
| [预测分拍与固定路由](evidence/frequency/first-timing.json) | 4 ns | 6.66 ns | −2.489328 ns | −23,860.77 ns | 3.837200 |
| [列号与事件计数优化](evidence/frequency/timing.json) | 4 ns | 6 ns | −1.881364 ns | −22,108.24 ns | 3.836740 |

相对整机基线，4 ns 下最差建立违例缩小 **54.58%**，总负裕量的绝对值降低 **79.13%**。标准单元面积减少 **5.31%**。[按模块统计](evidence/frequency/area.csv)与[单元清单](evidence/frequency/cell_usage.rpt)交叉核对，共 2,199,014 个单元，含 348,223 个触发器。映射后插入复位缓冲树并隔离违反驱动约束的负载，校验连接变化及替换逻辑的等价性。两档分析均无未约束端点或驱动规则违例。

| 最终网表约束 | 建立裕量 | 保持裕量 | 结果 |
|---|---:|---:|---|
| [6 ns](evidence/frequency/verified.sdc) | [+0.118636 ns](evidence/frequency/verified-setup.rpt) | [+0.085868 ns](evidence/frequency/verified-hold.rpt) | 通过 |
| [4 ns](evidence/frequency/250MHz.sdc) | [−1.881364 ns](evidence/frequency/250MHz-setup.rpt) | [+0.085868 ns](evidence/frequency/250MHz-hold.rpt) | 建立违例 |

## 距离 250 MHz 还差什么

当前[最慢寄存器路径](evidence/frequency/250MHz-reg2reg_setup.rpt)起于第一个核的 `ich_request[86]`，止于 `ich_response[9]`。在[索引颜色历史模块](../rtl/arch2code/user/ich_impl.svh)中，它们对应请求的垂直位置字段和响应的候选像素字段。候选有效性判断、加权绝对差比较和像素选择仍在一拍内完成。下一步可尝试在读取原图样本期间预解码候选，再将候选比较和像素选择分拍验证。

[按终点实例汇总的 6 ns 建立裕量](evidence/frequency/endpoint-slack.csv)显示，两个 ICH 实例的最差裕量均为 +0.118636 ns，两个码率控制实例均为 +0.178636 ns。两者仅相差 0.060 ns。下一轮应同时检查码率控制的事件生成路径。此前列号计算所在的 `channel_035` 已有 +3.301101 ns 裕量。

接口还存在独立限制。4 ns 下，[输入路径](evidence/frequency/250MHz-input_setup.rpt)为 −0.356 ns，[输出路径](evidence/frequency/250MHz-output_setup.rpt)为 −0.443 ns。[同步复位到输出有效信号](evidence/frequency/250MHz-io_setup.rpt)的组合路径为 −0.295 ns。输入和输出延迟已占满 4 ns，直接组合贯通的路径没有剩余逻辑时间。若保持外部预算，需要把有效信号的复位行为改为寄存输出，并重新验证复位和反压协议。

本轮使用理想时钟与布局前连线模型，存储映射为标准单元。上述频率是已测约束点。尚未验证 SRAM 宏、时钟树、布线寄生或多角签核。

## 功能与存储检查

- [83 项回归](evidence/frequency/rtl-matrix.csv)包括 58 项功能、24 项内部反压和 1 项重建实例复位。码流和重建样本对照已验收结果，控制、PQR 和重建事件与 Chronon 逐拍比较。全部通过，各帧周期数逐项不变。
- [固定帧](evidence/frequency/frame.json)使用 1,008,286 拍，按 6 ns 折算为 6.05 ms。加速来自时钟周期缩短，连续送帧仍需复位。[同实例补测](evidence/frequency/recovery.json)在输入、编码和输出期间插入复位，码流和状态端分别停顿 588 和 5 拍，785 个输出拍全部匹配。
- [零延迟门级回放](evidence/frequency/gate.txt)在从零计数的第 1,008,285 拍结束，6,276 字节全部匹配。该验证检查映射网表功能，工作频率另由 STA 判定。
- [无豁免 Verilator 对照](evidence/frequency/lint-summary.csv)以单写端口版本为基准，7 份配置各检查两种模式，没有新增警告。[固定帧](evidence/frequency/lint.csv)紧凑模式仍有 63 条截断和 48 条扩展警告，未出现 WIDTHCONCAT 或 SELRANGE。
- Yosys 与 slang 对全部 178 个模块重新统计，得到 [352 个阵列](evidence/frequency/storage-review.csv)。RAM 为 312,642 位，ROM 为 1,920 位，另有 49,378 位[独立寄存器](evidence/frequency/storage-modules.csv)。[1,406,976 条 PQR 观测](evidence/frequency/ranges.csv)的数值范围与基线一致。
