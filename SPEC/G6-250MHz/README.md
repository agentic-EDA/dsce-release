# 250 MHz 全顶层时序复测

2026-12-15，**4 ns setup 未通过，hold 通过**。原 10 ns 验收结论保持有效。

本次复用紧凑双核 96×64 RGB444 8bpc CBR 的最终网表，包含驱动缓冲、复位树及常量输出单元。
网表 SHA-256 为 `ba3ba17aeefbddbfb9043e6f0416535658f2dbfe04cb988ff56f39b6c09c78ac`。
以 Nangate45 TT（1.1 V、25 °C）理想连线运行 OpenSTA。仅将时钟周期改为 4 ns，
输入、输出延迟各 2 ns，负载 20 fF，保留同步复位约束。沿用 10,000 ps ABC 映射，
未按 4 ns 重新综合，也未重跑功能回归。耗时 1,015.36 秒，峰值 RSS 30,577,888 KiB。

| 检查 | WNS (ns) | TNS (ns) |
|---|---:|---:|
| Setup | −4.492226 | −249801.94 |
| Hold | +0.087197 | 0 |

驱动违例、未约束端点及缺失 I/O 延迟均为零。WNS 取自六位小数路径报告，
[汇总结果](result.json) 的 metrics 保留工具原始精度。详见[时钟约束](clock.sdc)。

- [最差 setup](setup.rpt) 从同步输入 `rst_n` 到 `substream_mux_c0_i0/_1194313_`。
- [寄存器间 setup](reg2reg_setup.rpt) 在 PQR 核内，裕量 −4.447608 ns。仅优化复位无法达到目标。
- [输入到输出](io_setup.rpt) 从 `rst_n` 到 `frame_status_vld`，裕量 −0.303172 ns。两端 I/O 延迟已占满周期。
- [最差 hold](hold.rpt) 从 channel_018 到 line_store_c0_i0，裕量为正。

后续应分别处理 PQR 数据路径、同步复位路径和端口时序预算。此结果只描述现有映射网表，未覆盖布局布线。
