# G3：Chronon C++ 周期精确模型

日期：2026-12-05
状态：**PASS（声明范围内）**
覆盖：**LIMITED**，不声称未验证格式、旧 seed 语义或 RTL 已覆盖。

> **2026-12-09 后续更新**：下文保留原 G3 证据范围。后续 SIMPLE422 几何、PPM stride
> 与上采样修复后的 11 个 case 已在最终 G5 83 项矩阵全部通过
> （`reports/G5-final-matrix.json`）；legacy 166 未因此自动变为已重跑，原参考
> observer 的越界风险也继续保留。

## 完成范围

本阶段已完成从功能 C、子 C/ABI 和显式契约到真实 Chronon C++ 模型的闭环：

```text
Functional C / 共同契约
→ 15 组显式子 C ABI（含 slice_ctrl）
→ 15 类型、33 实例、114 模块通道、124 实例连接
→ 正向生成 CMake/YAML/C++
→ 真实 YAML 构建运行
→ P0/P1/P2 与独立 case 动态差分
→ 新 C++ 的 chronon FM-Agent 周期规格与反向结构审计
```

不使用 SystemC，不读取旧 `dsce_chronon`/`dsc_chronon_frame` 作为实现来源。

## 动态验证结果

| 项目 | 结果 | 证据范围 |
|---|---|---|
| 整机 smoke | PASS | 6 slice、`out.dsc` 6,276B、PPS 与 reference 完全一致 |
| smoke P1 | PASS | 18,432 条编码 PQR 零差异；6,336 个分量重构采样零差异 |
| 声明功能域矩阵 | **47/47 PASS** | RGB444/YUV444/NATIVE422/NATIVE420，8/10/12/14/16bpc，CBR/VBR 与定向 case |
| 独立生成 case | **16/16 PASS** | 32/64/96 宽、32/64 高、CBR/VBR、BP 开关、flat/ramp/random/checker |
| P1 逐键矩阵 | PASS | 47 域 + 16 生成共 **929,792** 条 PQR 零差异 |
| P2 背压 | **3/3 PASS** | `stall_modulus=3/5/7`，输出与 reference 一致 |
| 帧中 reset | **6/6 PASS** | baseline+optimized 在 1/4、1/2、3/4 周期 abort→重建→重跑，最终 DSC 一致 |
| legacy 冻结输入 | **47 case / 94 run PASS** | 重新编码 `vectors/stage-02` 冻结输入；SIMPLE422 排除 |

所有矩阵项均以真实 `baseline.yaml` 和 `optimized.yaml` 执行；不是同一 YAML 重复计数。

## 子 C ABI 与周期契约

- `subc/slice_ctrl.[ch]` 提供 slice 重置、stage 决策、响应接受、PQR 请求和 chunk 准备；
- C++ `SliceCtrlUnit` 只保留端口、tick、pending 和发送；
- 与冻结的委托前 C++ 控制器做独立差分：core0/core1 共 **253,490** 条 `S/R/P` 事件逐行一致，最终 `out.dsc` 一致；
- 15/15 子 C ABI 已批准，报告：`reports/G3-slice-ctrl-abi.json`；
- 新完整 C++ 的 FM-Agent only-spec 已产生 **113/113** 周期规格和依赖文件，全部通过结构校验，报告：`reports/G3-full-chronon-artifacts.json`；
- FM 生成的 `chronon_model.yaml` 含 15 个 C++ 类型。源码没有手写 `connect()` 调用，因此该导出不声称连接来自 C++；124 条连接由共同契约正向生成，并经 `scripts/g3_full_yaml_audit.py` 对照 C++ 端口核验通过，报告：`reports/G3-yaml-reverse-audit.json`；
- FM only-spec 没有执行 reasoning/bug validation，不能把它写成静态 MATCH 或动态 PASS；动态结论来自上述真实运行。

## 接受的覆盖限制

### SIMPLE422

SIMPLE422 的 10 个基础 case、1 个定向 case 和 22 次 legacy 基础运行标为 LIMITED，不计入通过：

- reference 对 slice 的 `xstart` 使用完整 slice 宽度（`codec_main.c:1726`）；
- 色度平面按半宽分配（`utl.c:188-194`）；
- 非 native 的 `PopulateOrigLine` 按完整宽度读色度（`dsc_codec.c:2250-2270`），导致 `xstart>0` 时越界读取；
- 独立模型使用有界寻址，不复现未定义堆读取。该限制已获接受，不以伪造字节一致来消除。

### legacy 旧 seed 背压与 reset

旧模型的 48 次 seed 背压和 2 次 reset 没有用 `dsce_tb_io` 的旧驱动语义重放。v2 采用已验证的 3 次 stall 背压和 6 次帧中 reset 运行作为替代证据，不声称旧 166 项原样通过。

## 可复现入口

```bash
python3 scripts/generate_frontend.py --refresh --build
python3 scripts/g3_full_matrix.py --cases 58 --exclude simple422 --pqr --refresh
python3 scripts/g3_full_matrix.py --source derived --cases 16 --seed 20261205 --pqr --refresh
python3 scripts/g3_legacy_replay.py --refresh
python3 scripts/g3_p2_backpressure.py
python3 scripts/g3_p2_reset.py
python3 scripts/g3_slice_ctrl_abi.py
python3 scripts/g3_full_yaml_audit.py
python3 scripts/fm_full_chronon.py --resume
python3 scripts/check_chronon_artifacts.py \
  --project /tmp/dsce-v2/G3/fm-full-chronon2/project --all-phases \
  --output reports/G3-full-chronon-artifacts.json
python3 scripts/audit_tokens.py \
  --run-root /tmp/dsce-v2/G3/fm-full-chronon2 \
  --output reports/G3-full-chronon-token-usage.json
```

`fm_full_chronon.py` 固定 `kimi-k3.1-pro[1m]`，并设置 `LITELLM_LOCAL_MODEL_COST_MAP=true`，避免 litellm 启动时联网获取远端 cost map 阻塞流水线。

## Token 审计

完整 C++ FM 运行记录 62 次有 usage 的 kimi 调用，均 exit 0：

- input 2,368,808；output 657,874；cache read 21,134,611；observed total 24,161,293；
- 金额为 `null`，不把 token 汇总换算成账单；
- 两个此前超时/中止的 domain-context 调用仍保留活动记录，因此审计状态为 **LIMITED**，不写成零消耗；
- 详见 `reports/G3-full-chronon-token-usage.json`。

## 后续阶段

G3 的声明范围已完成。G4 的有界 XLS 叶子、G5 的 arch2code RTL/Verilator、G6 综合和 G7 物理设计仍未开始，不能引用本报告作为 RTL 或物理正确性证明。
