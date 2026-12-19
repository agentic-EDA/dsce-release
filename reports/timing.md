# 紧凑双核设计的存储和时序

本文的全量回归和硬件指标来自帧输出改版前的设计。[帧输出分组](frame-bank.md)和[全机存储审查](storage-review.md)分别记录前两轮改动。最新 83 项回归、面积与时序见[发布前验证](release-validation.md)。

[总报告](../README.md)中的两次时序分析使用同一份双核网表。把时钟周期从 10 ns 减到 4 ns，最差建立时间裕量也恰好减少 6 ns。这个实验测量了现有实现距离目标还有多远，未针对新周期重新映射。

**最慢路径涉及复位，数据通路也需要调整。** [最差路径](../SPEC/G6-250MHz/setup.rpt)从同步复位输入通向子码流复用模块。[寄存器间路径](../SPEC/G6-250MHz/reg2reg_setup.rpt)位于 PQR 内，裕量为 −4.447608 ns。仅处理复位仍无法达到 250 MHz。

## 面积如何计算

综合平台为 Linux x86-64，处理器为 AMD Ryzen AI Max+ 395。Yosys 与 ABC 完成逻辑映射。OpenROAD 26Q2-1164-g08f67ee5ec 读取最终网表和 Nangate45 的 `NangateOpenCellLibrary_typical.lib`，用 `report_design_area` 报告标准单元面积，用 `report_cell_usage` 导出[各类单元的数量和单元面积](evidence/cell_usage.rpt)。时序由 OpenROAD 内的 OpenSTA 分析。

将 34 类单元各自的数量乘以单元面积再求和，得到 **10,179,797.922 µm²**，取整后与[验收记录](../SPEC/G6-compact-final/isolate-ties/result.json)中的 10,179,798 µm² 一致。共 6,698,769 个单元，其中有 564,579 个 DFF，SRAM 宏为零。该面积包含映射后的存储逻辑，尚无布局后的核心面积、芯片面积或布线后时序。

## 哪些模块占用存储

下表来自 **M15（`6bfecfd`）映射前**的 [Yosys 存储清单](evidence/storage-m15.json)。这是优化过程中的一次测量，早于上面的最终面积和时序验收。Yosys 在 `memory_map` 前按位宽乘深度统计每个存储阵列，有写端口的归入 RAM，其余归入 ROM。按同类型实例求和，跨核共享的模块只计一次。表中仅列推断出阵列的模块，延迟队列合并为一行。

| 模块类型 | 实例数 | RAM 位 | RAM (KiB) | ROM (KiB) |
|---|---:|---:|---:|---:|
| `pixel_frontend` | 2 | 297,936 | 36.369 | 0.000 |
| `frame_output` | 1 | 55,680 | 6.797 | 0.000 |
| `substream_mux` | 2 | 43,536 | 5.314 | 0.000 |
| `delay_*` | 126 | 40,032 | 4.887 | 0.000 |
| `ich` | 2 | 36,096 | 4.406 | 0.000 |
| `mode_commit` | 2 | 26,574 | 3.244 | 0.000 |
| `line_store` | 2 | 15,416 | 1.882 | 0.000 |
| `block_prediction` | 2 | 15,360 | 1.875 | 0.000 |
| `flatness` | 2 | 12,032 | 1.469 | 0.000 |
| `pqr` | 2 | 9,216 | 1.125 | 0.000 |
| `entropy` | 8 | 7,680 | 0.938 | 0.000 |
| `rate_control` | 2 | 4,744 | 0.579 | 0.000 |
| `quantize_residual_direct` | 2 | 0 | 0.000 | 0.234 |
| **双核合计** | | **564,302** | **68.885** | **0.234** |

1 KiB = 1,024 B = 8,192 位。按未取整的位数计算，RAM 与 ROM 合计 **566,222 位，约 69.119 KiB**。另有 32,859 位独立触发器，折合约 4.011 KiB，单独统计。映射后的触发器已包含由部分阵列展开的存储，不能再和推断容量相加。

### 各模块的存储阵列

下表按整机合并同名、同规格的阵列。容量按数量 × 深度 × 位宽 ÷ 8,192 换算为 KiB。例如，每个像素前端各有一个 192 字、每字 768 位的 `pf_raw`，两核共 36 KiB。另有两个 4 字、每字 378 位的 `pf_orig`，两者相加得到模块表中的 36.369 KiB。

| 模块 | 阵列 | 数量 | 每个阵列深度（字） | 每字位宽（位） | 合计容量（KiB） |
|---|---|---:|---:|---:|---:|
| `pixel_frontend` | `pf_raw` | 2 | 192 | 768 | 36.000 |
| `frame_output` | `frame_slice_buffers` | 1 | 6 | 8,704 | 6.375 |
| `substream_mux` | `mux_balance_mem` | 2 | 141 | 64 | 2.203 |
| `substream_mux` | `mux_postmux_mem` | 2 | 1,088 | 8 | 2.125 |
| `line_store` | `curr_mem` | 2 | 188 | 32 | 1.469 |
| `block_prediction` | `lines` | 2 | 4 | 1,504 | 1.469 |
| `flatness` | `flat_orig` | 2 | 4 | 1,504 | 1.469 |
| `ich` | `ich_curr` | 2 | 4 | 1,504 | 1.469 |
| `ich` | `ich_orig` | 2 | 4 | 1,504 | 1.469 |
| `ich` | `ich_prev` | 2 | 4 | 1,504 | 1.469 |
| `mode_commit` | `mc_curr` | 2 | 4 | 1,504 | 1.469 |
| `entropy` | `ent_event_value` | 6 | 32 | 32 | 0.750 |
| `mode_commit` | `mc_results` | 2 | 12 | 232 | 0.680 |
| `mode_commit` | `mc_committed` | 2 | 12 | 232 | 0.680 |
| `pqr` | `prev_line` | 2 | 64 | 32 | 0.500 |
| `pqr` | `curr_line` | 2 | 64 | 32 | 0.500 |
| `rate_control` | `rc_event_value` | 2 | 64 | 32 | 0.500 |
| `substream_mux` | `mux_se_size_mem` | 2 | 249 | 8 | 0.486 |
| `line_store` | `prev_mem` | 2 | 4 | 423 | 0.413 |
| `frame_output` | `frame_chunk_sizes` | 1 | 6 | 512 | 0.375 |
| `pixel_frontend` | `pf_orig` | 2 | 4 | 378 | 0.369 |
| `block_prediction` | `last_err` | 2 | 4 | 312 | 0.305 |
| `substream_mux` | `mux_row_band` | 2 | 32 | 32 | 0.250 |
| `substream_mux` | `mux_row_position` | 2 | 32 | 32 | 0.250 |
| `quantize_residual_direct` | `inferred_rom` | 4 | 32 | 15 | 0.234 |

表中列出合计至少 0.25 KiB 的非队列 RAM 及全部 ROM。四个自动推断的只读表统一标为 `inferred_rom`。[完整 CSV](evidence/storage-arrays-m15.csv)还包含较小阵列和各类延迟队列。

## 100 MHz 全顶层验收

96×64 RGB444 8bpc CBR，紧凑 PQR 与行存储，Nangate45 TT，理想互连。
时钟 10 ns，I/O 延迟各 2 ns，负载 20 fF。178/178 模块映射通过。
最终网表包含复位树、驱动缓冲和常量输出单元。

| setup WNS | hold WNS | 两项 TNS | 驱动违例 | 未约束端点 |
|---:|---:|---:|---:|---:|
| +1.507774 ns | +0.087197 ns | 0 | 0 | 0 |

RTL 回归通过 83/83 项。门级零延迟回放覆盖一个固定用例，6,276 字节全部匹配。
详见[联合验收报告](../SPEC/G6-compact-final/gate-01/sta_with_oracle.json)。
G7 布局布线及寄生参数提取尚未进行。

## 250 MHz 时序复测（2026-12-15）

现有网表在 4 ns 下 **setup 未通过**，WNS −4.492226 ns，TNS −249801.94 ns。
hold WNS +0.087197 ns，DRV 和未约束端点均为零。沿用 10 ns 映射，未重新综合。
详见[250 MHz 实测与关键路径](../SPEC/G6-250MHz/README.md)。

## 历史模块级验证数据

以下为理想互连、综合后 STA（Nangate45 typical、1.1 V、25 °C、10 ns 时钟、
2 ns I/O、20 fF 负载、BUF_X1 驱动）。表中结果仅适用于独立模块。

| 模块 / 实例 | 映射结果 | setup WNS / TNS (ns) | hold WNS (ns) | DRV | 备注 |
|---|---:|---:|---:|---:|---|
| `frame_input`（1） | 面积 423 µm² | +5.85 / 0 | +0.09 | 0 | 真实弹性通道边界 +7.29 ns（原 −7.30 ns），无未约束端点 |
| `slice_ctrl`（2） | 11,702 / 11,950 cells | +6.03 / 0 | +0.10 | 0 | 面积 19,999 µm²；块长增量累加与编号收窄；CBR/VBR 定向测试通过 |
| `block_prediction`（2） | 51,486 cells、7,143 DFF 每实例 | +2.68 / 0 | +0.10 | 0 | 面积 80,750 µm²；历史约 3,354,544 cells；8 项重放输出一致 |
| `line_store`（2，紧凑） | 59,286 cells 每实例，约 13 s、峰值 286 MiB | +5.67 / 0 | +0.10 | 0 | 为 `INV_X4` 调整后的独立网表；调整前 +5.54 ns、1 个 max-cap（80 fF > 60.73 fF）；旧配置约 3,845,351 cells |
| `pixel_frontend` c0 | 749,976 cells，237.66 s、峰值 2.34 GiB | +4.94 / 0 | +0.10 | 0 | c1 映射通过，独立 STA 未单列 |

## 双核存储怎样缩小

可写 RAM 从 1,955,958 位减至 564,302 位，减少约 71%。其中，收窄当前行数据这一步减少了 1,040,384 位。下表记录映射前推断出的位数，实际面积还取决于所用单元和外围逻辑。

| 配置 | 可写 RAM 位 | ROM 位 | 独立 FF 位 |
|---|---:|---:|---:|
| 基线 | 1,955,958 | 1,920 | 69,505 |
| 紧凑 PQR | 1,611,902 | 1,920 | 65,403 |
| 紧凑 PQR + 当前行收窄 | 571,518 | 1,920 | 32,891 |
| M15 紧凑配置 | 564,302 | 1,920 | 32,859 |

详细时间线见 [G6 收敛记录](../SPEC/G6-local-closure.md)。
