# DSCE v2 实施总纲：Functional C → Chronon → 有界 XLS + arch2code RTL → 综合 → 物理设计

> 版本：2026-12-03
> 状态：**实施基线/工作计划，不是全部阶段的完成声明**
> 适用范围：DSC 编码器及其 C/C++、RTL、综合和物理实现。
> 本方案明确**不使用 SystemC**。Chronon 承担可执行周期模型职责，Verilator 承担 RTL 仿真职责。
> 2026-12-02 修订：补充 Chronon CMake/YAML、Clang/codegraph 覆盖、C↔C++ 边界映射、阶段检查点和局部/整机结论分离。
> 2026-12-03 修订：增加 Functional C → 模块子 C/ABI → Chronon YAML/C++ 工程的正向生成端；区分骨架生成、构建、YAML 运行和动态正确性，并要求显式实例级连接表。

---

## 1. 总体原则

### 1.1 唯一开发路线

```text
原始 C reference / RC 配置
  ↓
模块化 functional C + 独立功能基线
  ↓
冻结事务、状态、存储、队列、复位、反馈和显式连接契约（由 FM-Agent 插件辅助推导并审核冻结）
  ↓
通用正向生成端：Functional C → 模块子 C/ABI；共同契约 → Chronon YAML/CMake/C++ 骨架
  ↓
审核后的子 C 填入 Chronon C++ 周期壳，完成 tick、pending、reset/backpressure 和状态提交
  ↓
Chronon C++ 周期精确模型（正向生成与 C++ 反向 YAML 审计一致）
  ↓
有界 XLScc 算术切面 + arch2code 直接 RTL
  ↓
Verilator 功能/逐拍差分
  ↓
Yosys 综合、RAM 映射和 OpenSTA
  ↓
Liberty/LEF/SRAM/布局布线/PEX/布线后 STA 的物理实现
```

XLS 只做**有界、可独立验证的算术叶子**。禁止把整个 DSCE C++ Model 原样交给 XLScc，期待自动得到正确的整机 RTL。

### 1.2 各工件的真源

| 工件 | 唯一职责 | 不得替代为 |
|---|---|---|
| 原始 C reference | 算法与数值正确性的独立基准 | Chronon 内部编码库、预捕获码流 |
| functional C | 可维护的模块化功能实现和输入/输出参考，以及模块子 C 的算法来源 | 周期模型或硬件 payload |
| 模块子 C/ABI | 有界算法、事务或下一状态计算；来源函数、状态切片和依赖可追踪 | 整帧编码入口、隐式全局状态或 tick/背压调度 |
| 共同契约 | 事务、位宽、状态所有者、存储、队列、反馈、显式连接、reset/backpressure 的唯一约定 | 从某个工具输出反推的隐含约定 |
| Chronon 生成 YAML/C++ 骨架 | 启动周期模型工程的结构和工厂，记录 GENERATED/SKELETON/NOT_RUN | 已构建、已运行或已验证模型 |
| Chronon C++ | 可执行的周期、状态提交和队列语义模型 | 可综合 RTL 或 SystemC 模型 |
| arch2code YAML | 实例、接口、连接、参数和结构生成输入 | 功能正确性证明 |
| XLScc/IR | 有界算术切面的结构探索和候选实现 | 整机 IR、RAM 时序、帧控制或跨模块反馈 |
| 直接 RTL | 可综合的硬件实现 | 从网表反推的功能模型 |
| 综合/物理报告 | 面积、单元、RAM、时序、功耗和物理证据 | 仿真 wall time 或工具名义吞吐 |

**不得把“由 YAML 生成”或“由 XLS 生成”写成天然正确。** 正确性必须由 reference、Chronon 和真实 RTL 的差分证据建立。

### 1.3 明确禁止

- 不引入 SystemC、TLM、SystemC-to-RTL 转换器或 SystemC 专用验证路径；
- 不把 C 的函数调用次数当作 C++ tick 次数；
- 不把最终码流一致当作逐拍一致；
- 不用预捕获码流代替像素编码；
- 不用旧工程、旧 SV/C++/IR、旧报告或旧 checkpoint 冒充当前实现；
- 不为通过测试而删功能、缩小格式、修改比较阈值、平移拍号或静默去重；
- 不把综合称为布线完成，也不把 floorplan 准备称为物理验收；
- 不把静态 FM-Agent 规格文本当作动态通过证明；
- 不把机械复制 C 函数称为已完成模块子 C；原始全局变量、宏、共享状态和整帧上下文必须经 ABI/状态切分显式处理；
- 不把完整 `DSC_Encode`/`DSC_Algorithm` 链入单个 Chronon 单元旁路其他模块，也不链接原始整帧 reference 编码对象替代周期数据通路；
- 不把生成 YAML/C++ 骨架、C++ 编译成功或 `compile_commands.json` 生成称为子 C 可链接、YAML 可运行或模型正确；
- 不按 payload 名称猜测连接，不使用缺少实例级 `from/to` 的契约生成“完整拓扑”；
- 不把 API 级 `createUnit()` + `connect()` 冒烟当作完整 Chronon 工程，也不把缺少 YAML 拓扑/参数的模型当作可交付模型；
- 不把模块级单元测试、控制握手或局部集成测试称为整机 P0/P1/P2；
- 不把设计契约冻结称为动态验证通过，也不把验证区的 `NOT_RUN` 混入设计区；
- 不把 `compile_commands.json` 存在、codegraph 索引成功或进程退出 0 当作 Clang 覆盖；必须记录实际函数数和 translation unit 数。

---

## 2. 工作区与工具固定

### 2.1 项目目录

```text
${DSCE_V2}/
├── CLAUDE.md
├── contract/
├── functional_c/
├── chronon/
├── xls/
├── rtl/
├── verif/
├── synth/
├── physical/
├── scripts/
└── reports/
```

原始 DSCE 资料只读引用：

```text
${DSCE_ROOT}/
├── reproduction_inputs/reference_model/source/
├── reproduction_inputs/reference_model/rc_*.cfg
├── functional_per_module/
├── chronon/
└── vectors/             # 仅作历史回归参考，不作为新 case 的唯一来源
```

新构建、仿真、trace 和 FM-Agent 工作区默认放在：

```text
${RUN_ROOT}/<stage>/<run-id>/
```

不得在 `chronon_dsce` 内生成新构建物、覆盖历史证据或修改参考源码。

### 2.2 工具锚点

```bash
# 以下默认值仅用于当前开发机；复用时先用环境变量覆盖。
export DSCE_ROOT=${DSCE_ROOT:-$HOME/devdisk/chronon_dsce}
export DSCE_V2=${DSCE_V2:-$HOME/devdisk/dsce-v2}
export RUN_ROOT=${RUN_ROOT:-/tmp/dsce-v2}
export CHRONON_PREFIX=${CHRONON_PREFIX:-$HOME/.local}
export FM_AGENT_ROOT=${FM_AGENT_ROOT:-$HOME/.local/opt/fm-agent/src}
export XLS_DIR=${XLS_DIR:-$HOME/.local/opt/eda-tools/xls/v0.0.0-11111-g6158e366d}
export PPA_ROOT=${PPA_ROOT:-$HOME/.local/opt/eda-tools/ppa}
export CHRONON_FM_ROOT=${CHRONON_FM_ROOT:-$HOME/devdisk/chronon-fm}
export VERILATOR_BIN=${VERILATOR_BIN:-verilator}
```

要求：

- Chronon 头文件、库和 CMake package 均从 `$CHRONON_PREFIX` 获取；
- XLS 使用 `$XLS_DIR/xlscc`、`opt_main`、`codegen_main`；不得假设已删除的 `frontend-build` 或 Bazel 缓存仍存在；
- FM-Agent 从 `$FM_AGENT_ROOT` 加载 `chronon` 和 `functional` 插件；
- `LIBERTY`、`LEF`、`PDK`、`SRAM_LIB` 必须在物理阶段显式固定，禁止引用旧机器路径；
- 所有构建记录写入 `source.json`：源提交、工具版本、命令、配置散列和输入散列；
- Chronon 模型必须是真实 CMake 工程并导出 `compile_commands.json`；YAML 实例、参数和端口连接是交付物，不是可选示例；
- FM-Agent 的 C++ 分析以 compile database 为准：数据库中的源文件必须位于分析快照根内；GCC 专用选项不得传给 Clang；大型依赖 AST 必须使用受限过滤并验证 JSON 可解析；
- 新 Chronon 工程优先遵循用户级 `chronon-sim` skill 的构建、YAML、reset/backpressure 和证据清单。

---

## 3. 阶段 G0：输入冻结与合法域

### 目标

固定 reference、RC 配置、初始几何、格式、位深、速率模式和工具版本，先确认输入合法，再开始实现。

### 工作项

1. 记录原始 C 源、RC 配置和允许的工具输入 SHA-256；
2. 固定 DSC 版本、编解码范围、颜色格式、位深、bpp、slice/band、CBR/VBR；
3. 用原 C `populate_pps` 验证配置合法性；
4. 对非法格式、非法几何和非法 PPS 保留预期失败证据；
5. 生成 `contract/input-manifest.json`，不得以旧绝对路径代替当前路径。

### 通过条件

- 输入清单完整；
- 合法配置可复现；
- 非法配置不被包装成成功；
- 后续 case 的 schema 与合法域一致。

---

## 4. 阶段 G1：Functional C 基线

### 工作项

- 将 reference 拆成模块化 functional C；
- G1 的 FM 功能分析组只承担独立功能基线和后续算法来源，不等于硬件模块，也不等于可直接链接的模块子 C；后者必须在 G2 映射和状态契约下重新形成 next ABI 与来源切片清单；
- 为每个模块编写输入/输出、状态、边界、错误和存储依赖 SPEC；
- 独立编译原始 reference 和拆分 C；
- 对整帧 DSC、PPS、slice/chunk、post-mux bits、reconstruction 做差分；
- 保留原始 C 与拆分 C 的独立产物，不能只用拆分 C 自证；
- 建立 functional C checkpoint：拆分源码、支撑源码、生成脚本、reference/split 二进制、approved 结果摘要、输入/生成清单散列和 git head；
- checkpoint 中的二进制散列必须与 approved 运行记录一致；生成源码可由冻结输入重放生成，可重建的中间产物可被 Git 忽略，但 checkpoint manifest 和可复现命令必须保留。

### 通过条件

- 58 个基础/定向功能用例通过；
- reference 与 split 的 DSC、YUV、encoder reconstruction、PPS 全一致；
- checkpoint 可复现，且源码、二进制、结果和散列互相对应；
- 明确此阶段只证明功能 C，不包含周期、背压、综合或时序结论。

---

## 5. 阶段 G2：共同硬件契约（由 FM-Agent 插件推导）

### 5.1 FM-Agent 在契约推导中的强制职责

本项目的契约不能只靠人工阅读后手写。必须使用当前项目的 FM-Agent 插件先从 C/C++ 源码生成契约初稿，再经结构校验、源码复核和必要的功能证据复核后冻结。

插件来源：

```text
${CHRONON_FM_ROOT}/plugins/functional/
${CHRONON_FM_ROOT}/plugins/chronon/
${CHRONON_FM_ROOT}/generator/
```

它们在本地 FM-Agent 中以软链方式注册：

```text
${FM_AGENT_ROOT}/plugins/functional
${FM_AGENT_ROOT}/plugins/chronon
```

推导关系：

```text
原始 C/C++ reference
  ↓
functional 插件：功能输入/输出、状态、边界、错误和 PQR 事务契约
  ↓
功能源码复核与候选硬件映射（不预设模块数量）
  ↓
正向生成端：Functional C → 模块子 C/ABI；硬件契约 → Chronon YAML/CMake/C++ 骨架
  ↓
填充并审核子 C，完成新的 Chronon C++ tick/状态实现（不读取旧 Chronon 实现）
  ↓
chronon 插件：tick、队列、提交顺序、reset、背压和周期契约；反向导出 YAML 核对一致性
  ↓
动态 P0/P1/P2 证据与契约归并、冲突/未覆盖检查
  ↓
冻结共同硬件与周期契约，之后才允许编写 RTL
```

`functional` 使用 `languages=("c", "cpp")`，同时分析功能 C 和 Chronon C++；`chronon` 只负责 C++ 的周期语义。两者都不把 SystemC 作为输入或中间模型。`generator/` 是独立正向工程生成器，不是从旧 RTL/Slang AST 或旧 Chronon 复制实现的模板；通用示例可脱离 DSCE 运行，DSCE 的类型、实例和连接仅来自本项目契约。

**functional 插件不会自动对齐两侧函数边界。** 它逐函数生成契约，并用声明的 `semantic_mappings`、事务键和 bug validator 处理“多对一/一对多”；这只能避免按函数名误判，不能证明边界等价。边界对应必须在 `contract/mapping.yaml` 和维护的边界表中显式记录，并由动态事务证据或源码复核确认。C++ 独有的队列、背压、reset 和拍序不属于 functional 契约，必须交给 `chronon` 插件和逐事件 trace。

### 5.2 FM-Agent 产物与验证闭环

必须保留：

- `*_functional_spec.md`、`*_functional_info.md`：功能契约及依赖；
- `*_cycle_spec.md`、`*_cycle_info.md`：tick、队列、reset/backpressure 和证据边界；
- `fm_agent/plugin_context.json`、`functional_scope.json`/`chronon_scope.json`；
- `fm_agent/trace/events.jsonl`：实际模型、调用阶段、命令、重试和结果；
- `functional_dynamic_evidence.json` 或 `chronon_dynamic_evidence.json`：动态证据汇总；
- `*_functional_test_plan.yaml` 与 `fm_agent/functional_test_plan.yaml`：从每个功能 SPEC 的结构化 `# Test plan` 导出，包含 case、输入、预期、oracle、comparison_level 和非功能约束；
- `fm_agent/chronon_model.yaml` 与 `chronon_yaml_validation.json`：由实际 Chronon C++ 类、参数、端口和连接导出，包含单元类型、实例、队列、delay 和 reset 证据；
- 测试计划和 YAML 都必须经结构校验；计划生成不等于执行通过，YAML 生成不等于 YAML 驱动仿真通过。

FM-Agent 默认软件推理用于生成和检查函数前置/后置条件。`--only-spec` 只生成契约，不能称为动态验证通过；普通 verify 才进入推理流程。

每次运行必须记录 `only_spec`、`verify`、`estimate` 标志，以及实际模型、实际 Clang/codegraph 覆盖行（函数数和 translation unit 数）、未覆盖项和回退原因。`--only-spec` 运行不得声称产生 reasoning、bug validation 或静态 `MATCH/MISMATCH` 结论。

契约或静态推理出现 `MISMATCH` 时，必须用动态 probe 复核：

```text
静态候选
  ↓
FM-Agent bug_validator
  ↓
functional_run.py / run.py 的真实 C/C++/RTL 对拍
  ↓
confirmed / not_confirmed / unmapped / error
```

未映射或未复现的候选不得标为已确认 bug。

### 5.3 契约推导命令

在 `${DSCE_V2}` 项目根目录执行（实际模型与 token 由第 11 节审计）：

```bash
# 原始 codec 与支撑 C 的独立功能契约发现
python3 scripts/fm_functional.py --source-set codec --refresh
python3 scripts/fm_functional.py --source-set support --refresh

# 中断后续跑
python3 scripts/fm_functional.py --source-set codec --resume
python3 scripts/fm_functional.py --source-set support --resume
```

当前不使用 `${CHRONON_FM_ROOT}/runner/functional_fm.py` 或 `runner/fm.py` 的旧 DSCE 快照，因为它们读取旧 functional/Chronon 实现。新 Chronon C++ 草案形成后，必须增加 v2 自有 `chronon` 插件调用和动态 runner；周期规格未生成前不得进入 G5 RTL。普通 verify 与 bug validator 同样只作用于新实现，不能用旧候选替代。

### 5.4 C ↔ C++ 边界映射

functional 插件不自动推导函数边界对应关系，因此本项目必须维护显式边界表，至少包含：

```text
C 函数集合
C++ 单元/方法
事务键
C 侧循环/状态含义
C++ 侧拍/队列/背压语义
映射状态：EXACT_FUNCTIONAL / PARTIAL_* / PLANNED / UNMAPPED
未覆盖行为
动态证据路径
```

规则：

- `EXACT_FUNCTIONAL` 才允许按函数名辅助定位，但仍以事务或输出比较为准；
- `PARTIAL_*` 必须写明 C 一次调用与 C++ 多拍/多事务的对应关系及未覆盖字段；
- `PLANNED` 只表示目标单元存在，不能用于功能等价声明；
- C++ 独有的队列、delay、背压保持、reset 和仲裁必须由 `chronon` 规格或逐事件 trace 覆盖，不能留空；
- 同一 C 函数映射到多个 C++ 单元，或一个 C++ 单元合并多个 C 函数时，必须列出全部成员，不得静默取其一；
- 未映射或未复现的候选只允许标为 `UNMAPPED`/`not_confirmed`，不得标为已确认 bug。

### 契约内容

`contract/` 至少包含：

```text
ports.yaml          # 端口、类型、方向、位宽、打包方式
connections.yaml    # 实例级 from/to、payload、delay 和外部边界
subc-mapping.yaml   # 模块子 C 入口、来源函数/内部切片、ABI、共享依赖和状态切片
state.yaml          # 状态所有者、初值、提交顺序和可见时刻
memory.yaml         # RAM/寄存器组织、读写延迟、容量和别名
transactions.yaml   # 事务键、payload、合法域和错误行为
timing.yaml         # tick、队列、delay、反馈、背压和 reset
mapping.yaml        # C 函数、Chronon 单元、RTL 模块和 XLS 切面的映射
```

### 必须显式定义

- 每组预测、量化、重建、ICH、VLC、RC 的顺序；
- 行末 BP 与下一行预测的屏障；
- `leftRecon`、最终重建和历史状态的提交时刻；
- FIFO 容量、入队/出队同拍条件、满队列信用释放；
- 多生产者共享队列的仲裁顺序；
- 双 slice 的执行并行与最终 y/x 保序；
- 每个生成实例的 `from/to`、payload、delay、外部输入/输出和未连接边界；
- 每种模块子 C 的 cfg/request/old_state/response/next_state ABI，以及来源函数、函数内部切片、共享纯函数和未覆盖行为；
- C 有符号右移、位宽、截断、饱和、padding 和特殊 16bpc 规则。

### 通过条件

- G2 首先要求 FM-Agent 已实际产生完整功能契约；新 Chronon 草案形成后，还必须由 `chronon` 插件产生周期契约，周期契约是进入 G5 的强制门槛，不可能也不允许通过读取旧 C++ 提前伪造；
- 模块类型和实例数量必须由 FM-Agent 产物、状态/存储/事务边界和源码复核独立推导，**不预设 8 组，也不照搬旧 18 类型/48 实例**；只有分析证据恰好支持该数量时才可采用，且须记录理由；
- 所有识别出的模块、实例及状态均有唯一所有者，原始 C 函数到功能分组的覆盖无遗漏、无未解释重复；
- 所有 C/C++/RTL 映射有来源、有未覆盖项说明；C↔C++ 边界表覆盖全部映射，`PARTIAL_*` 和 `PLANNED` 不得被写成已验证等价；
- 功能契约、边界映射和 G2 检查点形成可复现记录；G2 证据至少包含 SPEC、实际覆盖日志、映射、冻结清单和散列，不能只有摘要；
- 功能契约校验器、源码复核和语义映射审核通过后才允许编写新的 Chronon 草案；周期契约与动态 P0/P1/P2 审核通过后才允许编写 RTL；
- 正向生成端必须有可复现 schema 和来源散列；缺少显式连接或 next ABI 时只能生成 `SKELETON/UNMAPPED`，原始子 C 未独立编译前必须 `compile_subc: false`，不得以骨架生成替代 G2/G3 完成；
- 静态候选必须能用动态 runner 复核，不能把 FM-Agent 的 `MATCH` 直接当硬件正确性结论。

---

## 6. 阶段 G3：Chronon C++ 周期精确模型

### 实现规则

- 新 C++ 草案只依据已审核的功能/候选硬件契约编写，不读取旧 Chronon 实现；草案完成后必须用 `chronon` 插件推导 tick/队列/reset/backpressure 契约，经动态证据复核并冻结后才能进入 RTL；
- 使用普通 `TickableUnit`、`InPort`、`OutPort`、有限队列和显式 delay；
- 禁止 SystemC、lookahead、推测回滚、透明广播和 dependency-only transport；
- 算法由 G1/G2 拆分并审核的模块子 C 实现，Chronon C++ 负责 tick、pending、有限队列、reset/backpressure 和状态提交；允许链接这些模块子 C，但禁止链接原始整帧 reference 编码对象，或用完整 `DSC_Encode`/`DSC_Algorithm` 旁路模块数据通路；
- 子 C 只承担有界算法/事务/下一状态计算，不自行决定 Chronon tick；默认 transaction 壳只有在输出 `send()` 成功后才提交 `next_state`，多端口和复杂调度必须显式实现，不能由生成器猜测；
- baseline/optimized 使用同一 C++ 源码和不同 YAML/参数，不是两个 Chronon 库版本；
- rawcache 拓扑必须与当前 raw 接口匹配，禁止混用旧 `pixel_in` YAML；
- 模型必须是真实 CMake 工程（模型库 + 驱动可执行文件），并导出 `compile_commands.json`；`createUnit()`/`connect()` 手写连线只允许用于 API 级冒烟，正式工程必须由 YAML 定义单元类型、实例、参数、端口和连接；
- **Chronon 工程采用正向生成与反向审计双方向：**`${CHRONON_FM_ROOT}/generator/` 从审核契约生成子 C/ABI、YAML、CMake 和 C++ 骨架以启动工程；`chronon` 插件再从实际 C++ 导出 YAML，核对单元、参数、端口和连接的一致性。不得只手写与源码脱节的拓扑，也不得把早期骨架标为完整模型；
- 原始函数候选仍有全局/宏/整帧依赖时必须标为 `RAW_EXTRACTION_NOT_NEXT_ABI` 并禁止提前编译；只有模块 ABI、状态所有权和独立编译/差分通过后才能启用 `compile_subc`；
- 功能 SPEC 必须含结构化测试计划，插件导出 `*_test_plan.yaml` 和总计划；测试计划要区分 functional、transaction、integration、cycle，不得把 ref C 缺少的周期/reset/背压语义虚构出来；
- YAML 加载后必须核对单元类型、实例数、端口数和连接数，不能只证明文件存在；
- reset 必须分别定义和记录：仿真前初始化复位、帧中取消/重启、输入队列冲刷和 RAM 初始化；未验证的场景标为 `NOT_RUN`。

### 正向生成入口

```bash
python3 scripts/generate_frontend.py --refresh --build
```

当前该入口生成 15 类型、33 实例、114 个模块级通道和 124 条实例连接；14 组显式子 C 已按模块启用，剩余原始函数候选继续禁止编译。首次 15/33/32、无连接的历史快照见 `reports/G3-frontend.md`，当前 33 实例/238 实例端口的真实 YAML 结构运行见 `reports/G3-yaml-structure.json`。完整 C++ 填充工程由 `scripts/build_full_model.py` 注入 `chronon/full/` 并构建单一 `dsce_v2_full` 目标；构建和结构运行均不等于整机 P0/P1/P2 通过。

### 验证

验证分为四级，任何一级通过都不能替代更高一级：

| 级别 | 内容 | 允许的结论 |
|---|---|---|
| 单元级 | 纯算术、状态机、RAM/同步读 | `MODULE_LEVEL` |
| 模块级 | 单元 + 真实有限端口、背压、初始 reset | `MODULE_LEVEL` |
| 集成级 | 控制单元与数据单元的真实完成握手 | `INTEGRATION_LEVEL` |
| 整机 | 完整 slice/frame 编码链路 | 才可称 P0/P1/P2 |

1. **P0 整帧功能**：reference/split 与 Chronon 的 DSC、reconstruction、PPS；
2. **P1 PQR 事务**：按 `(slice, hpos, vpos, sample, unit, qp)` 比较普通/中点残差、重建和原始样本；
3. **P2 环境语义**：背压、reset、队列信用、状态保持和重启；
4. **独立 case 生成**：由 schema 生成新图像、配置和事务，不以 `run_stage05.py` 为唯一 case 来源。

### PQR 观测规则

- 普通场景允许每键 1 或 2 次观测，但必须同键同值；
- 复位场景比较每键最后一次成功尝试，并保留中止尝试统计；
- 同键不同值属于观测冲突，不得静默去重；
- 每个 `case/variant/seed/reset` 使用独立输出目录。

### 通过条件

- 既有完整矩阵：116 个基础变体 + 48 个背压 + 2 个复位，共 **166 个运行通过**；
- 新生成 case 也全部通过 P0/P1；
- 记录独立生成器版本、schema SHA-256、seed 和 case 清单；
- 任何未覆盖格式、几何或场景均标为 `LIMITED`，不得写成全面覆盖；
- 模块级和集成级结果必须单列，不能在未完成整机链路时用它们宣称 G3 通过；
- 每个已实现单元记录：端口/队列、reset 语义、背压保持、差分用例数、未覆盖项和周期规格数量；
- YAML 单元/实例/连接数与冻结契约一致，且实际由 YAML 构建运行；仅 API 连线的模型不能标为 G3 完成。
- **完整 DSCE Chronon YAML 的通过门槛**：冻结的 15 种类型、33 个实例、114 个模块级通道及审核后的 124 条显式实例连接均有真实实现和 `AutoRegisteredUnit` 工厂；子 C ABI、源码拓扑和正向/反向 YAML 无缺失或不一致，导出器结构校验通过，并实际由 YAML 构建运行。仅有 `PqrUnit`/`VectorDriver` 的 YAML、早期无连接的 15/33/32 骨架或其他局部 YAML 不能称为完整 DSCE YAML；
- G2 FM-Agent 全流水线重跑只产生功能/周期契约和测试计划，不自动产生整机 YAML；还必须经过子 C/next ABI、显式连接、正向工程生成、子 C 填充与 C++ 周期实现、实际 YAML 构建运行和动态验证。

---

## 7. 阶段 G4：有界 XLScc 算术切面

### 允许优先使用的切面

| 切面 | 可包含内容 | 明确排除 |
|---|---|---|
| QP/量化 | `MapQpToQlevel`、`QuantizeResidual`、`FindResidualSize`、`PredictSize` | QP 反馈状态机 |
| 预测 | `SamplePredict`、`FindMidpoint`、固定邻域滤波 | RAM 读取调度 |
| 重建 | `PredictionLoop` 的有界算术部分 | 整组控制和历史提交 |
| BP | 固定 component-pixel 候选和决策 | 行级 BP 时序 |
| 平坦度 | 固定窗口、阈值和边界 | 未来行存储 |
| ICH | 固定 32 项查找、valid 子集和选择 | 历史更新时序 |
| DSU | 尺寸、prefix、SE 生成的纯函数部分 | FIFO、substream mux |
| RC | `CalcFullnessOffset`、固定配置的 RC 算术 | 全状态 RC 历史 |
| 行存储/PPS | 有界采样转换和字段打包 | 整帧生成器 |

### 切面输入约束

- 值语义、固定 struct/array、固定循环上界；
- 显式位宽、符号、输入范围和合法配置；
- 不做动态分配、文件 I/O、指针追逐或整帧状态；
- 每个切面都有 C reference 对照和未覆盖说明。

### 工具顺序

```bash
"$XLS_DIR/xlscc" <bounded.cc> --top=<function> --out <slice.ir>
"$XLS_DIR/opt_main" <slice.ir> --out <slice.opt.ir>
"$XLS_DIR/codegen_main" <slice.opt.ir> \
  --generator=combinational --delay_model=unit \
  --top=<function> --module_name=<unique_name> \
  --output_verilog_path=<slice.sv>
```

必要时才使用 pipeline/proc；不得因为有 proc/block 功能就直接转译完整 DSCE。

### 通过条件

- 每个切面 C↔IR/RTL 功能一致；
- 结构性检查、边界检查和合法配置覆盖完成；
- 候选 XLS 叶子与直接 RTL 做面积/时序对照；
- 只有通过验证的叶子才能进入 arch2code RTL。

---

## 8. 阶段 G5：arch2code RTL 与 Verilator

### 实现方式

- 用 arch2code 生成结构、实例、接口和连线；
- 用 XLS 叶子填充允许的算术模块；
- 用直接 RTL 实现 FSM、FIFO、RAM、反馈、复位和保序；
- 不使用 SystemC 模型或 SystemC wrapper；
- 不在生成区域手工修改代码，所有手写逻辑放在用户区域或独立源文件。

### Verilator 验证

- 同一像素、配置、seed、背压和 reset 输入同时驱动 Chronon 与 RTL；
- 比较 DSC、reconstruction、PPS；
- 比较逐 channel 的 `S/R + cycle + payload`；
- 定位首个失配的 slice/band/group/sample、channel、cycle 和字段；
- 不以整体拍号偏移掩盖不同接口的时序问题。

### FM-Agent 对 C++/RTL 的验证

- Chronon 和 RTL 都必须有真实 CMake 工程和编译数据库；C++ 的 `compile_commands.json` 必须覆盖全部模型 TU；
- 先由 `chronon` 插件生成/更新 cycle specs，再运行普通 verify 和 chronon bug validator；`--only-spec` 不能产生该结论；
- 静态候选必须映射到实际 case、channel 和 cycle，并由动态 runner 复现；`confirmed` 必须有真实事件或输出差异；
- 动态 runner 比较功能输出和逐 channel `S/R + cycle + payload`，FM-Agent 文本不能替代该比较；
- 没有 RTL 或没有逐事件 trace 时，相关验证项只能标为 `NOT_RUN`/`UNMAPPED`。

### 通过条件

- 58 个功能 case + 24 个背压 + 1 个三重复位，共 **83 个运行通过**；
- 目标通道事件零失配；
- Verilator lint 无未解释错误/警告；
- 1080p 等大图只在实际执行后记录，不默认宣称已测；
- 通过后才能进入综合。

---

## 9. 阶段 G6：综合与 OpenSTA

### 执行顺序

```text
RTL 规范化
  → elaborate
  → coarse/结构化展开
  → arithmetic/wreduce/peepopt/alumacc/opt
  → 模块 resplit
  → 小阵列映射
  → RAM/标准单元映射
  → check -assert
  → latch 专项检查
  → OpenSTA
```

### 规则

- 小阵列默认按 `SMALL_RAM_MAX_BITS=2048` 处理，大 RAM 保留；阈值变化必须记录理由；
- 使用真实 Liberty、映射网表和时钟约束，不用 `abc -g simple` 冒充标准单元映射；
- 每个实质 pass 保存独立输出和命令，不混用历史 RTLIL；
- 保留 RAM 时，必须注明容量、黑盒边界和未包含的 timing arcs；
- OpenSTA 报告必须含 PVT、单位、clock period、I/O delay、输出 load、wire model、路径起止点及 RAM blackbox 说明。

### 通过条件

- 层次、端口、RAM、mapped cell 和 bit 容量与契约一致；
- 完整 `check -assert` 和专项 latch 检查通过；
- 有真实 reg-to-reg 路径和 WNS/TNS；
- 未收敛必须标为 `FAIL` 或 `LIMITED`，不得用仿真速度代替门级时序；
- 只有可解释的时序收敛后才进入物理实现。

---

## 10. 阶段 G7：物理设计

### 前置条件

- G6 的可接受时序和资源基线；
- 固定的 PDK、Liberty、LEF、RC 规则、PVT 和 IO 约束；
- 选定 SRAM 宏及其真实 LEF/Liberty，不以估算 RAM 代替；
- 真实寄存器/宏面积、端口和功耗边界。

### 物理步骤

```text
floorplan / PDN
  → placement
  → CTS
  → global + detailed routing
  → DRC/LVS
  → RCX / SPEF
  → propagated-clock setup+hold STA
  → 动态/漏电功耗和最终 PPA
```

### 必须获得的证据

1. 实际 floorplan、PDN 和利用率；
2. 真实 LEF/Liberty 与 SRAM 输入电容、延迟和输出负载；
3. 布线后 SPEF 和 RC 来源；
4. 全 chip setup+hold、IO 和 propagated-clock STA；
5. DRC/LVS 结果及未覆盖范围；
6. 基于有界活动窗口的动态/漏电功耗；
7. 最终面积、功耗、频率和限制的分解。

### 禁止

- 不把 floorplan 准备、读值通过、局部 DRC 或 pre-route 面积核算写成物理验收；
- 不把 RAM 黑盒结果称为全芯片时序；
- 不把 schematic-only、C-only 或局部读值结果拼接成最终物理通过；
- 未完成 CTS、布线、SPEF 或 propagated STA 时，状态只能是 `PLANNED`/`NOT_RUN`/`LIMITED`。

---

## 11. 验证与证据治理

### 独立 case 生成

新 case 由 schema 和生成器产生，不依赖 `run_stage05.py` 的历史清单：

```json
{
  "case_id": "generated-0001",
  "values": {"width": 96, "height": 64, "bpc": 8, "vbr": 1},
  "seed": 20261201,
  "reset_cycles": [],
  "generator_version": "casegen-v1",
  "schema_sha256": "<digest>"
}
```

参考输出必须由 C Model 计算，候选 C++/RTL 只消费同一输入。`run_stage05.py` 的 166 项矩阵属于 legacy regression，与 generated cases 分开统计。

### 结果状态

统一使用：

```text
PLANNED
NOT_RUN
PASS
FAIL
LIMITED
UNMAPPED
ERROR
```

每一阶段记录：源提交、工具版本、命令、输入/配置散列、实际退出码、日志路径、比较方法、首个差异和未覆盖范围。

### 证据位置

```text
reports/
├── G0-input.md
├── G1-functional.md
├── G2-contract.md
├── G3-chronon.md
├── G4-xls.md
├── G5-rtl.md
├── G6-synth-sta.md
└── G7-physical.md
```

`evidence/`、`release/` 和大型 trace 不进入 Git。发布时只把必要证据作为 release 附件，不改变仓库历史。

### 阶段检查点

每个阶段结束必须形成可复现 checkpoint，至少包含：

- 源提交和 worktree 脏状态；
- 源码、输入、配置和工具版本散列；
- 生成脚本与重放命令；
- 实际二进制或产物散列；
- 运行结果摘要和原始证据路径；
- 未覆盖范围和验证状态。

各阶段最低内容：

- G1：functional C 源码、支撑源码、reference/split 二进制、approved 58 项摘要和散列；
- G2：功能/周期 SPEC、结构化功能测试计划 YAML、实际 Clang/codegraph 覆盖日志、C↔C++ 边界映射、子 C/ABI 与来源切片清单、实例级连接表、正向生成 schema、冻结清单和散列；
- G3：正向生成 manifest、子 C/ABI、CMake、正向生成和插件反向审计的 Chronon YAML、各自独立的 C/C++ 构建范围、YAML 实际加载/构建/运行记录、单元/集成二进制、差分结果、reset/背压证据和周期规格；
- G4–G7：对应 IR/RTL/网表/SPEF/STA/DRC 输入与输出散列。

checkpoint 归档放 `evidence/`，manifest 和重放命令进入 `reports/`。里程碑提交源码、脚本、报告和清单；可重建的生成物、构建物和大型证据忽略。

### Token 与模型花费审计

本项目所有 FM-Agent 契约推导必须固定使用 `~/.claude/settings.json` 中的 `kimi-k3.1-pro[1m]`，不得继承其他会话的模型覆盖。启动记录只保存 settings 路径、backend、模型名、命令、run-id、开始/结束时间、工作目录、实际退出码及可发现的 Claude Code session/transcript 标识；**不得把 API key、token、Authorization 或其他凭据写入仓库、日志和报告**。

每次模型调用完成后以及每个 G 阶段结束时，必须联合审计：

1. FM-Agent 的 `fm_agent/trace/events.jsonl`、阶段状态、重试和调用结果；
2. Claude Code 会话 JSONL 中实际 `message.usage`，至少分别汇总 `input_tokens`、`output_tokens`、`cache_creation_input_tokens`、`cache_read_input_tokens`，并保留 cache creation 的 5m/1m 细分（若记录提供）；FM-Agent 原版后端使用 `--no-session-persistence`，没有持久化 usage 时不得凭空补算，必须使用本项目审计包装器保存每次 `claude --output-format json` 返回的 usage/modelUsage/session_id，或将子会话持久化后审计；包装器只把纯文本 result 回传给 FM-Agent，不破坏其输出协议；
3. 主会话、子会话、agent/subagent、自动重试、失败和取消后仍已返回 usage 的调用，不得只统计成功规格或最后一次重试；同一次调用的 JSON result 与 JSONL 只用于交叉核对，不得重复相加；
4. 按 session、request/message 标识和时间窗口关联，合并同一流式响应的重复片段，避免 resume、重放或多个 JSONL 引用造成重复计数；
5. 无法与 dsce-v2 运行唯一关联的并发会话 token 必须列为 `UNMAPPED`，不得按时间相近强行摊入本项目。

审计产物至少包括 `reports/token-usage.json` 和各阶段报告中的汇总表，记录 transcript 路径、覆盖时间窗、调用数、模型名、各类 token、未匹配项和统计方法。整个计划的 token 用量可以从会话记录推算，但：

- **token 汇总不自动等于账单金额**；
- 只有取得适用于实际账户和模型的输入、输出、cache write/read、缓存时长及其他费用规则时，才可另列估算金额，并记录币种、价格来源和日期；
- 未获得计费规则时，金额字段必须为 `null`，不得把 token 数换算成伪精确美元或人民币；
- 会话记录缺失、API 未返回 usage 或运行仍在进行时，状态标为 `LIMITED`，不能写成零消耗；
- 不把历史 chronon-fm/chronon_dsce 的 token 数字当作 dsce-v2 当前消耗，历史数字只能单独标记为参考。

---

## 12. 工具与 skill 分工

- **FM-Agent + 当前项目插件**：负责从 C/C++ 推导功能/周期契约、生成规格、静态推理和候选定位；`functional` 用于功能 C/C++，`chronon` 用于 C++ 周期语义。动态 runner 负责真实编译、仿真和比较，不能把插件文本当通过证明；
- `chronon-fm/generator`：项目无关的正向生成端，从 Functional C 和显式契约生成子 C/ABI、Chronon YAML、CMake 和 C++ 骨架；DSCE 适配只提供项目输入，不固化 15/33/32，也不读取旧 RTL/Slang AST；
- `chronon-sim`：Chronon 模型、tick/端口、YAML、CMake、compile database、Clang/codegraph 覆盖和 reset/backpressure 工程规则；
- `chronon-fm`：任务路由、适配器、case 生成、P0/P1、PQR、probe 和报告；
- `arch2code-modeling`：YAML、实例、接口、结构和直接 RTL；
- `eda-verification`：仿真、差分、trace、波形和证据；
- `xls-hls`：有界 XLScc、IR、opt/codegen 和算术叶子；
- `dsce-runbook`：旧 00–08、fanout-01、physical-01 的历史参考，不能当当前默认流程。

**不再使用 SystemC 相关 skill。** `systemc-to-rtl`、`rtl-to-systemc`、SystemC TLM 和 SystemC wrapper 不属于本方案。

---

## 13. 当前证据与最终目标的区别

已有结果可以作为实现起点：

- functional C 的独立基线；
- Chronon 的 166 项功能验证；
- RTL 的 83 项功能/逐拍验证；
- fanout-01 的局部标准单元 STA 和扇出修复；
- physical-01 的部分 SRAM/PEX/floorplan 资料。

但这些结果**不等于 DSCE v2 全链完成**。v2 的最终完成条件是：

```text
G0–G6 全部通过
  + 合法 PDK/Liberty/LEF/SRAM 输入
  + 完成 CTS 与布线
  + 获得 SPEF
  + 完成 propagated-clock setup+hold STA
  + 完成 DRC/LVS 和有界功耗评估
```

在此之前，任何“已完成布线”“物理设计通过”“全芯片 signoff”都不得写入报告。
