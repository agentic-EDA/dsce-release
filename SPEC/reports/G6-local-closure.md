# G6 本机收敛记录（2026-12-13）

## M6.3 到 M7

接手基线为 `524f3d4`。在本机重建了 Stage B 前端，175 个模块、167 个顶层单元、
33 个算法实例、126 条 delay、6 个算法黑盒，契约检查通过。本地历史缓存只复用
148/172 个 worker，均为内容等价命中，另外 24 个缺失。Stage B 没有完成 merge
和 STA，不能给出相对 Stage A 的端点差分。

以下实测使用同一 RGB444 8 bpc CBR 配置、Nangate45 typical 1.1 V / 25 °C、
10 ns、2 ns 输入输出延迟、20 fF 输出负载、理想互连。运行目录位于
`.tmp/local-g6/`。表中为 post-synthesis STA，面积单位 µm²，时间单位 ns。

| 范围与运行目录 | Setup WNS / TNS | Hold WNS / TNS | DRV | 面积 |
|---|---:|---:|---:|---:|
| frame_input 原版 frame-base | −9.21 / −289.64 | +0.12 / 0 | 0 | 3,988 |
| frame_input 计数器 frame-next | +5.85 / 0 | +0.09 / 0 | 0 | 423 |
| 原版通道边界 bound2-base | −7.30 / −1681.99 | +0.09 / 0 | 0 | 10,183 |
| 新版通道边界 bound2-next | +7.29 / 0 | +0.09 / 0 | 0 | 6,618 |
| slice_ctrl 块长优化 slice-next | −8.21 / −300.82 | +0.10 / 0 | 341 | 22,436 |
| 加上编号收窄 slice-grid | +6.03 / 0 | +0.10 / 0 | 312 | 17,949 |
| 加上输出缓冲 slice-buf | +6.03 / 0 | +0.10 / 0 | 3 | 19,989 |
| 加上驱动调整 slice-resize2 | +6.03 / 0 | +0.10 / 0 | 0 | 19,999 |

- `frame_input` 仅在握手成功时递增分量、列、行。真实 fanout 和 channel_003、
  channel_067、channel_130 组成的边界复现了 Stage A 的最差路径
  `frame_input/_5982_ → channel_003/_2242_`，原始 slack −7.303628 ns。
  新旧边界均无未约束端点。早期仅接像素通道的试验把常量 task_port_rdy 暴露为
  顶层输出，留下一个未约束端点，已通过接回实际配置通道解决。
- `slice_ctrl` 在 CBR 下直接发送固定块长。VBR 在接受 RC 事件时累加，按有效
  前缀读取历史，末项包含同拍尾项。配置固定为 CBR 时，VBR 求和链会被消去，
  因此表中改善不能外推到 VBR。另将 slice 编号收窄至能覆盖最后一次 +2 的位宽。
  映射后两个核心分别为 11,702 和 11,950 个单元。独立模块的缓冲与三个
  NOR4_X1 → NOR4_X4 替换仅应用于独立网表，后者通过结构比较和局部 SAT。
  首次结构比较发现 14 个悬空别名仅在优化后清理，改为对两侧先统一清理再比较。
- 定向测试覆盖两种模式各 18,432 个分量、输入气泡、背压、中途复位、帧尾停发、
  VBR 同拍尾项、4096 项容量边界和清空后重用。测试直接调用块长任务，
  整机握手由 G5 另验。未做全顶层门级功能仿真。

## 重放

从仓库根目录执行。G5 指向已导出的完整矩阵目录，R 应是新的运行目录。
本机使用的配置与下列矩阵配置只在源目录注释上存在差异。

```bash
export RUN_ROOT=$PWD/.tmp/replay
G5=$HOME/devdisk/dsce-runs/G5/matrix-83-full
R=$RUN_ROOT/G6
P=$G5/runs/functional--base-rgb444-8bpc-cbr/config/dsce_case_config_pkg.sv
bash synth/tests/g6_m7.sh "$G5" "$R/directed"
for unit in frame_input slice_ctrl; do
  python3 scripts/g6_synth.py --target "$unit" --config-package "$P" --run-dir "$R/$unit"
done
python3 scripts/g6_drv_resize.py --target slice_ctrl --src-run "$R/slice_ctrl" --out-run "$R/sized"
python3 scripts/g6_map_hierarchy.py --config-package "$P" --run-dir "$R/frontend"
python3 scripts/g6_mode_commit_boundary.py --frame-input-netlist "$R/frame_input/frame_input.v" \
  --split-manifest "$R/frontend/split/manifest.json" --run-dir "$R/boundary"
```

## M8 和 M9 的验证范围

- `pixel_frontend` 原版在 slang 的 statements.h 断言失败。改为按配置限制行缓存，
  将原始输入存为一维 16 位样本数组。原有可达路径从原始样本直接生成当前行，
  整帧 prepared 数组只被写入和调试读取。删除这份副本及不可达状态后保留原握手。
- `line_store` 原版读入超时（240 s）。当前行保留 4 × 4111 地址，复位仅清有效位。
  前一行按实际带填充宽度存储，以整平面为单位标记有效性。未写入的当前行样本
  在提交时也使用与 Chronon 一致的中点。opcode 2 的内部响应 `value1` 改为 0，
  原先的 FNV 校验值未被 slice_ctrl 消费。子 C 仅在提供 checksum 指针时计算它，
  独立差分驱动仍校验完整 64 位值。
- `substream_mux` 原版在 PROC_DLATCH 达到探测内存上限。后复用缓冲按字节写入，
  已写前缀之外返回零。余额和语法元素 FIFO 使用线性地址，余额写入从 task
  移到时钟进程。去掉从不读取的 shifter 数据副本，保留指针、占用和错误判断。
- 使用 `--full-top` 时，前端和合并均显式清空算法黑盒列表。STA 从已审计的
  merge 继承范围，要求无依赖桩、端口一致、两个 PQR SRAM。未知目标不再默认为
  全顶层。保留默认 PARTIAL_TOP 的三类黑盒，直至两个实例均通过映射和集成验证。

### 映射前存储审计

对 FULL_TOP 切出的六个实例逐个执行与正式 worker 相同的 Yosys 流程，停在
`memory_dff; memory_collect; opt_mem`。同类两个实例的结果一致。
表中是逻辑读写端口，包含并行分片、不同条件下的访问，不能直接当成物理宏端口。

| 存储 | 深度 × 位宽 | 读 / 写 |
|---|---:|---:|
| pf_raw | 18432 × 16 | 126 / 1 |
| pf_orig | 4 × 1344 | 3 / 502 |
| curr_mem | 16444 × 32 | 99 / 1 |
| prev_mem | 4 × 1504 | 3 / 141 |
| mux_balance_mem | 11968 × 1 | 144 / 128 |
| mux_se_size_mem | 2656 × 1 | 24 / 24 |
| mux_postmux_mem | 1088 × 8 | 8 / 18 |
| mux_row_band 和 mux_row_position 各自 | 32 × 32 | 1 / 1 |

现有 2048×8 1RW1R 适配器只覆盖 PQR。其余大数组尚需做存储分组、访存调度
及相应周期验证。直接调用通用 `memory_map` 会把这些数组展开成寄存器和选择树。
本轮未以这种方式替代 SRAM。先用下列命令复核真实需求，运行时间主要在
line_store 和 substream_mux 的优化阶段。

```bash
python3 scripts/g6_map_hierarchy.py --full-top --config-package "$P" --run-dir "$R/full"
python3 scripts/g6_memory_audit.py --split-manifest "$R/full/split/manifest.json" \
  --module dsce_pixel_frontend --module dsce_line_store --module dsce_substream_mux \
  --run-dir "$R/memory"
```

正式合并时使用 `--action merge --full-top`，随后用同一目录执行 `--action sta`。
将该目录传给 `g6_collect.py --full-run` 汇总。仅完成前端不会产生 FULL_TOP STA 结论。
