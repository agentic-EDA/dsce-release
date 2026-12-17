# DSCE v2 双核 DSC 编码器实现与验证报告

本项目从 DSC 编码器的 C 参考实现出发，把整帧编码拆成 15 种模块、33 个实例。Chronon 模型描述各模块每拍怎样处理数据，arch2code 根据同一套接口和连接定义生成 SystemVerilog 模块与连线。模块内部的状态机、存储访问和算术逻辑由手写 RTL 实现。

**紧凑双核版通过了 83 项 RTL 回归。** 综合后又选取一帧 96×64 的 RGB 图像做零延迟门级回放，输出的 **6,276 字节**与参考结果逐字节一致。

**同一份网表在 100 MHz 下通过时序检查，在 250 MHz 下未通过。** 时钟周期缩短到 4 ns 后，最差路径从同步复位输入出发。即使单看寄存器之间的路径，预测、量化与重建模块（PQR）也超出预算约 4.45 ns。两次检查都采用理想互连，尚未布局布线。

本快照取自 `dsce-v2` 提交 `42874e3`。下文的[构建示例](#构建)可以在同一帧上对照 Chronon 和 RTL 的输出。

## 内容

| 目录 | 内容 |
|---|---|
| `SPEC/` | [设计与验证流程](SPEC/PLAN.md)；`contract/` 设计契约（端口、连接、状态、存储、时序、子 C ABI、映射）；`G6-local-closure.md` 为模块及全顶层收敛记录，`G6-compact-final/` 保存脱敏后的验收报告 |
| `chronon/` | 完整 DSCE Chronon C++ 模型：15 类型 / 33 实例 / 114 通道 / 124 连接的 YAML、周期单元、子 C 实现 |
| `rtl/` | [arch2code](https://github.com/arch2code/arch2code) RTL 工程（生成的模块、手写 `user/` 实现、Testbench）、手写的算术模块 `direct_leaves.sv`、本地 `rdy_vld_if.sv` 和示例 case 配置包 |
| `token-usage.json` | 各模型的输入、输出和缓存读取量 |

## 从 C 参考实现到 RTL

C 参考实现给出一帧图像应当编码成哪些字节。实现硬件还要回答两个问题。哪些模块可以同时工作？下游暂时接不住数据时，上游应当保留哪些状态？

1. **划分模块。** 根据 C 函数读写的数据，把预测、重建、熵编码等工作分配给不同模块，在[架构定义](SPEC/contract/hardware-architecture.yaml)中记录实例，在[连接表](SPEC/contract/connections.yaml)中逐条列出发送端、接收端、数据类型和延迟。
2. **建立周期模型。** [Chronon 模型](chronon/chronon/yaml/model.yaml)把实例接到有容量限制的通道上。模块每拍根据输入是否到达、输出能否发送来决定是否推进。这样可以在写 RTL 前检查两个切片核怎样交换数据，以及等待会沿哪些通道传回。
3. **生成 RTL 结构。** 开发时，转换脚本读取架构、端口、连接和 C 接口的数据结构，写出 [arch2code 工程描述](rtl/arch2code/arch/yaml/dsce_frame.yaml)。遇到一个输出接多个接收端，脚本插入广播模块。对延迟一拍的连接，脚本在各分支上分别插入队列。arch2code 再生成类型包、模块端口和[顶层实例连线](rtl/arch2code/rtl/dsce_dsce_frame.sv)。
4. **实现模块行为。** 以 [dsce_pqr.sv](rtl/arch2code/rtl/dsce_pqr.sv) 为例，生成部分声明请求、行存储访问和结果接口。用户代码区引入 [pqr_impl.svh](rtl/arch2code/user/pqr_impl.svh)，由状态机安排读数、计算和发送。[算术模块](rtl/direct_leaves.sv)负责预测、量化和重建等组合运算。
5. **比较整帧输出。** Verilator 将 RTL 和 C++ 测试台编译成可执行文件。[容器示例](Dockerfile)先运行 Chronon，从输出文件中取出 128 字节的图像参数集（PPS），再把 PPS 和原图交给 RTL 测试台。最后用 `cmp` 比较两个完整的 DSCF 文件。这个示例复用了模型的 PPS，单凭文件一致还无法独立验证 PPS 的生成过程。

快照保留了 arch2code 工程描述和生成后的 RTL，未附从设计契约生成工程描述的转换脚本。下面的 CMake 命令直接编译现有源码。各阶段的输入、输出和验证范围见[设计与验证流程](SPEC/PLAN.md)。

### 五路接收端中有一路阻塞时会发生什么

第一个切片核的 PQR 每产生一份结果，就要交给一个模式提交模块和四个熵编码实例。假设其中一路队列已满且本拍没有数据出队，其余四路都能接收。如果四路先收，下拍上游重试时就可能重复发送。

[广播模块](rtl/arch2code/user/pqr_c0_i0__fanout_result_impl.svh)把五路的 `rdy` 相与。只要有一路不能接收，本拍五路都不会写入，PQR 停在 `PQR_SEND`。等五路都能接收时，同一份结果在这一拍分别写入五个[队列](rtl/arch2code/user/stream_delay_impl.svh)。从下一拍起，各接收端可以按自己的进度取走数据。

## G6 紧凑双核全顶层验收

96×64 RGB444 8bpc CBR，紧凑 PQR 与行存储，Nangate45 TT，理想互连。
时钟 10 ns，I/O 延迟各 2 ns，负载 20 fF。178/178 模块映射通过。
最终网表包含复位树、驱动缓冲和常量输出单元。

| setup WNS | hold WNS | 两项 TNS | 驱动违例 | 未约束端点 |
|---:|---:|---:|---:|---:|
| +1.507774 ns | +0.087197 ns | 0 | 0 | 0 |

RTL 回归通过 83/83 项。门级零延迟回放覆盖一个固定用例，6,276 字节全部匹配。
详见[联合验收报告](SPEC/G6-compact-final/gate-01/sta_with_oracle.json)。
G7 布局布线及寄生参数提取尚未进行。

## 250 MHz 时序复测（2026-12-15）

现有网表在 4 ns 下 **setup 未通过**，WNS −4.492226 ns，TNS −249801.94 ns。
hold WNS +0.087197 ns，DRV 和未约束端点均为零。沿用 10 ns 映射，未重新综合。
详见[250 MHz 实测与关键路径](SPEC/G6-250MHz/README.md)。

## 历史模块级验证数据

以下为理想互连、综合后 STA（Nangate45 typical、1.1 V、25 °C、10 ns 时钟、
2 ns I/O、20 fF 负载、BUF_X1 驱动）。不是 FULL_TOP、布线后或 G7 结论。

| 模块 / 实例 | 映射结果 | setup WNS / TNS (ns) | hold WNS (ns) | DRV | 备注 |
|---|---:|---:|---:|---:|---|
| `frame_input`（1） | 面积 423 µm² | +5.85 / 0 | +0.09 | 0 | 真实弹性通道边界 +7.29 ns（原 −7.30 ns），无未约束端点 |
| `slice_ctrl`（2） | 11,702 / 11,950 cells | +6.03 / 0 | +0.10 | 0 | 面积 19,999 µm²；块长增量累加与编号收窄；CBR/VBR 定向测试通过 |
| `block_prediction`（2） | 51,486 cells、7,143 DFF 每实例 | +2.68 / 0 | +0.10 | 0 | 面积 80,750 µm²；历史约 3,354,544 cells；8 项重放输出一致 |
| `line_store`（2，紧凑） | 59,286 cells 每实例，约 13 s、峰值 286 MiB | +5.67 / 0 | +0.10 | 0 | 为 `INV_X4` 调整后的独立网表；调整前 +5.54 ns、1 个 max-cap（80 fF > 60.73 fF）；旧配置约 3,845,351 cells |
| `pixel_frontend` c0 | 749,976 cells，237.66 s、峰值 2.34 GiB | +4.94 / 0 | +0.10 | 0 | c1 映射通过，独立 STA 未单列 |

全顶层映射前推断存储（同配置，双核）：

| 配置 | 可写 RAM 位 | ROM 位 | 独立 FF 位 |
|---|---:|---:|---:|
| 基线 | 1,955,958 | 1,920 | 69,505 |
| 紧凑 PQR | 1,611,902 | 1,920 | 65,403 |
| 紧凑 PQR + 当前行收窄 | 571,518 | 1,920 | 32,891 |
| M15 紧凑配置 | 564,302 | 1,920 | 32,859 |

详细时间线见 [G6 收敛记录](SPEC/G6-local-closure.md)。

## 构建

### 在容器里构建运行时并比较两个编码器的输出

```bash
podman build --layers -t dsce:release .
podman run --rm dsce:release
```

镜像用同一张 96×64 的图片运行 Chronon 和 RTL，逐字节比较两个 DSCF 文件。使用本机回环地址上的代理时，构建命令加上 `--network=host`。

### 本机构建 Chronon 模型（手动）

先安装 [Chronon](https://github.com/chronon-sim/chronon)，将 `CHRONON_PREFIX` 设为安装目录。

```bash
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$CHRONON_PREFIX"
cmake --build build --parallel 4
# 生成 dsce_v2_full 与 dsce_v2_full_reset
cd chronon
../build/dsce_v2_full chronon/yaml/baseline.yaml
```

`chronon/yaml/baseline.yaml` 使用 96×64 示例（`example-case/`，
`run_cycles` 上限 2000 万），输出写到当前目录的 `out.dsc`。
参数使用相对路径，命令需在 `chronon/` 目录执行；更换输入时更新 YAML 中的
`example-case/...` 路径和 `run_cycles`。

### 本机构建 RTL 测试台（手动）

RTL 工程依赖 Verilator；`rdy_vld_if.sv` 已随仓库提供：

```bash
cd rtl/arch2code
cmake -S . -B build -G Ninja \
  -DDSCE_COMPACT=ON \
  -DCASE_PACKAGE=$PWD/example-config/dsce_case_config_pkg.sv
cmake --build build --parallel 4        # 生成 dsce_frame_rtl
cmake --build build --target rtl-lint   # 仅 lint
```

`DSCE_COMPACT=ON` 同时启用两项紧凑存储宏，省略该选项保留原默认配置。
`example-config/` 是示例导出的配置包，仅用于构建和 lint；替换
`CASE_PACKAGE` 可编译其他用例。

本次以 Verilator 5.051 构建紧凑版，96×64 示例输出 6,276 字节，与预期码流逐字节一致。
严格 `rtl-lint` 读取已有的 `lint_waivers.vlt`，紧凑版仍有 16 条告警，默认版有 18 条，
该目标会返回非零。与旧快照在相同条件下对比，两种配置均减少 2 条告警。

## 各模型的 Token 用量

统计覆盖 2026 年 11 月 27 日至 12 月 14 日（UTC）。同一段上下文每次从缓存读取都会计入读取量。缓存写入量缺失，表中仅列出有记录的三项。[下载按模型统计的数据](token-usage.json)。

| 模型 | 输入 | 输出 | 缓存读取 |
|---|---:|---:|---:|
| `kimi-k3.1-pro` | 34,405,913 | 5,443,521 | 2,947,237,303 |
| `deepseek-flash` | 6,440,176 | 3,223,075 | 1,835,466,880 |
| `MiniMax-M4` | 1,994,849 | 574,020 | 98,969,312 |
| `deepseek-v4-pro` | 290,759 | 1,427 | 290,688 |
| `kimi-for-coding` | 188,147 | 48,260 | 14,135,839 |
