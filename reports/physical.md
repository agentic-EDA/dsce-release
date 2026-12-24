# 三带版的映射面积与时序边界

## 同一份 4 ns 约束下的网表修复

[原始三带网表](evidence/integration/sta.csv)的最差路径从同步复位输入进入响应队列。缓冲器 `_15631_/Z` 负载 603.57 fF，约为库限值的十倍，单级延迟 1.467 ns。早期[固定配置](pipeline.md)和[早期 FHD](frame-sizes.md)的通过结果都已包含驱动修复。为与历史结果对照，本轮在三带版层次映射后补上这一步。[实测 SDC](evidence/repair/clock.sdc)与固定配置的 [4 ns SDC](evidence/pipeline/250MHz.sdc) 逐字节一致。没有加入假路径、多周期路径或新的寄存器。

| 阶段 | 建立裕量 ns | 建立 TNS ns | 保持裕量 ns | 电气违例 | 含宏面积 mm² |
|---|---:|---:|---:|---:|---:|
| 原始切片对 | −1.114276 | −11,821.090 | +0.081415 | 319 | 2.603300 |
| 复位树与驱动修复 | −0.092936 | −2.572 | +0.081415 | 1 | 2.603544 |
| 首轮关键路径优化 | +0.060596 | 0 | +0.081415 | 0 | 2.603792 |
| 第二轮关键路径优化 | [+0.165768](evidence/repair/pair-max.rpt) | 0 | [+0.081415](evidence/repair/pair-min.rpt) | 0 | 2.603958 |
| 原始三带整机 | −1.269331 | −270,819.844 | +0.081415 | 2,903 | 24.599591 |
| 仅修复网表、仍有复位直通的整机 | [−0.292401](evidence/repair/direct.rpt) | −1.015 | +0.081415 | 0 | 24.605543 |
| 修复后三带整机 | [+0.165768](evidence/repair/top-max.rpt) | 0 | [+0.081415](evidence/repair/top-min.rpt) | 0 | 0 | 24.605516 |

1. [修复脚本](../tests/runtime/repair_map.py)给每个切片对增加一级根缓冲和八个分支，分担 167 个模块复位输入。对负载或转换时间超限的引脚优先提高驱动能力，库中没有更大规格时加非反相隔离缓冲。复位路径退出首位后，最差路径转到命令队列与码率控制之间。
2. [路径筛选](../tests/runtime/tune.py)每轮读取切片对最紧的 400 条路径。对超过 54 ps 的 OAI33 门，分别对两组三个输入做 NOR，再对两组结果做 OR。按德摩根律，输出与原门相同。脚本同时根据电容和转换时间调整其他门的驱动。每轮从原始网表重新应用累计改动，避免嵌套插入缓冲。
3. 在整机中，驱动修复后仍有[四条直通路径](evidence/repair/direct.rpt)。复位输入经过组合逻辑影响 `config_rdy`、`pixel_rdy`、`dsc_vld` 和 `status_vld`。输入和输出延迟各 2 ns，已用完一拍。逐行模式改为从已寄存的状态和队列信息产生握手信号，复位采样沿禁止接收配置和像素，同时清除状态。重新映射适配层后，完整切片对网表逐字节不变。最终时序检查包含真实适配层和九个切片对。
4. [网表差异核对](../tests/runtime/audit_repair.py)逐行检查未改动部分，核对每个替换的接线、引脚和复位分支。按整机展开计算，共调整 6,556 个单元的驱动，拆分 342 个 OAI33，新增 144 个缓冲。[Yosys SAT](evidence/repair/proof.csv)通过 28 类局部替换检查，其中 9 个 DFF 的驱动替换按相同零初态验证两拍。验证范围是网表差异与局部逻辑等价。适配层的同步复位变更用 RTL 仿真单独验证，本轮没有做整帧门级回放。

[逐阶段记录](evidence/repair/timing.csv)中，独立切片对仍有 64 个未约束输出端点。把九个实例接入真实适配层后，整机报告的未约束端点为零，建立与保持 TNS 均为零。最慢建立路径从第一带第一个切片对的命令队列 `channel_116` 进入码率控制模块 `rate_control_c1_i0`。本次最差建立裕量距 0.5 ns 的布线预留目标还差 0.334 ns。R6 宏缺少时序弧，该结果仅覆盖标准单元库可计时的路径。

[整机单元清单](evidence/repair/dsce_runtime.json)与[切片对清单](evidence/repair/pair_top.json)由 OpenROAD 输出。整机标准单元从[同步复位版原始映射](evidence/repair/raw-area.csv)的 13,029,704 个增至 13,030,532 个，触发器仍为 1,777,432 个。标准单元 21.0050 mm²，504 个 R6 宏 3.6005 mm²。合计增加 0.005950 mm²，约 0.024%。未计布局留白和布线。

### 同步复位接口与复测范围

**逐行模式下，收发双方必须忽略 `rst_n=0` 的采样沿。** 先前阻塞的有效信号可能保持到该边沿。复位后状态和码流有效信号清零，配置就绪可以为高。复位解除后的第一拍可以配置新帧。要求复位拉低即撤销信号的系统需先核对[接入约定](runtime.md)。

[Verilator 八帧复测](evidence/repair/video.csv)覆盖头部和载荷反压中复位、两帧 FHD 光栅输入，以及 VGA → 640×481 → FHD → VGA 的连续切换。测试台还检查错误状态在复位沿清除、复位期间忽略新配置，以及复位沿同时送入像素和拉高码流就绪时恢复帧无残留。八帧逐字节匹配 C Model，周期、停顿和排队峰值均与[原始记录](evidence/integration/frames.csv)相同。其余负载和四槽、五槽实验沿用旧版数据。

## 修改适配层前的原始映射

以 [18 个切片引擎的配置](tri.md)为基准。Yosys 0.68+118 和 slang 从运行时顶层展开保留层次的 RTL，先映射完整的 `dsce_frame_synth_top`，再独立映射 `dsce_runtime` 的适配层。适配层的九处实例均使用相同参数，绑定到同一个切片对网表。ABC 使用 Nangate45 典型角标准单元库（1.1 V、25 °C），目标周期 4 ns。网表保留模块边界，没有跨边界常量传播和布局优化。

[逐层面积表](evidence/integration/area.csv)按 Yosys 单元计数与 Liberty 的单元面积求和，R6 只按 LEF 外形 60.05 × 118.965 µm 计一次。每个切片对含 38 个宏，适配层含 162 个，合计 504 个。输入、原图和重建行之外用寄存器实现的存储已计入标准单元。

| 组成 | 份数 | 每份标准单元数 | 每份逻辑面积 | 每份宏面积 | 全部面积 |
|---|---:|---:|---:|---:|---:|
| 适配层 | 1 | 8,763 | 0.0126 mm² | 1.1573 mm² | 1.1699 mm² |
| 切片对 | 9 | 1,446,779 | 2.3318 mm² | 0.2715 mm² | 23.4297 mm² |
| 整机 | 1 | 13,029,774 | 20.9991 mm² | 3.6005 mm² | **24.5996 mm²** |

每个切片对中，子流复用占 0.719 mm²，帧输出占 0.389 mm²。两者合计占切片对标准单元面积的 **47.5%**，包含 110,368 个触发器。相比继续压缩输入行槽，优先核查这两处的队列、数据搬移和端口需求，能覆盖更大的面积。

[分模块明细](evidence/integration/blocks.csv)统计一个切片对，包括每个模块下的计算叶子。DFF 列是标准单元中名称含 DFF 的实例数。此前的 7.933 mm² 只覆盖部分计算模块和行存储，两次综合的优化边界也不同，不能把差额当作设计面积增长。以上均未计布局留白、供电、时钟树、布线修复和封装。

## 修复前的 4 ns 时序检查

OpenROAD 26Q2-1164 内的 OpenSTA 以理想时钟检查映射网表。输入、输出延迟各 2 ns，BUF_X1 驱动，负载 20 fF，同步复位参与计时，无时序例外。未插入时钟树、修复高扇出或提取布线寄生。R6 只有 LEF 几何与引脚信息，缺少匹配的 Liberty。即使工具列出的未约束端点为零，也无法证明 SRAM 读写的建立、保持与时钟到输出延迟满足要求。

| 范围 | 最差建立裕量 | 建立 TNS | 最差保持裕量 | 保持 TNS | 未约束端点 | 电气违例条数 |
|---|---:|---:|---:|---:|---:|---:|
| 单个切片对 | [−1.114 ns](evidence/integration/pair-max.rpt) | −11,821.090 ns | [+0.081 ns](evidence/integration/pair-min.rpt) | 0 | 64 | 319 |
| 运行时整机 | [−1.269 ns](evidence/integration/top-max.rpt) | −270,819.844 ns | [+0.081 ns](evidence/integration/top-min.rpt) | 0 | 0 | 2,903 |

切片对最差建立路径由同步复位输入到响应通道 `channel_057`，输入预算占 2 ns。单独筛选[寄存器间路径](evidence/integration/pair-reg.rpt)，最慢的一条从 `channel_116` 的命令队列进入码率控制，裕量为 **−0.093 ns**。独立切片对的 64 个未约束端点来自配置、码流和状态输出。此前六个模块的[独立诊断](tri.md)未覆盖这条跨队列路径。

**原始网表未通过 4 ns 建立检查。** 最差路径仍从同步复位到第一带第一个切片对的响应通道。沿途缓冲器 `_15631_/Z` 单级延迟达 1.467 ns。[电气检查](evidence/integration/electrical.csv)显示该引脚负载为 603.57 fF，库限值为 60.65 fF。全网表共报告 1,811 条转换时间违例和 1,092 条负载电容违例，同一引脚可计两次。据此先修复复位分发和高扇出，再优化命令队列与码率控制之间的组合逻辑。保持裕量为正只适用于已覆盖的理想时钟路径。

整机的标准单元、宏数量与 OpenROAD 读回结果逐项相符。整机检查只提取全局最差建立和保持路径，未对整机另跑寄存器间筛选和功耗传播。汇总表对应字段留空。

## 修复前的功耗估算

功耗数据沿用原始切片对，修复后未重新估算。OpenROAD `report_power` 将输入活动率设为 0.1、占空比设为 0.5，在 4 ns 理想时钟下以无向量方式传播活动。单个切片对的标准单元内部功耗为 0.601 W，网络翻转为 0.212 W，漏电为 0.047 W，合计约 **0.860 W**。未使用真实视频波形，R6 宏、时钟树与布线电容缺失。切片对独立运行时各输入的活动也不同于九个实例实际工作时的活动，因此不据此推算整机或板级功耗。

## 复核与重跑

仓库根目录运行 `python3 tests/runtime/verify_repair.py` 可核对 SDC、路径、TNS、面积和替换计数。运行 `python3 tests/runtime/verify_integration.py` 可复核修复前的基线和视频记录。

运行 `python3 tests/runtime/repair_video.py` 核对八帧统计。重跑时用与[原始测试](integration.md)相同的输入目录，执行 `bash tests/runtime/repair_video.sh "$OUT/video" "$MAIN" "$EDGES"`。

完整重跑需要 Yosys 及 slang 插件、ABC、OpenROAD、Nangate45 平台目录和与仿真一致的 [R6 模型](tri.md)。设置 `NANGATE45_ROOT`、`OPENSTA_BIN`、`DSCE_R6_MODEL`、`R6_LEF` 与全新输出目录 `OUT`。使用 Python 3.10 及以上，保留断言。各阶段串行执行。本次整机复测使用 53 GiB 内存限额、四核等效 CPU 配额和两个 OpenROAD 线程，耗时 9 分 50.88 秒，峰值常驻内存 47.95 GiB。

```bash
set -eu
export DSCE_RUNTIME_WORKERS=3 DSCE_POOL_SLOTS=6
export MALLOC_ARENA_MAX=2
t=tests/runtime
raw="$OUT/raw"
tree="$OUT/tree"
first="$OUT/first"
final="$OUT/final"
bash "$t/pair_map.sh" "$raw"
python3 "$t/adapter_map.py" "$raw" >"$raw/adapter.ys"
bash "$t/run.sh" "$raw" --r6 "$raw/adapter.ys"
python3 "$t/integrate.py" "$raw"
python3 "$t/integrated_area.py" "$raw" "$R6_LEF" >"$raw/area.csv"
bash "$t/pair_sta.sh" "$raw" pair_top
python3 "$t/adapter_probe.py" "$raw" "$raw/probe"
bash "$t/pair_sta.sh" "$raw/probe" dsce_runtime
bash "$t/repair.sh" "$raw" "$tree"
bash "$t/repair.sh" "$raw" "$first" "$tree"
bash "$t/repair.sh" "$raw" "$final" "$first"
python3 "$t/audit_repair.py" "$raw" "$final" "$(python3 "$t/nangate.py")"
bash "$t/pair_sta.sh" "$final" dsce_runtime
python3 "$t/collect_repair.py" "$raw" "$tree" "$first" "$final"
```

适配层探测只用于初筛驱动，切片对仅保留端口。最终整机 STA 使用完整修复网表。输出目录下的 `final/evidence` 保存本次复测记录。历史复位直通违例来自改动前的 RTL，重跑当前版本不产生该历史对照行。脚本按该版本的 Yosys 层次名称与单元格式匹配。更换工具版本或 RTL 后需要重新核对匹配结果。重新综合时需执行修复步骤，直接使用原始映射会得到修复前的网表。
