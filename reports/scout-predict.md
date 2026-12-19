# 用 RTLScout 筛选 PQR 预测器实现

[整机最差寄存器间路径](evidence/performance/100MHz-reg2reg_setup.rpt)穿过 PQR 的样本预测器。这里用 RTLScout Rebuild 版本 `250fc1b` 离线比较四个候选。DSCE 使用自定义测试外壳，直接调用框架的 timing.tcl、path_info 和 frontier。没有使用在线模型或放置布线搜索。

## 候选与结果

原函数在量化等级 0 至 16 时返回 2 的对应次幂，其余情况返回 1。对两处残差和两处残差和式，将乘法改为带范围检查的左移。保留 32 位运算和溢出行为。Yosys SAT 对两个任意 32 位输入证明了这一乘法与移位恒等式。证明范围仅限该表达式。

在 14 个 32 位输入与 1 个 32 位输出两端插入寄存器，共 480 个触发器。Yosys 0.68+118 和 ABC 按 4 ns 映射，OpenROAD 内置 OpenSTA 用 Nangate45 典型库、10 ns 理想时钟、各 2 ns 输入输出延迟、20 fF 输出负载检查。面积包括边界寄存器。周期预算按 10 ns 减去最差寄存器间建立裕量计算。

| [候选](evidence/scout/results.json) | 面积 µm² | 周期预算 ns | 建立裕量 ns | 保持裕量 ns |
|---|---:|---:|---:|---:|
| 原乘法 | 12,976.278 | 7.958 | +2.042 | +0.111 |
| 移位 | 11,875.836 | 6.726 | +3.274 | +0.113 |
| 原乘法与简化映射 | 22,997.030 | 13.692 | −3.692 | +0.129 |
| 移位与简化映射 | 16,647.344 | 15.486 | −5.486 | +0.140 |

简化映射依次执行 strash、balance、rewrite、balance、map。两种简化映射均有建立违例。默认映射下移位实现的周期预算减少 **15.48%**，面积减少 **8.48%**，成为唯一同时满足时序且未被其他候选支配的方案。

## 使用范围

候选已在 lab 通过 [8 项整机子集](evidence/scout/subset.json)，覆盖 6 项功能、1 项反压、1 项三重复位。码流、重建和逐拍事件均通过比对，帧周期数与基线相同。随后补跑其余 75 项，详见下文。

[移位候选补丁](evidence/scout/shift.patch)基于当前发布候选的 RTL。可在独立工作树根目录执行 `git apply reports/evidence/scout/shift.patch`。复测脚本应在应用补丁前运行，传入一个独立的输出目录，如 `python3 -B scripts/scout_predict.py /tmp/dsce-predict`。预发布仓库的脚本位于 `tests/scout_predict.py`。环境变量 RTLSCOUT_ROOT 指向 RTLScout Rebuild 源码目录，PPA_ROOT 指向包含 bin/openroad 和 orfs 的工具目录。

## 整机重映射结果

**建议保留现有发布版。** 移位候选改善了 PQR 路径，整机面积只降低 0.0064%，没有提升整机时钟或吞吐率。补丁保留供后续联合优化使用。

在[验收版本](performance.md)上仅应用上述补丁。对 178 个模块重新执行 Yosys / ABC 映射和整机合并，使用相同的 10 ns 映射目标、Nangate45 典型库、驱动与复位缓冲处理。三份 SDC 均与基线逐字节一致。OpenROAD 统计面积，OpenSTA 检查理想互连下的时序，尚未布局布线。

| 指标 | [基线](evidence/performance/timing.json) | [移位候选](evidence/shift/timing.json) |
|---|---:|---:|
| 标准单元数量 | 2,581,362 | 2,581,284 |
| 整机面积 µm² | 4,322,755.626 | 4,322,480.582 |
| 两核预测器合计面积 µm² | 21,065.072 | 20,790.028 |
| 10 ns 寄存器间最差建立裕量 | +2.037246 ns | [+2.181225 ns](evidence/shift/100MHz-reg2reg_setup.rpt) |
| 10 ns 整机最差建立裕量 | +1.665953 ns | [+1.665953 ns](evidence/shift/100MHz-setup.rpt) |
| 8.5 ns 整机最差建立裕量 | +0.165953 ns | [+0.165953 ns](evidence/shift/8p5ns-setup.rpt) |
| 4 ns 整机最差建立裕量 | −4.334047 ns | [−4.334047 ns](evidence/shift/250MHz-setup.rpt) |
| 三档最差保持裕量 | +0.085868 ns | [+0.085868 ns](evidence/shift/100MHz-hold.rpt) |
| 4 ns 建立总负裕量 | −110,133.28 ns | −110,006.73 ns |

逐模块核对[原版](evidence/performance/area.csv)与[候选](evidence/shift/area.csv)，只有预测器单元统计发生变化。两核预测器少了 78 个单元，面积下降 1.31%。独立试验包含人为添加的寄存器，整机使用真实连接和分层映射，不能直接套用独立试验的 8.48%。最差寄存器间路径仍在 PQR，改善 0.143979 ns。整机最差路径仍从同步复位到子码流复用器的错误寄存器。250 MHz 下还需同时改善复位路径和[寄存器间路径](evidence/shift/250MHz-reg2reg_setup.rpt)。

[83 项整机回归](evidence/shift/rtl-matrix.csv)全部通过，包含 58 项功能、24 项反压和 1 项三重复位。逐项运行统计与基线完全相同。对照 Chronon 的控制、PQR 和重建事件以及原验收码流、重建样本均通过。[门级回放](evidence/shift/gate.txt)在候选网表上匹配全部 6,276 字节，零基完成拍号 1,008,285。每帧仍需 1,008,286 拍。映射前逐阵列和逐模块统计与[原存储清单](evidence/performance/storage-review.csv)相同。
