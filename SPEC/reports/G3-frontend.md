# G3：Functional C / 契约驱动的 DSCE 前端生成

日期：2026-12-03

状态：**LIMITED**。本报告记录 2026-12-03 的首次骨架快照：15 类型、33 实例、32 端口；当时子 C next ABI、实例级连接、YAML 运行和整机验证均未完成。

> 2026-12-04 后续进展：契约已扩展为 114 个模块级通道和 124 条实例连接；33 实例/238 实例端口的真实 YAML 结构加载运行见 `G3-yaml-structure.json`；14 组显式子 C 的模块级差分见 `G3-subc-*.json`；完整 C++ 模型构建入口为 `scripts/build_full_model.py`。这些结果仍未构成整机 P0/P1/P2 通过。

## 1. 输入和生成链

新增 `scripts/generate_frontend.py`，输入仅来自当前项目：

- G1 `functional_c/group_p*.c` 和支撑 C/H；
- G2 `hardware-architecture.yaml`、`mapping.yaml`、`ports.yaml`、`state.yaml`、`memory.yaml` 和 `timing.yaml`；
- `chronon-fm/generator/` 通用正向生成器。

不读取 RTL、Slang AST、旧 `functional_per_module` 或旧 Chronon 实现，也不使用 SystemC。

```bash
python3 scripts/generate_frontend.py --refresh --build
```

构建和生成物位于 `/tmp/dsce-v2/G3/frontend/`，机器可读摘要为 `reports/G3-frontend.json`。

## 2. 实际生成结果

| 项目 | 结果 |
|---|---|
| 模块类型 | 15，与冻结契约一致 |
| 模块实例 | 33，与冻结契约一致 |
| 模块端口 | 32，与 `ports.yaml` 一致 |
| 提取函数 | 59，均记录来源文件、行号和散列 |
| C++ 工厂骨架 | 全部为 `AutoRegisteredUnit` |
| C++ 骨架构建 | PASS，真实 CMake/Ninja |
| C++ translation units | 1/1 `model.cpp`，compile database 已生成 |
| 显式连接 | 0，`UNMAPPED` |
| 子 C 状态 | `RAW_EXTRACTION_NOT_NEXT_ABI` |
| 原始子 C 构建 | NOT_RUN，当前刻意排除 |
| YAML 运行 | NOT_RUN |
| 整机 P0/P1/P2 | NOT_RUN |

配置 SHA-256：`fcb6360b4a3443365a53eb0086d28072a04e8ec77609698540eeeff86b4fd076`。

生成模型 YAML SHA-256：`9f898faae9889669d16f1c60b880eeef514560289e295b26029c6e9aa73e8abc`。

这里的 YAML 只有单元类型和实例，没有伪造连接；C++ 构建 PASS 只证明骨架可编译，不证明子 C 可链接或模型可运行。

## 3. 原始子 C 首次构建失败及处理

初次尝试直接编译机械抽取的 59 个函数时构建失败。典型错误包括：

- `native420`、`native422`、`bitsPerPixel` 等源文件级配置未定义；
- `RANGE_CHECK` 等宏依赖原文件上下文；
- 量化表和共享状态仍由外部全局定义持有；
- `DSC_Algorithm`、`DSC_Encode` 仍含整帧/整切片编排。

这证明“函数体复制成功”不等于“模块子 C 可独立编译”。没有通过补全局变量、链接整帧 `DSC_Encode` 或删除依赖来伪造成功。

当前生成契约显式设置 `compile_subc: false`，因此本轮构建范围仅为生成的 Chronon C++ 骨架。原始函数候选保留在 `/tmp` 供 ABI 和状态切分审核，状态为 `RAW_EXTRACTION_NOT_NEXT_ABI` 和 `subc_build_status=NOT_RUN`。

## 4. 新发现的 G2 输入缺口

`contract/ports.yaml` 当前记录每个通道的 owner、方向、payload 和 queue_depth，但没有实例级：

```text
from: <source-instance>.<output-port>
to: <destination-instance>.<input-port>
```

所以本轮可以生成 15/33/32 的结构骨架，却不能生成可信的完整连接拓扑。后续必须增加并审核 `connections.yaml` 或等价显式连接表，包含多实例展开、payload、delay 和未连接外部边界；不能仅按 payload 名称猜测连线。

## 5. 后续门槛

1. 将原始函数候选切为有界模块 next ABI，明确 cfg/request/old_state/response/next_state；共享纯函数单独管理；
2. 对 `DSC_Algorithm`、`DSC_Encode` 做函数内部阶段切片，禁止整函数塞入 `slice_ctrl` 旁路其他模块；
3. 补齐并审核实例级连接表；
4. 实现 C++ tick、pending、reset、backpressure 和状态提交，链接审核后的子 C；
5. 子 C 独立编译/对拍后，再启用 `compile_subc`；
6. YAML 实际加载、构建和运行后，核对 15 类型、33 实例及审核后的真实连接数；
7. 最后执行模块、集成和整机 P0/P1/P2，不把本轮骨架构建写成 G3 完成。

测试：dsce-v2 共 13/13 PASS，其中新增 3 项前端生成测试；通用非 DSC 的完整生成/YAML 动态示例见 `chronon-fm/reports/generator-2026-12-03.md`。

本轮生成器命令本身不调用 FM-Agent 或外部模型。主会话和子 agent 的 token 仍按总纲第 11 节单独审计；G3 尚未完成，本次不封存阶段 token 总账。
