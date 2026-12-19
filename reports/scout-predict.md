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

候选已在 lab 通过 [8 项整机子集](evidence/scout/subset.json)，覆盖 6 项功能、1 项反压、1 项三重复位。码流、重建和逐拍事件均通过比对，帧周期数与基线相同。未对该候选重跑全量 83 项。

[移位候选补丁](evidence/scout/shift.patch)基于当前发布候选的 RTL。可在独立工作树根目录执行 `git apply reports/evidence/scout/shift.patch`。复测脚本应在应用补丁前运行，传入一个独立的输出目录，如 `python3 -B scripts/scout_predict.py /tmp/dsce-predict`。预发布仓库的脚本位于 `tests/scout_predict.py`。环境变量 RTLSCOUT_ROOT 指向 RTLScout Rebuild 源码目录，PPA_ROOT 指向包含 bin/openroad 和 orfs 的工具目录。

整机最差建立路径仍从同步复位进入复用器。当前没有移位候选的整机重映射、门级和静态时序结果，故将候选与[已验收 RTL](performance.md)分开保存。
