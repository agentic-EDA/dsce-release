# LeanSpec 工作流实验报告：以 agentic-EDA/chronon_dsce 为例

**用 Lean 逐个替换编码器里的 RTL 模块，能否同时保持逐拍行为和最终码流一致？** 在 X6-AXI 双核编码器上，左右两列的子流复用、块预测、预测量化重建和历史行存储均已切换到 Lean 编译模型。53 组测试共 55 帧，8,132,534 拍对照未发现差异，两条路径各输出 1,067,382 字节，均与保存的算法参考一致。

实验对象为 [agentic-EDA/chronon_dsce](https://github.com/agentic-EDA/chronon_dsce) 的 [codex/x6-leanspec 分支](https://github.com/agentic-EDA/chronon_dsce/tree/codex/x6-leanspec)，源码固定在 [6d9d471](https://github.com/agentic-EDA/chronon_dsce/tree/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec)。本仓库[三带版连续视频验证](integration.md)使用另一套架构。本文的帧数、拍数和验证结论只适用于 X6-AXI 的 640 × 32 短测。

## 哪些能力经过了验证？

| 问题 | 实验方法 | 结论 |
|---|---|---|
| 同一份规则能否生成 SV 和 C++？ | [Emit.lean](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/Emit.lean) 描述帧信用、启动和门控条件，分别输出 `Credit.sv` 和 `Credit.hpp` | 流控模块通过。尚未验证任意 Lean 程序或整个编码器的双目标生成 |
| SV 如何接入 arch2code？ | 从 [x6.yaml](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/x6.yaml) 生成像素和压缩片段结构体，接入临时顶层 | 完整 RTL 通过 Verilator 编译和仿真。arch2code 生成接口包，Lean 导出器生成流控逻辑 |
| Lean 如何接入 Chronon？ | [lean.sh](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/lean.sh) 将状态转移函数编译成 C，C++ 单元通过 C ABI 每拍调用 | Chronon 实际运行两个单元、两个端口和一条连接。四类切片模块的原始实现已退出该路径的编译清单 |
| 能否验证算法结果？ | 分别比较两条路径和软件 C 模型保存的 DSCF 文件，同时检查握手和内部状态 | 已测码流和轨迹均匹配。两路仍共用部分 RTL 设计，结论限于混合模型和已测输入 |

## 从接口约定到可执行规约

这里的 LeanSpec 指用 Lean 4 编写、可编译执行的周期行为规约。开发者根据设计说明、接口和 RTL 行为，明确复位、采样边沿、状态归属、位宽、背压和提交条件，再写单拍函数。规约参考了原 RTL，可能继承相同的设计错误，因此额外保留算法参考。

以 [Pqr.lean](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/Pqr.lean) 为例，输入握手时锁存描述符和 56 个 17 位操作数。准备拍计算量化级、分量位深、中点和滤波值。接下来每个有效核心沿处理一个样本位置，各分量并行，后一个样本可以使用先前提交的重建值。输出受阻时保持结果包，解除阻塞后允许同拍交付和接收下一组。这些约定决定了哪些中间值必须逐拍检查。

```mermaid
flowchart TD
    Rules[Lean 帧流控表达式] --> SV[Credit.sv]
    Rules --> CPP[Credit.hpp]
    YAML[arch2code YAML] --> Package[x6_package.sv]
    Package --> RTL[Verilator 基线]
    SV --> RTL
    Spec[Lean 周期规约] --> C[Lean C 后端]
    C --> Sim[Chronon C++ 与剩余 RTL]
    CPP --> Sim
    RTL -->|仅回放外部输入| Sim
    RTL --> Diff[按拍比较]
    Sim --> Diff
    RTL --> Bytes[按有效字节比较 DSCF]
    Sim --> Bytes
    Gold[软件 C 模型保存的参考码流] --> Bytes
```

### 每次替换如何验收？

1. **保留可运行的基线。** [prepare.py](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/prepare.py) 在临时目录制作顶层和驱动副本。生成的 SV 流控实际驱动数据通路，原流控并联检查使能、启动和信用计数。原始切片模块保留在基线中。
2. **独立构建 Chronon 路径。** [ssm_boundary.py](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/ssm_boundary.py) 生成删减后的 `native.f` 和仿真端口声明。[rtl.sh](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/rtl.sh) 检查 Verilator 实际依赖，发现被替换的实现文件仍参与编译即失败。独立单元测试仍保留原始 RTL 作对照。
3. **按旧状态采样，按有效沿提交。** [cycle.cpp](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/cycle.cpp) 用新的 Verilator 实例和各列独立的 Lean 状态运行。每条记录前 15 项为外部引脚输入，其余 19 项只供比较。切片的语法和重建样本由本次仿真产生。核心暂停期间保持状态，AXI 输出仍能排空。
4. **同时检查时序和功能。** 比较输入就绪、输出数据、字节使能、帧尾、FIFO 占用和两列内部结果。RTL 驱动还核对重建像素。Chronon 单独收集有效传输字节，按帧对照 `reference/input.dsc`。用例来自[短测归档](https://github.com/agentic-EDA/chronon_dsce/tree/6d9d4715b5651689203b4168d07e7dc6b6756f5e/tb/vectors)，解包时核对清单散列。本轮未重新运行外部 C 模型。
5. **故意制造差异。** [negative.py](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/negative.py) 只改预期记录，分别翻转核心推进、AXI 数据、左列复用数据、右列预测索引、左列 PQR 和右列历史窗口的位。六项均在注入拍检出，验证了比较器的定位能力。

## 哪些模块已经替换？

| 阶段提交 | 替换内容 | 重点检查 |
|---|---|---|
| [b2ba239](https://github.com/agentic-EDA/chronon_dsce/commit/b2ba239) | 帧流控双目标生成，接入 arch2code 和 Chronon | 帧信用、启动、门控和下游背压 |
| [273d69f](https://github.com/agentic-EDA/chronon_dsce/commit/273d69f) | [SSM 子流复用](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/Ssm.lean) | 三路或四路输入、48/64 位输出、环形存储和尾部排空 |
| [751ffae](https://github.com/agentic-EDA/chronon_dsce/commit/751ffae) | [BP 块预测](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/Bp.lean) | 误差累加、并列最小值、写回拍号 |
| [961394d](https://github.com/agentic-EDA/chronon_dsce/commit/961394d) | [PQR 预测量化重建](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/Pqr.lean) | 有符号舍入、饱和、样本反馈和阻塞保持 |
| [6d9d471](https://github.com/agentic-EDA/chronon_dsce/commit/6d9d471) | [Group History 历史行存储](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/History.lean) | 首组预取、窗口滚动、420 奇偶行、预测表读写旁路 |

判断替换范围要看 Chronon 实际链接的实现。尽管控制寄存器、PPS、缓存和组帧已有独立 Lean 规约，整帧混合模型仍使用相关 RTL。当前构建还保留了 `dsce_group_core`、`dsce_group_backend` 和 `dsce_raster_slice`，承担 ICH 搜索、熵编码、码率控制及调度等工作。

## 整帧实验结果

[用例脚本](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/cases.py) 对每种格式组合 8、10、12、14、16 位分量深度和 CBR、VBR 两种码率模式。前 50 组各跑一帧，输出每 128 拍暂停 12 拍。另有三组连续帧和主动停止测试。双帧用例重复同一幅图。顶层参数为 `VTOTAL=77`、`RGB_BITS=0`。

| 格式及场景 | 短测编号 | 帧数 | 对照拍数 | 两列状态记录数 | 每条路径的码流字节数 |
|---|---|---:|---:|---:|---:|
| RGB444 | 0–9 | 10 | 1,406,989 | 326,945 | 205,690 |
| YUV444 | 10–19 | 10 | 1,406,971 | 326,959 | 205,772 |
| Simple422 | 20–29 | 10 | 1,406,977 | 326,969 | 205,650 |
| Native422 | 30–39 | 10 | 1,402,919 | 174,316 | 205,040 |
| Native420 | 40–49 | 10 | 1,401,734 | 174,315 | 162,630 |
| RGB444 连续强反压 | 0 | 2 | 487,274 | 65,379 | 41,224 |
| Native420 连续周期反压 | 41 | 2 | 478,954 | 34,857 | 20,788 |
| YUV444 主动停止 | 13 | 1 | 140,716 | 32,699 | 20,588 |
| **合计** | **53 组** | **55** | **8,132,534** | **1,462,439** | **1,067,382** |

总仿真 8,132,587 拍。每次运行排除第 0 拍首次同步复位沿之前的输出，共扣除 53 拍。[changes.inc](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/changes.inc) 每拍采样两列的 PQR 和 History，首次采样及任一字段变化时保存拍号和完整状态。[compare.py](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/compare.py) 逐条检查两边记录，保持周期不同也会导致失配。记录数不能折算成功能覆盖率。

两帧强反压测试中，输出端阻塞 9,317 拍，32 项输出 FIFO 达到满载，输入端等待 435,235 拍。两帧最终交付 41,224 字节。这组结果说明阻塞解除后能够恢复并正确排空，源端仍需支持反压。

### 为什么保留中间状态对照？

合并 History 后，首帧码流相同，第 1 拍两列的 `ready` 却都不同。仿真门控单元在第一个下降沿才锁存使能，Lean 起初提前执行了一次核心复位。修正后按照实际门控边沿提交状态，继续检查第 1 拍，无需平移轨迹。单独比较最终文件会漏掉这个错误。

### 独立模块压力测试

[SSM 和 BP 测试](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/slice_test.cpp) 运行 100,000 拍，十组均完成排空，包含队列满 24,392 拍、输出保持 11,712 拍和 21,571 次非零预测写入。测试独立驱动 SSM 的就绪输入，补充整机中该输入固定为高的场景。

[PQR 和 History 测试](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/compute_test.cpp) 运行 100,030 拍，接收 23,022 组，输出保持 7,695 拍，同拍交付并接收 22,915 次。历史窗口加载期间有 10,601 拍提交样本，发生 614 次 BP 读写冲突。随机激励未命中同地址旁路，最后 30 拍加入定向测试，命中一次。两组模块测试单独统计，不计入整帧拍数。

## 如何复现和核对？

实验环境为 Linux、Lean 4.29.0、Chronon 0.5.1、arch2code `dcc0b3c` 和 Verilator 5.051 devel。还需 Python、CMake、C++20、TBB。独立 Lean 回归另需 Icarus Verilog 和 vvp。以下命令在临时目录检出实验版本，假设已安装 Chronon 和 arch2code。可用 `A2C_PYTHON` 指定配置好依赖的 Python，否则脚本可能调用 uv 联网安装。

```bash
set -e
work=$(mktemp -d)
git clone --single-branch --branch codex/x6-leanspec \
  https://github.com/agentic-EDA/chronon_dsce.git "$work/chronon_dsce"
cd "$work/chronon_dsce"
git switch --detach 6d9d4715b5651689203b4168d07e7dc6b6756f5e
export A2C_ROOT="$HOME/devdisk/arch2code"
export CHRONON_PREFIX="$HOME/.local"
git -C "$A2C_ROOT" rev-parse --short HEAD
lean --version
python3 -B leanspec/check.py
bash leanspec/framework/run.sh --smoke
bash leanspec/framework/run.sh
```

[完整运行脚本](https://github.com/agentic-EDA/chronon_dsce/blob/6d9d4715b5651689203b4168d07e7dc6b6756f5e/leanspec/framework/run.sh) 首行给出临时结果目录。进入最后一次完整运行的目录，执行以下命令。冒烟测试只有三组，汇总散列不同。

```bash
awk -F, 'NR>1 {f+=$2;t+=$4;c+=$5;b+=$6} END {print NR-1,f,t,c,b}' summary.csv
sha256sum summary.csv
```

预期汇总为 `53 55 8132587 8132534 1067382`。流控基线、替换 SSM 和 BP 后、再替换 PQR 和 History 后三份 `summary.csv` 逐字节相同，SHA-256 为 `c34acdc266b23058d73e76743b8593fb40060f32bbf746a5189fc67c95124efd`。汇总文件记录各用例的帧数、拍数、字节数和码流散列。内部逐拍对照由运行时比较器单独执行，详细轨迹默认只保留最后一组。

下一步可沿用同样的验收顺序替换 Group Backend 和 Group Core。完整软件实现、FHD 连续输入、整机帧中复位和任意输入下的形式等价性仍需独立验证。以上结果也不涉及综合面积、频率或功耗。
