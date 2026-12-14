# DSCE v2 发布快照

这份快照取自 `dsce-v2` 的 `m6-by-deepseek` 分支（`d134703`）。可以直接构建 Chronon 模型和 RTL 测试台。下文命令均从仓库根目录开始执行。

## 内容

| 目录 | 内容 |
|---|---|
| `SPEC/` | 实施总纲 `PLAN.md`；`contract/` 设计契约（端口、连接、状态、存储、时序、子 C ABI、映射）；`G6-local-closure.md` 为 M6–M14 的模块数据与复现记录 |
| `chronon/` | 完整 DSCE Chronon C++ 模型：15 类型 / 33 实例 / 114 通道 / 124 连接的 YAML、周期单元、子 C 实现 |
| `rtl/` | [arch2code](https://github.com/arch2code/arch2code) RTL 工程（生成的模块、手写 `user/` 实现、Testbench）、手写的算术模块 `direct_leaves.sv`、本地 `rdy_vld_if.sv` 和示例 case 配置包 |
| `token-usage.json` | 按会话汇总的 token 用量，方法见下文 |

## 模块级验证数据（设计提交 d134703）

以下为理想互连、综合后 STA（Nangate45 typical、1.1 V、25 °C、10 ns 时钟、
2 ns I/O、20 fF 负载、BUF_X1 驱动）。不是 FULL_TOP、布线后或 G7 结论。

| 模块 / 实例 | 映射结果 | setup WNS / TNS (ns) | hold WNS (ns) | DRV | 备注 |
|---|---:|---:|---:|---:|---|
| `frame_input`（1） | 面积 423 µm² | +5.85 / 0 | +0.09 | 0 | 真实弹性通道边界 +7.29 ns（原 −7.30 ns），无未约束端点 |
| `slice_ctrl`（2） | 11,702 / 11,950 cells | +6.03 / 0 | +0.10 | 0 | 面积 19,999 µm²；块长增量累加与编号收窄；CBR/VBR 定向测试通过 |
| `block_prediction`（2） | 51,486 cells、7,143 DFF 每实例 | +2.68 / 0 | +0.10 | 0 | 面积 80,750 µm²；历史约 3,354,544 cells；8 项重放输出一致 |
| `line_store`（2，紧凑） | 59,286 cells 每实例，约 13 s、峰值 286 MiB | +5.67 / 0 | +0.10 | 0 | 为 `INV_X4` 调整后的独立网表；调整前 +5.54 ns、1 个 max-cap（80 fF > 60.73 fF）；旧配置约 3,845,351 cells |
| `pixel_frontend` c0 | 749,976 cells，237.66 s、峰值 2.34 GiB | +4.94 / 0 | +0.10 | 0 | c1 映射通过，独立 STA 未单列 |
| `substream_mux`（2） | 候选映射未全部完成 | — | — | — | 余额 FIFO 144R/128W→12R/6W；SE 24/24→3/3；8 项重放输出一致；组合筛查 213 级；FULL_TOP 映射和 STA 未完成 |
| FULL_TOP 前端 | 178 modules、167 顶层单元、126 delay、0 算法黑盒 | — | — | — | 169/178 缓存命中；174/178 已映射；merge 和 STA **NOT_RUN** |

全顶层映射前推断存储（同配置，双核）：

| 配置 | 可写 RAM 位 | ROM 位 | 独立 FF 位 |
|---|---:|---:|---:|
| 基线 | 1,955,958 | 1,920 | 69,505 |
| 紧凑 PQR | 1,611,902 | 1,920 | 65,403 |
| 紧凑 PQR + 当前行收窄 | 571,518 | 1,920 | 32,891 |

**结论**：上述是分散的模块级证据，覆盖 174/178 个模块；`substream_mux`、
FULL_TOP merge/STA 和完整 83 项回归尚未完成，G6 仍为 FAIL，G7 不准入。
详细时间线和复现命令见 [G6 收敛记录](SPEC/G6-local-closure.md)。

## 构建

### 在容器里比较两个编码器的输出

```bash
podman build --layers -t dsce:release .
podman run --rm dsce:release
```

镜像用同一张 96×64 的图片运行 Chronon 和 RTL，逐字节比较两个 DSCF 文件。使用本机回环地址上的代理时，构建命令加上 `--network=host`。

### 本机构建 Chronon 模型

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

### 本机构建 RTL 测试台

RTL 工程依赖 Verilator；`rdy_vld_if.sv` 已随仓库提供：

```bash
cd rtl/arch2code
cmake -S . -B build -G Ninja \
  -DCASE_PACKAGE=$PWD/example-config/dsce_case_config_pkg.sv
cmake --build build --parallel 4        # 生成 dsce_frame_rtl
cmake --build build --target rtl-lint   # 仅 lint
```

`example-config/` 是示例导出的配置包，仅用于构建和 lint；替换
`CASE_PACKAGE` 可编译其他用例。

## 示例运行记录

2026-12-13，Chronon 模型构建成功，用 `dsce_v2_full` 运行 96×64 示例，用时约 5.4 秒，生成了 `out.dsc`。
RTL 测试台也构建成功。Verilator lint 使用 `-Wno-fatal`，检查通过，报告了少量 `WIDTHTRUNC` 和 `BLKSEQ` 警告。

要检查输出和逐拍行为，请按 [实施计划](SPEC/PLAN.md) 中的 G3 和 G5 步骤，参照 [接口和时序契约](SPEC/contract/) 做差分测试。计划中的脚本、工具和报告路径指向主仓库。

## Chronon 更新说明（d134703）

- `chronon/chronon/include/core_units.hpp`：`LineStoreUnit` 的 opcode 2 响应不再计算诊断校验和，`value1` 置零；Chronon 与 RTL 同步。
- `chronon/subc/line_store.c`：仅在传入 checksum 指针时计算 FNV；独立子 C 差分仍可校验完整值。
- YAML 拓扑、队列参数、通道和 `dsce_v2_generated/*` 包装未变，因为接口和周期契约未改。
- `chronon/generation-manifest.json` 是 0738dbb 的生成记录，其中 subc 源码哈希早于本次更新；CMake 只读取它的 `subc_enabled_sources` 列表，不校验哈希，因此不影响构建。该 manifest 不作为当前源文件的哈希证据。

## Token 使用情况

统计自 Claude Code 会话 JSONL（`~/.claude/projects/`），覆盖
`2026-11-27T13:20:45Z` 至 `2026-12-13T09:08:45Z`：

| 范围 | 会话文件 | 去重 API 响应 | input | output | cache write | cache read | observed total |
|---|---:|---:|---:|---:|---:|---:|---:|
| 主项目 | 108 | 10,474 | 30,632,332 | 6,816,383 | 0 | 4,330,315,928 | 4,367,764,643 |
| 工作树 | 2 | 802 | 4,550,462 | 466,073 | 0 | 393,815,759 | 398,832,294 |
| FM-Agent 子项目 | 209 | 1,989 | 7,932,819 | 1,854,472 | 0 | 78,133,327 | 87,920,618 |
| **合计** | **319** | **13,265** | **43,115,613** | **9,136,928** | **0** | **4,802,265,014** | **4,854,517,555** |

按模型：

| 模型 | input | output | cache read |
|---|---:|---:|---:|
| `kimi-k3.1-pro` | 34,405,913 | 5,443,521 | 2,947,237,303 |
| `deepseek-flash` | 6,235,945 | 3,069,700 | 1,741,631,872 |
| `MiniMax-M4` | 1,994,849 | 574,020 | 98,969,312 |
| `kimi-for-coding` | 188,147 | 48,260 | 14,135,839 |
| `deepseek-v4-pro` | 290,759 | 1,427 | 290,688 |

同一对 `(message.id, requestId)` 只取最后一条 `message.usage`。`<synthetic>` 记录的用量为零。表中 `observed total` 为四类 token 之和。
同一段上下文每次从缓存读取都会计入 `cache read`。会话记录缺少缓存写入量，表中的 0 表示缺失，统计状态为 `LIMITED`。
费用字段为 `null`。统计不含旧项目 `chronon_dsce` 的会话。详见 [统计数据](token-usage.json)。
