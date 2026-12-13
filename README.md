# DSCE v2 发布快照

这份快照取自 `dsce-v2` 的 `ich-m6-status-contract` 分支（`0738dbb`）。可以直接构建 Chronon 模型和 RTL 测试台。下文命令均从仓库根目录开始执行。

## 内容

| 目录 | 内容 |
|---|---|
| `SPEC/` | 实施总纲 `PLAN.md`；`contract/` 设计契约（端口、连接、状态、存储、时序、子 C ABI、映射） |
| `chronon/` | 完整 DSCE Chronon C++ 模型：15 类型 / 33 实例 / 114 通道 / 124 连接的 YAML、周期单元、子 C 实现 |
| `rtl/` | [arch2code](https://github.com/arch2code/arch2code) RTL 工程（生成的模块、手写 `user/` 实现、Testbench）、手写的算术模块 `direct_leaves.sv`、本地 `rdy_vld_if.sv` 和示例 case 配置包 |
| `token-usage.json` | 按会话汇总的 token 用量，方法见下文 |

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
