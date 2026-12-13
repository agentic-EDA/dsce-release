# G3 整机矩阵与格式覆盖

日期：2026-12-05
状态：**LIMITED**（整机 smoke 与大部分格式字节级一致；SIMPLE422 受限，reset 未实现，RTL 未开始）

> **2026-12-09 后续更新**：下文保留 2026-12-05 的 G3 历史快照。SIMPLE422 的
> 参考 observer 风险与当时排除项不改写；后续修复后的 11 个 SIMPLE422 case 已在
> 最终 G5 83 项矩阵全部通过（`reports/G5-final-matrix.json`）。这不等于重跑了
> legacy 166，也不改变本快照当时的覆盖边界。

## 方法

独立生成 case，reference split 与完整 Chronon 模型使用同一输入：

- 每个 case 运行 reference `DSC_Encode` 生成 `input.dsc`；
- 完整模型使用同一 `case.cfg`/`input.ppm`，分别以生成的 `baseline.yaml` 与 `optimized.yaml` 运行；
- 两个变体都必须与 reference 的 `input.dsc` 逐字节一致，且 PPS 一致；
- case 来自 `contract/functional-domain.json` 的 58 项功能域（5 格式 × 5 位深 × CBR/VBR + 8 定向），以及 `contract/input-domain.json` 的独立生成器。

## 结果

| 矩阵 | 通过 | 总计 | 说明 |
|---|---:|---:|---|
| 功能域（不含 SIMPLE422） | 47 | 47 | RGB444/YUV444/NATIVE422/NATIVE420 × 8/10/12/14/16bpc × CBR/VBR，加 7 个定向 case |
| 独立生成 RGB444 | 16 | 16 | 32/64/96 宽、32/64 高、CBR/VBR、BP 开关、flat/ramp/random/checker |
| P1 逐键 PQR（功能域） | 47 | 47 | 776,192 条编码 PQR 事务的 qp/残差/重建/原始样本逐键零差异 |
| P1 逐键 PQR（独立生成） | 16 | 16 | 153,600 条编码 PQR 事务逐键零差异 |
| P2 背压 | 3 | 3 | frame_output stall_modulus = 3/5/7，输出仍与 reference 字节一致 |
| P2 帧中 reset | 6 | 6 | baseline+optimized 在 1/4、1/2、3/4 周期 abort→重建→重跑，最终 DSC 与 reference 字节一致 |
| 整机 smoke | 1 | 1 | 6 slice、`out.dsc`、PPS、18,432 条 PQR、6,336 个分量重构采样零差异 |
| legacy 冻结输入重放 | 47 | 47 | `vectors/stage-02` 的 47 个非 SIMPLE422 case 重新编码并与 reference 比较（94/116 legacy runs） |

所有通过项均在 **baseline 和 optimized 两套 YAML** 下验证。

## SIMPLE422：LIMITED（reference 越界）

功能域的 10 个 SIMPLE422 case 与 `directed-residual_simple422` 标为 `LIMITED`，不计入通过：

- reference 对 SIMPLE422 不做水平方向的 slice 偏移（`codec_main.c:1726`：`xstart = xs * slice_width`）；
- 但色度平面按 4:2:2 分配为 `(w+1)/2` 宽（`utl.c:188-194`）；
- `PopulateOrigLine` 在非 native 分支按完整宽度读取色度（`dsc_codec.c:2250-2270`），因此 `xstart>0` 的 slice 会读取半宽色度行之外的内存；
- 该行为在 reference 内是未定义的堆读取。独立模型使用有界寻址，不能在不复现越界读取的前提下逐字节一致。

因此 SIMPLE422 只记录格式受限，不声称 G3 覆盖该格式。其余格式、位深和 VBR 均已字节级验证。

## 本轮修复（与矩阵相关）

- VBR：`RcPadEvent` 不再被通用 retry 吞掉；RC 事件经 opcode 4 投递给控制器（不再被 QpBroadcast 本地消费）；
- VBR 数据长度按每行 chunk 尺寸之和，末块按 `postMuxNumBits/8` 取整；
- YUV 输入补齐 reference 的 `rgb2yuv → yuv_444_422 → yuv_422_420 → convertbits` 链；
- 16bpc：熵单元接收完整组 PQR 结果，避免各 SSP 仅凭本单元残差计算出不同的组级状态；
- 奇数 slice 数：控制器在没有对应 slice 时直接完成，不再编码幻影 slice；
- 整帧 smoke 的 ICH/平坦度/块预测/子流复用修复见 `reports/G3-output-protocol.md`。

## slice_ctrl 子 C ABI

`subc/slice_ctrl.[ch]` 实现控制器的 slice 重置、stage 决策、响应接受、PQR 请求和 chunk 准备；
C++ `SliceCtrlUnit` 只保留端口、tick 和 pending 发送。ABI 差分使用冻结的委托前控制器
（`tests/abi/slice_ctrl_unit_legacy.hpp`，来自 git `dc895de`）编译运行同一 smoke case：

- core0/core1 各 126,924/126,566 条 `S/R/P` 事件逐行一致；
- 两模型 `out.dsc` 字节一致；
- 生成器已将该子 C 纳入 `subc_enabled_sources`，不再手工链接。

报告：`reports/G3-slice-ctrl-abi.json`。

## 完整 YAML 反向审计

从 C++ 类型声明（15 类型、端口、参数）与生成 YAML 逐项核对：33 实例、124 条连接、15/15 类型全部一致；
`.cmd/.resp` 由 `COMMAND_MEMBERS` 宏提供，审计中显式展开。报告：`reports/G3-yaml-reverse-audit.json`。
该审计为结构一致性，不是动态正确性；运行正确性由前述矩阵与 PQR 差分证明。

## 未完成

- legacy 矩阵已重放 94/116 次基础运行（47 个非 SIMPLE422 case，baseline+optimized）；剩余 22 次 SIMPLE422 运行因 reference 越界读取排除；
- legacy 的 48 次 seed 背压和 2 次 reset 未使用旧模型语义重放；v2 以 3 个 stall_modulus 背压和 6 个帧中 reset 运行替代，因此不能声明旧 166 全数通过；
- P2 reset 采用“中断尝试并以同一 YAML 重建、重跑”的语义；旧模型的 seed 背压模式与 reset 实现未复用；
- P1 已在 47 个域 case 与 16 个独立生成 case 上逐键比较，共 929,792 条编码 PQR 零差异；
- `slice_ctrl` 子 C ABI 已批准并完成独立差分，15/15 子 C ABI 门槛已满足；
- 完整 YAML 反向审计已通过；新的完整 C++ 的 FM-Agent 周期规格正在生成，RTL 未开始。

## 证据

原始运行目录（不提交）：`/tmp/dsce-v2/G3/full-matrix4`、`derived-matrix2`、`p2-bp`、`smoke-final`。
