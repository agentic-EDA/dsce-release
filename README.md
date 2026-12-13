# DSCE v2 发布快照

来源：`dsce-v2` 仓库分支 `ich-m6-status-contract`，提交 `0738dbb`。
本目录是独立 git 仓库，只包含 SPEC、可编译的 Chronon C++ 模型和 RTL 工程；
主仓库的脚本、工具和运行目录不在本发布中。

## 内容

| 目录 | 内容 |
|---|---|
| `SPEC/` | 实施总纲 `CLAUDE.md`；`contract/` 冻结契约（端口、连接、状态、存储、时序、子 C ABI、映射）；`reports/` 阶段规格与证据边界报告 |
| `chronon/` | 完整 DSCE Chronon C++ 模型：15 类型 / 33 实例 / 114 通道 / 124 连接的 YAML、周期单元、子 C 实现和 CMake 工程 |
| `rtl/` | arch2code RTL 工程（生成的模块、手写 `user/` 实现、Testbench）、有界直接 RTL 叶子 `direct_leaves.sv`、本地 `rdy_vld_if.sv` 和示例 case 配置包 |
| `token-usage.json` | 会话记录 token 审计原始数据，方法见下文 |

## 构建

Chronon 模型依赖已安装的 Chronon C++ 库（`find_package(chronon CONFIG)`）：

```bash
cd chronon
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH=$CHRONON_PREFIX
cmake --build build --parallel 4
# 生成 dsce_v2_full 与 dsce_v2_full_reset
./build/dsce_v2_full chronon/yaml/baseline.yaml
```

`chronon/yaml/baseline.yaml` 已带一个 96×64 示例 case（`example-case/`，
`run_cycles` 上限 2000 万，约 5 秒完成），输出写到当前目录的 `out.dsc`。
参数使用相对路径，命令需在 `chronon/` 目录执行；换 case 时更新 YAML 中的
`example-case/...` 路径和 `run_cycles`。

RTL 工程依赖 Verilator；`rdy_vld_if.sv` 已随仓库提供：

```bash
cd rtl/arch2code
cmake -S . -B build -G Ninja \
  -DCASE_PACKAGE=$PWD/example-config/dsce_case_config_pkg.sv
cmake --build build --parallel 4        # 生成 dsce_frame_rtl
cmake --build build --target rtl-lint   # 仅 lint
```

`example-config/` 是示例 case 导出的配置包，仅用于构建和 lint；替换
`CASE_PACKAGE` 可编译其他 case。

本发布在 2026-12-13 独立验证过：Chronon 工程在发布副本上 cmake
configure/build 退出 0（38 个构建步骤）；示例 case 运行 `dsce_v2_full`
退出 0 并产生 `out.dsc`（96×64，2000 万周期上限，约 5.4 秒）。RTL 工程在
本地化接口和 `example-config/` 下 Verilator lint 与完整 CMake/Verilated
Testbench 构建均退出 0（293 个构建步骤；lint 有少量 `WIDTHTRUNC`/`BLKSEQ`
warning，与 `-Wno-fatal` 一致）。这些只证明发布副本可构建、可执行；示例运行
不构成整机 P0/P1/P2 或逐拍差分结论。

## 状态边界

- G5（arch2code RTL + Verilator）在声明域内 **PASS**：83 项功能/背压/复位运行；
- G6 综合/STA 为 **LIMITED**，G7 物理设计为 **NOT_RUN**；
- SIMPLE422 色度越界与旧 seed 语义为已接受的 `LIMITED`；1080p 等大图
  `NOT_RUN`；
- 详细证据与限制见 `SPEC/reports/`，不得把本发布当作全链完成声明。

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

方法：每条 JSONL 的 `message.usage` 按 `(message.id, requestId)` 去重并仅保留
最后一份，四类 token 相加；`<synthetic>` 记录为零。`observed total` 包含在
多次请求中重复覆盖同一上下文的 cache read，不是独立新 token，也不是账单金额。
会话记录未提供 cache write（字段为 0），因此状态为 **LIMITED**；金额字段为
`null`，没有可用计费规则。历史 `chronon_dsce` 项目会话不计入。当前会话仍在
运行，数字会随后续调用变化。原始数据见 `token-usage.json`。
