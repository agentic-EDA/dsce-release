# G5：arch2code RTL 与 Verilator

日期：2026-12-06（2026-12-09 更新：最终修复工作树的 83 项矩阵全部通过）
状态：**PASS（同一最终工作树完整执行 83/83 PASS：功能 58/58、背压 24/24、三重复位 1/1；逐通道周期与 payload 零失配；G6 仍为 LIMITED）**
证据范围：RTL 结构生成 PASS；模块级 PASS；单 case 功能（DSC/PPS/reconstruction）PASS；
单 case 逐通道 `S/R + cycle + payload` 与 recon 逐拍 **PASS（零失配）**；Verilator lint **PASS（零警告）**；
最终 83 项矩阵 **83/83 PASS**。首轮完整矩阵的 71 PASS / 12 FAIL 及其诊断证据保留在第 3 节，
不与最终结果拼接计数。机器可读汇总与最终源码散列见 `reports/G5-final-matrix.json`。

## 1. 完成范围

- arch2code 工程由冻结契约生成：15 种类型、33 个实例、124 条实例连接；
  额外 8 个显式 fanout 适配器和按 `ports.yaml` 深度实例化的 1 拍有界 elastic 通道。
  fanout 输出为组合原子广播，不额外插入第二跳。
- 不使用 SystemC：生成入口显式 `A2C_SC_GEN_FILES=`，仓库内无 SystemC 源文件。
- 结构生成记录：`reports/G5-arch2code.json`，其 `scope` 仅为
  `ARCH2CODE_RTL_GENERATION_ONLY`，不是仿真或周期通过。
- 模块级证据：
  - 有界通道深度 1/2/4/16，随机背压 + 帧中 reset：PASS（`reports/G5-modules.json`）；
  - 原子 fanout 独立背压 120/120 事务：PASS（同上）；
  - PQR 模块级差分（子 C oracle + Chronon 归一化事务元组）：
    standard 94/94、native420 6/6：PASS（`reports/G5-pqr-module.json`）。
- 单 case 官方复现（`evidence/workspace-cleanup-2026-12-04/smoke-case`，
  运行目录 `/tmp/dsce-v2/G5/official-lint`，`reports/G5-verilator.json`）：
  - DUT 输出 6,276B `out.dsc` 与 reference SHA-256 相同
    （`d8fc8e256887717d07292a2d4e301e9a68676025816189c978f13ce5de25035b`）；
  - PPS 128B 与 reference 相同；
  - reconstruction 18,432 个样本、6 个 slice 与 `encoder-reconstruction.bin` 完全一致；
  - 逐通道周期比较：271,922 条参考事件、271,922 条 RTL 事件，**0 失配**
    （26 个 `(core, target)` 控制通道的 `S/R + cycle + payload`、PQR 请求与 payload）；
  - reconstruction 逐拍：18,432 条事件，**0 失配**。

## 2. 本轮修复的逐拍偏差

- **mode_commit**：opcode 2 在接收同拍完成组构建与决策，并把同拍接收的 PQR result
  纳入组内误差/残差/curr 更新；`cmd.rdy` 不再因 PQR 端口有数据而停顿。
  取消 9 拍 BUILD 组决策路径。
- **substream_mux**：`ProcessGroupEnc`（全部 SSP、全部 mux word byte、每 SSP 一个 SE）
  在 opcode 4 接收同拍组合执行，并按 Chronon 的 sticky `mux_error` 语义返回
  `pending/postmux/error`；opcode 3 超过参考阈值时同样在接收同拍执行。
  同拍 syntax 输入进入有效 FIFO 视图；失败的 group_end 重试不再关闭 group。
- **line_store**：opcode 2 的 curr→prev commit 在接收同拍完成（141 次写），
  删除 141 拍 `commit_active` FSM；源索引按 `clamp(i, 5, width+4)` 读取，
  并包含同拍 LineWrite 覆盖。此前该 FSM 造成固定 +142 拍偏移。
- **slice_output**：opcode 3 重试响应的 compressed/metadata 计数包含同拍接收的
  chunk/metadata，匹配 Chronon “先 drain 再 handle” 的 tick 顺序。

## 2.1 本轮 lint 清理

- 源码中修复的结构性问题：`UNOPTFLAT`（mode_commit 组合环、direct_leaves predict 变量顺序）、
  `ALWCOMBORDER`、`LATCH`、`VARHIDDEN`、`UNSIGNED`、`BLKSEQ`、`IMPORTSTAR`、`DECLFILENAME`，
  以及死信号/死参数（line_store 旧 FSM 变量、mode_commit 临时索引、未使用 localparam）。
- 生成配置包：`scripts/g5_rtl_config.py` 在包体两侧生成带说明的
  `/* verilator lint_off UNUSEDPARAM */`，反映“包导出全部冻结配置常量”的设计。
- 残余的冻结 ABI 宽度转换、参考模型保留状态和 helper task 的 `MULTIDRIVEN` 站点，
  由 `rtl/arch2code/lint_waivers.vlt` 按“规则 + 文件 + 消息模式”逐条豁免并注明理由；
  新增站点不会落入既有模式，仍会被 lint 报告。
- 官方 `g5_verilator.py` 的 lint/build 命令已加载该 waiver 文件；
  `/tmp/dsce-v2/G5/official-lint/rtl/lint.log` 为 **0 warning / 0 error**。

## 3. 门槛状态

- **Verilator lint：PASS**：官方 lint 日志 0 warning / 0 error。
  残余豁免集中在 `rtl/arch2code/lint_waivers.vlt`（256 条规则/文件/消息模式），
  理由见第 2.1 节；该豁免只覆盖已复核的冻结 ABI 转换与生成 glue，不构成全局
  `-Wno-*` 关闭。
- **最终 83 项矩阵：PASS**（2026-12-09，
  `/home/zys/devdisk/dsce-runs/G5/matrix-83-full/matrix-result.json`，日志
  `/home/zys/devdisk/dsce-runs/G5/matrix-83-full-final.log`）：
  - `status=PASS`、`selected_runs=83`、`passed=83`、`full_83_pass=true`；
  - 功能 **58/58 PASS**、背压 **24/24 PASS**、三重复位 **1/1 PASS**；
  - 83 个 `g5-result.json` 的所有执行阶段和比较项均为 PASS；
  - 汇总通道比较：参考/RTL 各 **20,839,574** 条事件，**0 失配、0 缺失、0 多余**；
  - 汇总 reconstruction 逐拍比较：参考/RTL 各 **1,406,976** 条事件，
    **0 失配、0 缺失、0 多余**；
  - 本轮在最终修复完成后启动，执行期间未再修改功能修复与比较器源码；不是把首轮
    71 项与后续 12 项拼接成 83 项。base commit 为 `31dc9e8`，最终未提交工作树的
    逐文件 SHA-256 见 `reports/G5-final-matrix.json`。
- **旧矩阵保持历史记录**：`/home/zys/devdisk/dsce-runs/G5/matrix-83` 的
  25 PASS / 58 FAIL 已被后续修复取代；首轮完整矩阵的 71 PASS / 12 FAIL
  记录于提交 `31dc9e8` 和 `/home/zys/devdisk/dsce-runs/G5/matrix-83-full.log`。

### 3.1 首轮 12 项 FAIL 的诊断（历史证据）

首轮完整矩阵为功能 46/58、背压 24/24、三重复位 1/1；12 项 FAIL 是
11 项 SIMPLE422（10 基础 + `directed-residual_simple422_10bpc_vbr`）和
`directed-edge_native420_10bpc_cbr`。这些失败不是全部归咎于 C Model：

- **SIMPLE422 参考观测风险**：`PopulateOrigLine` 曾按全宽下标读取半宽 chroma
  平面；首轮观测中还记录到 15360 个键各有两条冲突观测以及 7 个 slice（图像为
  6 个）。该历史异常不作为“天然正确”的依据，也不因最终 PASS 而删除。
- **v2 内部色度语义不一致**：参考有效算法为 `U[xstart+h]`，其中
  `U=simple422to444(F)`；首轮 Chronon 直接使用 `F[xstart+h]`，RTL 则使用
  `C444[2*(xstart+h)]`（未滤波二次抽取）。首轮 9216 个色度键中有 3787 处
  Chronon↔RTL 原始值不同，亮度无差异。这是 v2 可修复的不一致，不是参考单方面责任。
- **奇数宽度定向几何**：参考在 `populate_pps` 前把 4:2:2 宽度裁为偶数，native420
  还要求偶数高度；首轮 PPS 出现宽度 97 vs 96。修正几何后又发现 Chronon 的
  `FrameInputUnit` 用裁剪坐标却按原始线性位置读 PPM，导致第 1 行起错位；源行 stride
  也必须修复。
- **native420 底部 partial slice**：首轮仅 reconstruction 比较 FAIL；PPS、DSC、
  通道、recon 逐拍和 PQR duplicate 检查均 PASS。图像为 50 行、slice height 32，
  第二行 slice 覆盖 y=32..63，RTL dump 含 2100 个 y≥50 的底部填充样本；
  范围内 7500 个样本与参考完全一致。这是 dump/比较边界口径，不是范围内重建值错误。

### 3.2 最终修复与针对性证据

- `chronon/full/include/full_common.hpp` 与 `rtl/arch2code/user/dsce_frame_tb.cpp`
  统一参考规定的有效几何裁剪；`chronon/full/include/core_units.hpp` 按原始 PPM 的
  `y * width + x` stride 读取，避免裁剪后的行错位。
- Chronon 的 YUV/RGB 两条 SIMPLE422 输入路径均补齐
  `yuv_444_422 → convertbits → simple422to444 → PopulateOrigLine`；
  `rtl/arch2code/user/pixel_frontend_impl.svh` 使用相同的全宽上采样结果，只有
  native422 的 chroma 保持半宽。
- 11 项 SIMPLE422 在最终矩阵中全部 PASS，包括 PPS、DSC、reconstruction、
  `channel_trace` 和 `recon_cycle`。例如 `base-simple422-8bpc-cbr` 的
  272154 条通道事件和 18432 条 recon 逐拍事件均零失配。
- `verif/reconstruction.py` 只把 `0<=x<plane_width`、`y>=plane_height` 且 value
  合法的底部填充样本计数后排除；横向越界、负坐标、非法值、重复、缺失或范围内
  值失配仍为 FAIL。最终只有 2 个定向用例触发该规则：
  `directed-edge_native420_10bpc_cbr` 2100 个、
  `directed-residual_simple422_10bpc_vbr` 4032 个，共 6132 个，全部保留计数。
- 新增底部填充和横向越界两个负/正边界单元测试；最终
  `python3 -m unittest discover -s tests -v` 为 **75/75 PASS**。
- 三重复位在最终矩阵中使用 1,404,176 / 2,808,352 / 4,212,528 拍三个复位点，
  完整运行 PASS；早期“递归混入中止 attempt”的比较器问题修复仍保留，不与本轮
  SIMPLE422 修复混淆。

## 4. 复现入口

```bash
python3 scripts/g5_arch2code.py --refresh
python3 scripts/g5_modules.py --refresh
python3 scripts/g5_pqr_module.py --refresh
python3 scripts/g5_verilator.py \
  --case evidence/workspace-cleanup-2026-12-04/smoke-case \
  --run-dir /tmp/dsce-v2/G5/official-lint --refresh
python3 scripts/g5_compare.py \
  --reference /tmp/dsce-v2/G5/official-lint/chronon/case-output \
  --candidate /tmp/dsce-v2/G5/official-lint/rtl/output
# 最终完整矩阵（83 项；逐用例刷新，保持同一最终工作树）：
RUN_ROOT=/home/zys/devdisk/dsce-runs python3 scripts/g5_matrix.py \
  --run-dir $RUN_ROOT/G5/matrix-83-full --refresh-runs --execute
# 首轮历史日志：$RUN_ROOT/G5/matrix-83-full.log
# 最终日志与结果：$RUN_ROOT/G5/matrix-83-full-final.log、
#                 $RUN_ROOT/G5/matrix-83-full/matrix-result.json
```

## 5. 限制与未覆盖

- 最终 83 项矩阵已完整真实执行：**83/83 PASS**，`full_83_pass=true`；这满足当前
  58 功能 + 24 背压 + 1 三重复位的 G5 门槛。首轮 71/12 和更早 25/58 仅作历史，
  不参与最终计数。
- SIMPLE422 首轮参考 observer 的越界/冲突观测风险仍作为历史限制保留。最终 11 项
  在固定矩阵输入和当前工具链下通过，不据此声称原始 C observer 对任意输入无 UB，
  也不把 legacy 166 项未重跑的部分写成已完成。
- 底部填充比较只覆盖第 3.2 节的窄化规则，全部 6132 个被排除样本均有计数；
  横向越界和其他非法/失配样本仍是硬失败。
- **1920×1080 等大图仍为 NOT_RUN**；83/83 不等于大图、任意几何或所有环境语义已覆盖。
- G6 关键模块前端（`reports/G6-synth-sta.md`）保持 **LIMITED**，G7 保持
  **NOT_RUN**；G5 = PASS 不是综合、Pre-CTS、布线或物理签核结论。
