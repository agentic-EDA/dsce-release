# DSCE v2 发布快照

这份快照取自 `dsce-v2` 的提交（`42874e3`）。可以直接构建 Chronon 模型和 RTL 测试台。下文命令均从仓库根目录开始执行。

## 内容

| 目录 | 内容 |
|---|---|
| `SPEC/` | 实施总纲 `PLAN.md`；`contract/` 设计契约（端口、连接、状态、存储、时序、子 C ABI、映射）；`G6-local-closure.md` 为 模块及全顶层收敛记录，`G6-compact-final/` 保存脱敏后的验收报告 |
| `chronon/` | 完整 DSCE Chronon C++ 模型：15 类型 / 33 实例 / 114 通道 / 124 连接的 YAML、周期单元、子 C 实现 |
| `rtl/` | [arch2code](https://github.com/arch2code/arch2code) RTL 工程（生成的模块、手写 `user/` 实现、Testbench）、手写的算术模块 `direct_leaves.sv`、本地 `rdy_vld_if.sv` 和示例 case 配置包 |
| `token-usage.json` | 会话记录 token 审计统计（路径已脱敏），方法见下文 |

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

## Token 使用情况

统计自 Claude Code 会话 JSONL（`~/.claude/projects/`），覆盖
`2026-11-27T13:20:45Z` 至 `2026-12-14T03:10:05Z`：

| 范围 | 会话文件 | 去重 API 响应 | input | output | cache write | cache read | observed total |
|---|---:|---:|---:|---:|---:|---:|---:|
| 主项目 | 108 | 10,650 | 30,772,891 | 6,941,199 | 0 | 4,416,791,448 | 4,454,505,538 |
| 工作树 | 3 | 869 | 4,614,134 | 494,632 | 0 | 401,175,247 | 406,284,013 |
| FM-Agent 子项目 | 209 | 1,989 | 7,932,819 | 1,854,472 | 0 | 78,133,327 | 87,920,618 |
| **合计** | **320** | **13,508** | **43,319,844** | **9,290,303** | **0** | **4,896,100,022** | **4,948,710,169** |

按模型：

| 模型 | input | output | cache read |
|---|---:|---:|---:|
| `kimi-k3.1-pro` | 34,405,913 | 5,443,521 | 2,947,237,303 |
| `deepseek-flash` | 6,440,176 | 3,223,075 | 1,835,466,880 |
| `MiniMax-M4` | 1,994,849 | 574,020 | 98,969,312 |
| `kimi-for-coding` | 188,147 | 48,260 | 14,135,839 |
| `deepseek-v4-pro` | 290,759 | 1,427 | 290,688 |

同一对 `(message.id, requestId)` 只取最后一条 `message.usage`。`<synthetic>` 记录的用量为零。表中 `observed total` 为四类 token 之和。
同一段上下文每次从缓存读取都会计入 `cache read`。会话记录缺少缓存写入量，表中的 0 表示缺失，统计状态为 `LIMITED`。
费用字段为 `null`。详见 [统计数据](token-usage.json)。
