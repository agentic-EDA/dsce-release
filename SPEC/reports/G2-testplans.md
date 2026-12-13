# G2 functional 测试计划：复用旧 SPEC 的追加式生成

日期：2026-12-04

## 结论

- **测试计划 artifact：PASS。** codec 38/38、support 40/40 单元全部生成并导出测试计划，共 **78 个单元、550 个测试点**，结构校验 0 问题。
- **测试执行状态：NOT_RUN。** 所有 case 均为 `PLANNED`；生成计划不等于动态执行通过。
- **G2 总体仍为 LIMITED。** 功能契约复用旧 `--only-spec` 运行；本轮没有重跑动态 P0/P1/P2、PQR 事务、周期或 RTL 验证。

## 为什么复用旧 SPEC

`chronon-fm` 自旧运行以来对 functional 插件的唯一改动是提交 `967a70c`：新增 `# Test plan` 要求、`test_plan.py` 导出器和 validator 校验。旧 SPEC 的标题、输入/输出/状态语义、Evidence 和依赖标记均未变化。

逐条复核结果：

- codec：38/38 旧 SPEC 除缺少 `# Test plan` 外，全部通过新 validator；
- support：40/40 旧 SPEC 同样只缺少 `# Test plan`。

因此本轮保留已审核的函数契约，只让受审计模型调用为每个单元生成测试计划，不重新生成契约，避免语义漂移。

## 方法

```text
evidence/G2/{codec,support}/extracted_functions   # 冻结的已审核 SPEC/依赖/源码
  ↓ 逐单元提示：只读 SPEC 和原始函数源码，只输出 YAML 测试计划
scripts/claude（固定 kimi-k3.1-pro[1m]，逐调用审计）
  ↓ plugins/functional/test_plan.extract_test_plan 校验
  ↓ 前缀逐字节比对：新 SPEC 必须以旧 SPEC 为前缀
旧 SPEC + "\n\n# Test plan\n```yaml ... ```"
  ↓ plugins/functional/test_plan.generate_test_plans
*_test_plan.yaml + fm_agent/functional_test_plan.yaml
```

约束：

- 模型只输出 YAML 代码块，不允许修改契约；
- `purpose`、`expected`、`oracle` 必须是字符串；`status=PLANNED`；
- `comparison_level` 只能是 functional/transaction/integration/cycle，functional C 禁止虚构 cycle 级；
- functional C 没有周期、队列、背压或 reset 语义时，必须在 `nonfunctional_constraints` 显式说明；
- 每个单元使用独立审计目录，避免并发共用 settings 文件，并逐调用保存 usage。

## 按模块统计

### codec（38 单元 / 280 测试点）

| 分析组 | 唯一单元 | 测试点 |
|---|---:|---:|
| 配置投影、状态初始化与 QP/尺寸基础 | 7 | 45 |
| PQR 事务：预测、量化与基础重建 | 4 | 29 |
| ICH、平坦度与跨行块预测决策 | 10 | 79 |
| 组熵语法、模式提交与速率控制 | 11 | 83 |
| Slice 编排、行存储、图像区域输出与 API | 6 | 44 |
| **合计** | **38** | **280** |

### support（40 单元 / 270 测试点）

| 分析组 | 唯一单元 | 测试点 |
|---|---:|---:|
| 位流与 FIFO 基础契约 | 11 | 69 |
| 色彩与 simple422 区域转换 | 6 | 38 |
| 配置派生、RC 参数与 QP 映射 | 7 | 53 |
| PPS 序列化、解析与可观测输出 | 4 | 29 |
| 子流复用与虚拟解码状态 | 5 | 35 |
| slice、band 与 DSCF 帧级编排 | 2 | 14 |
| 辅助软件（非硬件） | 5 | 32 |
| **合计** | **40** | **270** |

## 校验结果

| 检查 | 结果 |
|---|---|
| 插件测试计划 schema | PASS（78/78） |
| 聚合导出 `functional_test_plan.yaml` | PASS |
| 追加式前缀不变 | PASS（78/78） |
| 全局 case id 重复 | 0 |
| `status != PLANNED` | 0 |
| functional C 出现 `cycle` 级 | 0 |
| 缺少 `nonfunctional_constraints` | 0 |
| `check_fm_artifacts.py`（SPEC/依赖） | PASS（codec 38/38，support 40/40） |
| 动态执行 | NOT_RUN |

比较级别分布：codec 268 个 `functional` + 12 个 `transaction`（PQR 相关）；support 270 个 `functional`；`cycle` 为 0。没有任何 case 被标为已执行。

`check_fm_artifacts.py` 的 PASS 只证明 SPEC/依赖完整；其 `dynamic_evidence` 已显式改为 `NOT_RUN`，没有把旧 G1 动态结果回填给本轮测试计划。

## 证据与审计

| 项目 | codec | support |
|---|---|---|
| 运行目录 | `/tmp/dsce-v2/G2/testplan-codec` | `/tmp/dsce-v2/G2/testplan-support` |
| 单元/测试点 | 38 / 280 | 40 / 270 |
| 模型调用 | 45 | 48 |
| 全部退出码 | 0 | 0 |
| usage_status | PASS 45/45 | PASS 48/48 |
| 证据目录 | `evidence/G2-testplans/codec/` | `evidence/G2-testplans/support/` |
| 归档 SHA-256 | `d5205e54e70df6b439256da6372e8ac09d8cfd0a9a2c7b3937d62f4f0789ed7d` | `165c91a6ce803a36a9248991c1d06757cd7acb1164b9387363fe1c2ed5b76a70` |

逐调用 token（优先 `modelUsage`，JSON result 仅交叉核对）：

| 范围 | calls | input | output | cache creation | cache read | observed total |
|---|---:|---:|---:|---:|---:|---:|
| codec | 45 | 362,787 | 289,323 | 0 | 2,030,701 | 2,682,811 |
| support | 48 | 296,792 | 239,874 | 0 | 1,353,472 | 1,890,138 |
| **合计** | **93** | **659,579** | **529,197** | **0** | **3,384,173** | **4,572,949** |

cache creation 的 5m/1m 细分为 0；没有取得计费规则，金额字段保持 `null`。

## 限制

1. 函数契约来自 2026-12-01 的已审核 `--only-spec` 运行，本轮没有重新生成；
2. 测试计划是计划，550 个 case 全部 `PLANNED`，没有执行结果；
3. `comparison_level=transaction` 的 case 仍需要后续 PQR 动态 runner 执行；
4. 没有周期、队列、reset、背压、RTL 或综合结论；
5. 不能把本报告写成“FM-Agent 全流水线重跑”或“G2 验证通过”。

## 复现

```bash
python3 scripts/add_functional_test_plans.py --source-set codec --refresh --workers 2
python3 scripts/add_functional_test_plans.py --source-set support --refresh --workers 2
python3 scripts/summarize_functional_test_plans.py \
  --run-dir /tmp/dsce-v2/G2/testplan-codec --source-set codec
python3 scripts/summarize_functional_test_plans.py \
  --run-dir /tmp/dsce-v2/G2/testplan-support --source-set support
python3 scripts/collect_g2_testplan_evidence.py \
  --run-dir /tmp/dsce-v2/G2/testplan-codec --source-set codec
python3 scripts/collect_g2_testplan_evidence.py \
  --run-dir /tmp/dsce-v2/G2/testplan-support --source-set support
```
