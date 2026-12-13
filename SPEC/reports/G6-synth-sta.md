# G6：综合与 OpenSTA

日期：2026-12-13
状态：**FAIL（PQR 模块 setup/DRV 已关闭；PARTIAL_TOP Stage A 契约修复后
WNS -7.30 ns 仍未收敛；slice_ctrl 物理映射已完成但 Stage B 集成证据未闭环；
其余三类黑盒未解除；FULL_TOP 综合/STA 仍为 NOT_RUN；G7 仍为 NOT_RUN）**

## 0. 当前统一约束与闭环证据（2026-12-11）

本节是当前结论。第 1～5 节保留 2026-12-07 的历史实现与优化过程，其中的旧 WNS、
旧负载和“约束未入库”等描述不再代表当前工作树。

### 0.1 唯一约束、PVT 与运行器

- 唯一 SDC：`synth/constraints/g6_10ns.sdc`。周期 10 ns、输入/输出 delay 各 2 ns、
  输出负载 20 fF、`rst_n` 继续作为同步输入受约束；没有 false path 或 multicycle。
- ABC 与 STA 统一为 `-D 10000`、`BUF_X1`、20 fF，配置真源为
  `synth/g6_targets.yaml`；Nangate typical 实测为 1.1 V/25 °C、1 fF。
- 综合入口 `scripts/g6_synth.py`，STA 模板 `synth/sta/g6_sta.tcl`，报告门槛
  `scripts/g6_report.py`。所有基线包含 setup/hold WNS/TNS、完整路径、reg-to-reg、
  输入/输出路径、min-period、设计规则、cell usage、面积、源/工具/库/网表散列。
- 映射后检查前加载全部 Liberty，避免把未知 `DFF_X1.Q`/宏输出误报为无驱动；
  `simplemap` 后再次 ABC，清除 coarse `$mux`，最终 `select -assert-none t:$*`
  和 `check -assert` 均通过。
- 缺报告/指标、无 reg-to-reg 路径、单位或时钟不符、未约束端点、输入/输出 delay 缺失
  都会阻止 PASS；功能状态与 PVT/宏模型状态独立记录。
- **160 项 Python 单元测试通过**（2026-12-13，含 G5 子集过滤与 G6 缓存等价复用）。
  PQR 原始 G5 历史最终矩阵为 83/83；含 `slice_ctrl.status` 契约修复的当前源码
  完整 83 项矩阵已于 2026-12-13 在 lab 重跑通过（83/83 PASS，运行目录
  `lab:~/dsce-runs/G5/matrix-83-m6-status`，seed 20261201）。矩阵运行期间 lab
  工作树因 `receive.denyCurrentBranch=updateInstead` 随推送前移，但用
  `git diff f373a71 4fe84e2 -- rtl chronon subc verif contract functional_c xls`
  核对为**空**：所有 G5 功能输入在矩阵全程逐字节未变；`g5_verilator.py`
  未改，只有 `g5_matrix.py` 的 CLI 过滤变化且矩阵循环在 f373a71 已加载。
  因此不需要逐 run 散列审计。后续候选默认只跑 8 项回归子集，最终合入前
  再跑一次全量。

### 0.2 同一版运行器的未修改 RTL 基线

目录：`/home/zys/devdisk/dsce-runs/G6/closure/base/`。三项使用相同
`g6_synth.py`/`g6_report.py` 和配置包散列，均为 ideal-wire/post-synthesis STA，
不是 Pre-CTS、布线后 STA 或 signoff。

| 模块 | flow | timing | setup WNS/TNS (ns) | hold WNS/TNS (ns) | min-period (ns) | 面积 (µm²) | DRV |
|---|---|---|---|---|---|---|---|
| PQR FF | PASS | FAIL | -0.81 / -25.54 | +0.09 / 0.00 | 10.81 | 234,334 | 2 |
| PQR RAM（旧 1.0 V 宏） | PASS | FAIL | -0.72 / -22.58 | +0.06 / 0.00 | 10.72 | 160,954 | 2 |
| mode_commit | PASS | FAIL | -4.22 / -432.71 | +0.09 / 0.00 | 3.19 | 535,785 | 1 |

三项均无缺失报告、无 OpenSTA warning、无未约束端点，均有 20 条 reg-to-reg
报告路径。PQR RAM 恰好一个 2048×8 宏。功能状态在这些 STA 结果中仍为 `NOT_RUN`，
不能由综合反推功能正确。

### 0.3 PQR A2a 与 slice-valid 定向修复

- 基线最差路径由带 `src` 属性的网表映射为 `active_request.hpos[14] →
  normal_recon_value[3]`，经过 `dsce_sample_predict_direct`，不是 valid 数组；
  因而没有执行 A1 valid/epoch/tag 重写。
- A2a 仅共享 `hpos % 3`，并用有符号区间 -2…2 等价替代 `/3 == 0`。G4
  `sample_predict` 5,240 向量 PASS；修改前后 32/32 输出位经 Yosys SAT 全部证明等价。
  PQR standard 94/94 + native420 6/6 PASS。
- A2a 的 PQR FF WNS/TNS 改善为 **-0.22/-6.91 ns**；同旧宏 RAM 为
  **-0.13/-4.13 ns**。两者仍未收敛，未把改善写成时序 PASS。
- 新增 `scripts/g6_pqr_ram_semantics.py` 后，定向测试发现新 slice 首个 vpos=1
  请求可能读取上一 slice 的旧 valid。现有 C++/RTL 驱动动态复现：Chronon PASS、
  RTL FAIL（`closure/probe-pqr-slice-valid/`）。修复是在请求接受时给
  `pred_rvalid` 增加同 slice 条件，不新增寄存器、不改变同 slice 同拍旧值语义。
- 修复后 10 项同址/清除事务、4 次同拍写入、slice 后写覆盖及 reset 清除均 PASS；
  原失败场景的 C++/RTL 三条事务共同字段一致。94/94 + 6/6 再次 PASS，G5 单 case
  56 通道 271,922 对事件零失配，DSC/recon/PPS PASS。
- 当前 PQR FF（A2a + valid 修复）WNS/TNS 为 **-0.29/-8.82 ns**；valid 修复相对
  A2a 的时序成本单独保留。FULL 83 项将在最终代码上重跑，不拼接历史结果。
- A2b byte 分解模 3 的首轮写法被 SAT 找到符号反例；修正版在全部 32 位输入上证明等价，
  并通过 5,240 个 G4 向量、PQR 94/94 + 6/6 和 G5 单 case 271,922 对通道事件。
  但 FF 仅改善到 **-0.24/-7.06 ns**，RAM 反而由 **-0.21/-5.71** 变为
  **-0.25/-7.53 ns**，且仍有 DRV，因此候选 `NOT_ACCEPTED`，主 RTL 已回退。
  反例、修正版证明、两次 STA 和功能证据均在 `closure/candidates/pqr-mod3-bytes/`。
- **B2 并行量化/34 位精确重构候选已接受**：仅修改 `pqr_impl.svh` 的 normal
  quantize+reconstruct 组合锥，并行计算 `e/e±offset`，以移位余数非零代替 32 位取负，
  再用严格 34 位有符号上界完成重构与饱和。寄存器、FSM、握手、宏数量和约束均不变；
  `direct_leaves.sv` 未改。组合锥全输入 SAT、完整 PQR 24,467/24,467 个 `$equiv`
  时序归纳证明均 PASS。补丁与结果在 `closure/candidates/pqr-next-agent/`，主树源散列
  已核对一致。
- 当前主树重跑 G4 为 12/12 PASS，PQR 为 94/94 + 6/6 PASS；与 mode_commit 改动组合后的
  G5 base 也通过 56 通道 271,922 对事件和 18,432 对 reconstruction 逐拍事件。完整 83 项
  仍需在同一最终代码上执行，不能把上述单 case 写成矩阵通过。

| PQR B2 版本 | setup WNS/TNS (ns) | hold WNS/TNS (ns) | min-period (ns) | 面积 (µm²) | DRV | timing |
|---|---|---|---|---|---|---|---|
| RAM 原始映射 | +0.44 / 0.00 | +0.06 / 0.00 | 9.56 | 160,655 | 5 | FAIL（DRV） |
| RAM 通用 DRV sizing | +0.44 / 0.00 | +0.06 / 0.00 | 9.56 | 160,663 | **0** | **LIMITED**（宏解析模型） |
| FF 原始映射 | +0.56 / 0.00 | +0.09 / 0.00 | 9.44 | 237,213 | 9 | FAIL（DRV） |
| FF 通用 DRV sizing | +0.56 / 0.00 | +0.09 / 0.00 | 9.44 | 237,241 | **0** | **PASS**（功能/门级另列） |

  RAM/FF 分别对 4/8 个实例做同功能驱动强度替换；`scripts/g6_drv_resize.py`
  复现的精确 JSON 结构差异与每种替换的局部 SAT 均 PASS，未约束端点为 0。
  RAM 的 `LIMITED` 仅来自 2048 深宏的 analytical delay，不是负 slack 或 DRV；
  PQR 模块时序收敛不等于 FULL_TOP 或 mapped-netlist 功能通过。

### 0.4 1.1 V OpenRAM 宏与碰撞验证

- 新输出目录：`G6/openram/runs/out_2048x8_1rw1r_w8_v1p1_specified/`。
  旧 1.0 V 输出和两次 corner 配置失败均保留，没有覆盖或手改 voltage 字段。
- 首轮即使 `supply_voltages=[1.1]` 仍得到 1.0 V：OpenRAM 默认强制使用技术库
  nominal corner。`only_use_config_corners` 又触发 v1.2.50 的未定义 `nom_corner`
  缺陷；最终使用 `use_specified_corners=[("TT",1.1,25)]` 成功。
- `scripts/g6_liberty_audit.py` 直接读取实际 Liberty：TT/1.1 V/25 °C、1 pF、
  18 条 timing arcs；DRC XML `items=0`，LVS `CONGRATULATIONS! Netlists match`。
  2048 深 Liberty 仍为 analytical delay，故 `model_status=LIMITED_MACRO_CHARACTERIZATION`，
  不是 SPICE/signoff 证据。
- 当前适配器恰好实例化一个 1.1 V 宏。PQR RAM（A2a + valid 修复 + 新宏）WNS/TNS
  为 **-0.21/-5.71 ns**，面积 160,834 µm²，DRV 2；这个 A/B 同时含 valid 修复与宏变化，
  不把全部差异归因于电压。
- `scripts/g6_sram_macro.py` 的宏模型定向仿真 PASS：同址写 0x34/读得到旧值 0x12，
  下一笔读得到 0x34，collision warning 恰好一次。范围仅为 `MACRO_MODEL_LEVEL`；
  真实 silicon 碰撞行为和 SPICE 时序仍为 NOT_RUN/LIMITED。
- 与 Liberty 同版本的完整 Nangate 行为级单元模型尚未取得，标准单元 mapped-netlist
  功能回环仍为 NOT_RUN；不以少量自写 cell 模型替代。

### 0.5 被拒绝的 repair 与 mode_commit 后续

- `repair_design` 的 PQR FF 探针 resized 1 个实例，DRV 从 2 降为 1，但 WNS 仍
  -0.29 ns，并新增 15 个未约束输出端点，故候选拒绝，证据在
  `closure/candidates/pqr-repair/ff/`。
- OpenROAD `replace_cell` 的同类定点 sizing 也新增 15 个未约束端点，候选拒绝。
  改用 Yosys 内部等价 techmap 后，四点候选未新增未约束端点，setup 改善为
  **-0.27/-8.14 ns**，但仍有 max-capacitance 违例。STA 模板随后增加 `-violators`，
  防止把每类最差一项误当作全部违例。最终十点候选（6×NOR4、2×OR4、1×XOR2、
  1×DFF）保持 setup **-0.27/-8.14 ns**，全量 DRV=0、未约束端点=0，仍未时序收敛。
- 十点候选的 137,144 单元 Yosys JSON 精确差异检查确认只有 10 个命名实例改变类型，
  所有端口、连接和网表别名不变；四种替换单元的局部 SAT 均证明等价，其中 DFF
  检查显式假设相同零初态（`pqr-sizing-yosys-3/ff/structural_equiv.json`）。这是该
  sizing 变换的等价证据，不替代后续完整 mapped-netlist 功能回环。整网表
  `equiv_make` 因名称匹配阶段约 6.7 GB 内存而停止，失败日志保留，未作为通过证据。
- `repair_timing` 在当前 OpenROAD 版本要求线电阻；没有引入虚构的非零 RC，
  相关失败日志也保留。
- mode_commit 当前最差是输入到输出组合路径；未用 reg-to-reg 3.19 ns 宣称其已收敛。
  balanced 候选（`mc_eff_curr` 平衡优先树 + ICH/override 直算）的 standalone 综合/STA 已实际执行
  （`/tmp/dsce-v2/G6/mode-commit-balanced-candidate/synth/result.json`，候选源码与当前
  `mode_commit_impl.svh` SHA-256 一致）：setup **-4.11/-383.95 ns**、hold +0.09/0.00 ns、
  min-period 3.10 ns、面积 540,208 µm²、**DRV 62**，最差路径仍为
  `pqr_result_data[0] → resp_data[1]` 的输入到输出组合路径，结论仍为 FAIL。
  七条真实 elastic 通道边界下：未修改基线 -0.84/-86.74 ns，first-left 候选 -0.70/-60.11 ns，
  balanced 候选的 elastic STA 仍为 NOT_RUN。
  新独立 P2 已动态确认两类功能/周期缺陷：w10 尾组 MPP 的 RTL/sub-C write_count 为
  9/6 并多 3 次越界写（native422 为 12/4），以及 opcode 3 pending response 在 drain
  必须先修功能，再开始时序 A/B。未修改基线另确认 `pqr_buffer_12_entry_credit`：
  RTL 的 12 项结果存储与 Chronon 2 深入口/内部队列在堆积时有 1 拍信用差；相关场景
  保持 LIMITED。native422 固定 HRESET 73 与 delay=1 在途输出相撞也保留原始证据，
  不把该 TB 复位边界当成新的算法缺陷。
- FULL_TOP 综合/STA、G7/CTS/布线/SPEF 均未运行；本报告不允许以模块结果替代。

### 0.6 当前 flat FULL_TOP oracle 与 PARTIAL_TOP 前端

- `scripts/g6_flat_oracle.py` 使用当前冻结 package、配置和全部当前 flat RTL，删除了旧
  实验内嵌 package 及替代 `pixel_frontend_reference`。固定小 case 实际 PASS：18,432
  像素、6,276 B DSC、完成事件零下标 5,617,437；这只证明当前 flat RTL 单 case，
  不替代 83 项矩阵或 mapped-netlist 功能。
- `scripts/g6_map_hierarchy.py` 以 `read_slang --no-proc --keep-hierarchy` 和
  `--blackboxed-module` 生成真实层次 RTLIL。`closure/partial-top/frontend-v1/` 实际
  3.03 s、峰值 557.72 MiB；审计为 33 算法实例 + 8 fanout + 124 delay + 14 PQR
  direct leaves = **179 个层次实例**，8 个指定黑盒均为真黑盒且无内部 cell/process。
- 176 个 RTLIL 模块由 171 个非黑盒实例特化模块、4 个共享黑盒类型和顶层构成；
  不把旧 180 模块数硬编码为当前断言。输入 flat 树与上述 oracle 逐文件 SHA-256 一致。
- 两个 `slice_ctrl.status` 在契约中列为外部输出，但生成 RTL 没有对应端口；该
  `CONTRACT_GAP` 已写入 `synth/partial_top.yaml` 和运行结果。PARTIAL_TOP 当前仅
  前端/拆分完成，mapped worker、合并、STA 均未完成，任何正 WNS 也只能 LIMITED。

### 0.7 mode_commit 模块级 P2 闭合与残余时序（2026-12-12）

- **比较口径修正**：此前 28 个 LIMITED 场景的根因是 RTL TB 使用裸引脚，而 Chronon 参考
  侧带真实 elastic 通道（resp=2、line_write=4、left_recon=2、commit=4、recon=16），
  并非 12 项 PQR credit 本身。现 RTL TB 实例化与 `dsce_dsce_frame` 完全相同的通道模块，
  XFER 按 `(DUT 引脚周期, 通道)` 规范化比较，所有场景改为 `cycle_exact`，不再保留
  `backpressure_boundary` 容忍级。
- **Chronon `ModeCommitUnit` 对齐 RTL 引脚契约**：`results_` 增加 12 项 credit 上限
  （对应 RTL `mc_result_count < 12`）；已挂起 response 在 commit 输出 drain 期间
  每拍重试（对应 RTL `mc_response_pending`）。改动后用当前源码重跑：
  G3 47/47 功能域 + 16/16 独立生成 PQR 矩阵、P2 背压 3/3、帧中复位 6/6、
  G5 单 case 56 通道 271,922 对事件零失配、106 项单元测试，全部 PASS。
- **模块级 P2 结果**：4 个配置（YCbCr444 内部宽 10/11/12、native422 宽 20）× 15 场景
  = 60/60 `cycle_exact` PASS，0 LIMITED、0 FAIL；`pqr_buffer_12_entry_credit`
  在两侧均为 12 项 credit 下 `MATCHED`（如 w10：两侧均 9 个 stall 周期、36–44 满窗口、
  45 释放）。证据：`/home/zys/devdisk/dsce-runs/G6/mode-commit-rs/result.json`。
- **RTL 时序改写（等价证明后合入）**：
  `mc_residual_size` 改为并行温度计编码（18 级串行区间链 → 17 路并行比较 + OR 编码），
  全 32 位输入 SAT 证明等价（`synth/tests/mode_commit_residual_size_equiv.ys`）；
  `mc_dec_write_count` 改为闭式计数（宽度样本数 × 中点单元数，ICH 为
  3×NUM_COMPONENTS），6 组 unit/component/slice-width 参数全输入 SAT 证明等价
  （`synth/tests/mode_commit_write_count_equiv.ys`），并删除从未被读取的
  `mc_dec_writes` 数组。两处改动经整模块 RTLIL `equiv_make` + `equiv_simple` +
  `equiv_induct` 证明：17,659/17,659 个 `$equiv` 单元全部 proven、0 unproven
  （`/home/zys/devdisk/dsce-runs/G6/mode-commit-rs-equiv/equiv.log`）。
- **当前 standalone STA**（同版运行器、10 ns/2 ns/20 fF）：
  setup **-4.09/-398.28 ns**、hold +0.09/0.00 ns、min-period 3.19 ns、
  面积 536,985 µm²、DRV 49，最差仍是输入到输出组合路径，时序仍 FAIL。
  证据：`/home/zys/devdisk/dsce-runs/G6/mode-commit-rs-synth/result.json`。
  elastic 七通道边界 STA（同一 netlist，七条真实通道）为
  **-0.48/-39.38 ns**、hold +0.09/0.00、min-period 10.48 ns、面积 567,378 µm²、
  DRV 29；对比未修改基线 -0.84/-86.74、上一 balanced 候选 -0.52/-40.07，
  有改善但仍未收敛。证据：`/home/zys/devdisk/dsce-runs/G6/mode-commit-rs-boundary/result.json`。
  后续长任务（FULL 83 矩阵、FULL_TOP 综合/STA、大内存 elaborate）迁移到 lab 主机执行。

### 0.8 长任务执行主机迁移（2026-12-12）

- 本机 `/home/zys/devdisk` 为 49 GB loop 分区且长期接近写满，大内存任务已多次 OOM；
  自本日起，综合/STA、PARTIAL_TOP 映射与 G5 全矩阵等长任务迁移到 lab 主机
  （32 核 / 62 GB / 343 GB 可用盘）执行，本机只负责编辑、提交与证据汇总。
- lab 工具链并非预装：通过 rsync/tar 同步 oss-cad-suite（yosys 0.68+118、
  Verilator 5.051）、OpenROAD 26Q2-1164（含 Nangate45 平台与私有 glibc 2.43
  运行库，因 lab 系统 glibc 2.35 不满足）、Chronon 头文件/库、arch2code、
  chronon-fm generator 与参考模型输入（`reproduction_inputs/reference_model`，
  888 KB）。lab 无 sudo，g++ 11 不支持 `std::atomic<std::shared_ptr>`，
  用 `apt-get download` + `dpkg -x` 安装 g++-12.3 于 `~/.local/opt/gcc12`。
- Chronon 静态库原先由本机 GCC 14/glibc 2.43 构建，在 lab 上链接报
  `__isoc23_*`/`_M_replace_cold` 未定义；已在 lab 用 g++-12 从
  `~/.local/opt/eda-tools/chronon` 源码 + CPM 缓存离线重建并安装。
- **一致性验证**：同一配置包下，lab 上 `g6_synth.py --target mode_commit`
  得到与本地完全相同的指标：setup **-4.09/-398.28 ns**、hold +0.09/0.00、
  min-period 3.19 ns、面积 536,985 µm²、DRV 49。
  证据：`~/dsce-runs/G6/mode-commit-smoke/result.json`（lab）。
- lab 上的 G5 83 项矩阵已完成（83/83 PASS，见 0.8 后更新与 `status.json`）；
  PARTIAL_TOP workers/merge/STA 结果单独记录，未完成前不改变 G6 结论。

### 0.9 mode_commit ABC 目标扫描与 PARTIAL_TOP 运行器加固（2026-12-12）

- **ABC 目标扫描（同一 RTL，10 ns / 2 ns I/O / 20 fF）**：原统一流程 ABC `-D 10000`
  自报延迟 10019.17 ps，而 OpenSTA 实测 elastic 边界为 -0.48/-39.38 ns，说明 ABC
  线负载模型（`WireLoad = none`）比 OpenSTA 乐观约 0.42 ns。为此 `g6_synth.py`
  新增 `--abc-delay-ps` 覆盖参数，在不变更 RTL 的前提下收紧 ABC 目标：
  - `-D 9300`（本机复现核对）：standalone setup **-3.85/-307.32 ns**、DRV 47；
    elastic 七通道边界 setup **-0.25/-11.19 ns**、hold +0.09/0.00、
    min-period 10.25 ns、面积 568,367 µm²、DRV 27（未通过，仍为 FAIL）。
  - `-D 8800`（lab 执行，`~/dsce-runs/G6/mode-commit-d8800{,-boundary}/result.json`）：
    ABC 主映射网表单元数（427,439）、面积（483,977.44 µm²）与自报延迟
    （9801.62 ps）与 `-D 9300` 完全一致，standalone 与 elastic 指标逐位相同。
    说明在当前 RTL 结构下，继续压低 ABC `-D` 已无法减少逻辑级数或改善时序。
- **运行器并发互斥**：`g6_map_hierarchy.py` 新增 `workers.lock` 独占锁，防止
  第二次 `--refresh` 启动时删除仍在运行的同目录 worker 工作区（此前 map-v2
  曾因重复启动导致旧 orchestrator 将 3 个大模块误写为 `synthesis did not run`）。
- **被拒绝的计数器收窄候选（count4）**：针对 elastic 最差路径起点
  `mc_result_count[17]`，尝试将 32 位 `integer mc_result_count` 收窄为
  `logic [3:0]`（合法域 0..12，`rdy` 在 12 时拉低）。整模块 RTLIL 时序归纳
  等价证明 **17,639/17,639 `$equiv` 全 proven**（lab `~/dsce-runs/G6/mode-commit-narrow-equiv/equiv.log`，
  90.5 s），但同版 ABC 9300 综合后时序反而劣化：standalone **-4.27/-452.88 ns**
  （DRV 46），elastic 边界 **-0.70/-66.38 ns**、min-period 10.70 ns、DRV 27
  （lab `~/dsce-runs/G6/mode-commit-narrow-boundary/result.json`）。原因是 4 位
  索引改变了 `mc_results[mc_result_count]` 写入译码与槽位比较器拓扑，ABC 全局
  重映射后关键路径级数增加。该候选已回滚，未进入主树 RTL。当前最佳仍为未收窄
  RTL + ABC 9300（elastic -0.25/-11.19 ns，仍 FAIL）；剩余 0.25 ns 需通过组决策
  数据通路结构重组解决，不能仅靠计数器缩位或 ABC 目标收紧。

### 0.10 PARTIAL_TOP 168 项映射、merge 与理想线 STA 首次完成（2026-12-12）

- **map-v2 workers 168/168 flow PASS**（lab `~/dsce-runs/G6/partial-top/map-v2/workers.json`）。
  其中 165 项为 map-v1 内容寻址缓存命中；3 个大模块在 `--worker-timeout 28800`（8 h）
  下完成映射并通过端口保持/ABC 约束审计：
  `frame_output` 1,705,432 单元 / 10,456.2 s；`block_prediction_c0_i0` 3,354,544 单元 /
  17,651.7 s；`block_prediction_c1_i0` 3,354,544 单元 / 17,501.1 s。map-v1 中这三个模块
  曾以 7200 s 超时（exit 124），因此本轮使用更长超时重跑，未拼接旧结果。
- **merge PASS**：172 个映射/黑盒模块，top 直接单元 165、总层次单元 175、fanout 8、
  delay 通道 124、PQR SRAM 宏 2；8 个算法实例仍为真黑盒，无依赖桩残留
  （`~/dsce-runs/G6/partial-top/map-v2/merge/result.json`）。
- **PARTIAL_TOP 理想线 OpenSTA**（10 ns / 2 ns I/O / 20 fF，lab 执行）：
  setup **-9.34/-4324.41 ns**、hold +0.06/0.00 ns、min-period **19.34 ns**、
  面积 **16,924,769 µm²**、DRV **3128**，`check_setup` 报告 **68 个未约束端点**，
  故 `flow_status = FAIL`、`timing_status = FAIL`、`model_status = LIMITED_BLACKBOX`。
  68 个端点必须拆成两类记账，**不能笼统写成“全部由黑盒驱动”**：
  - **64 个顶层输出端口**：`config_write_rdy`（1 位）、`dsc_out_data[7:1]`（7 位）、
    `frame_status_data[31:0]` 与 `frame_status_data[63:40]`（合计 56 位）。
    `frame_status_data[39:32]` 与 `dsc_out_data` 其余 137 位未出现在未约束列表中。
    顶层 `dsce_dsce_frame` 的映射网表（`workers/0000-dsce_dsce_frame/mapped.il`）显示，
    这三组端口的直接驱动实例分别是 `dsce_config$dsce_dsce_frame.config_i` 与
    `dsce_frame_output$dsce_dsce_frame.frame_output`；两者都是已真实映射的模块
    （`frame_output` 为 1,705,432 单元），**不是黑盒实例**。因此“未约束”的含义是
    当前 PARTIAL_TOP 上下文里没有时钟路径到达这些位，而不是端口直接由黑盒输出驱动。
    逐端点的扇入锥归因属于黑盒解除阶段的集合差分工作，本节不预设结论。
  - **4 个 PQR SRAM 宏控制引脚**：两个实例各自的 `csb1` 与 `web0`，即
    `pqr_c0_i0/predictions.0.0.ram/{csb1,web0}` 与
    `pqr_c1_i0/predictions.0.0.ram/{csb1,web0}`。在本轮映射网表中二者均接到常量
    `1'h0`（PQR worker `mapped.il` 与合并网表 `partial_top_mapped.v` 一致）：
    `web0` 在 `synth/memlib/dsc_sram_2048x8_1rw1r_map.v` 中硬连 `1'b0`，
    `csb1 = ~PORT_R_CLK_EN` 且读端口恒使能。宏 Liberty 对这两只引脚定义了
    setup/hold 检查（`web0` 关联 `clk0`，`csb1` 关联 `clk1`），常量驱动下不存在
    数据路径；这既不是“宏时序弧缺失”，也不能用 false path 抹掉。
    同一宏在独立 PQR 模块网表（`dsce_pqr$dsce_dsce_frame.pqr_c0_i0` 及其 5 个叶子
    模块，均取自 map-v2 worker 输出）上重跑 `check_setup` 得到 **0** 个未约束端点，
    说明这 4 个端点是上下文相关量，每轮结构变化后都必须重新实测。
  - 上述端点集合由 `scripts/g6_collect.py` 从 `check_setup.rpt` 解析后写入
    `reports/G6-closure.json` 的 `partial_top.unconstrained_endpoints`，后续每轮按集合
    差分比较，不只比较总数。
- **最差路径归属**：前 20 条 setup 违例路径全部位于 `ich_c0_i0` / `ich_c1_i0` 实例
  内部（寄存器到寄存器），起始于 `ich_c0_i0/_422767_`（ICH 历史表状态）并终止于
  ICH 查找/选择数据通路；该 PARTIAL_TOP 最差路径与 mode_commit 模块级最差路径
  属于不同模块，下一轮应优先优化 ICH 匹配/选择数据通路。
- 上述结果仍是 **PARTIAL_TOP 理想线 STA**，不是 FULL_TOP、Pre-CTS、布线后 STA 或
  signoff；FULL_TOP 综合/STA 与 G7 仍为 NOT_RUN。
- **端点分类工具状态**：`synth/sta/g6_endpoint_attribution.tcl` 与
  `scripts/g6_endpoint_attribution.py` 已实现并在本机 31 端点的对照网表上端到端验证
  （端口/实例引脚拆分、位索引归组与 `check_setup` 计数一致）。**尚未在 map-v2
  合并网表上执行**，因此当前 PARTIAL_TOP 的端点分类结论只来自 `check_setup.rpt`
  本身；该运行器在真实设计上的结果仍为 `NOT_RUN`。工具刻意只使用不会在 Port 对象
  上触发 OpenSTA 致命错误的查询，因此不记录驱动引脚与路径起点，这两项留待黑盒解除
  阶段的扇入锥归因处理。

### 0.11 ICH 模块级基线、关键路径归因与七通道 P2（2026-12-12）

- **同一 HEAD（3b58087）的 ICH 基线**（lab，冻结配置包）：
  standalone（`~/dsce-runs/G6/ich-closure/baseline/standalone`）flow PASS / timing FAIL，
  setup **-9.49/-1310.20 ns**、hold +0.10/0.00 ns、min-period 19.49 ns、
  面积 309,155 µm²、DRV 5、未约束端点 0、20 条 reg-to-reg 路径；
  七通道 elastic 边界（`.../boundary`）setup **-9.49/-1310.20 ns**、hold +0.09/0.00、
  min-period 19.49 ns、面积 322,066 µm²、DRV 2，七个通道 worker 全部 cache HIT。
  两者均为 `MODULE_LEVEL`/`INTEGRATION_LEVEL`、functional `NOT_RUN`，**不是**
  FULL_TOP，也不能用 standalone 的 I/O 结果代替真实边界。
- **关键路径归因**（`scripts/g6_ich_path_attribution.py`，只读，不加约束/例外/false path）：
  映射网表 213,454 单元 / 17,104 触发器；2000 个不同端点按 RTL 寄存器组归并，
  最差 slack 分别为 `ich_response` **-9.4875**、`ich_pixels` **-9.4755**、
  `ich_lookup_index` **-9.2213** ns；`ich_history`/`ich_valid` 为 +1.84/+1.91 ns。
  全部最差路径起点为 `ich_request`。`-through` 查询给出
  `ich_request` -9.4875、`ich_orig` -9.3229、`ich_history` -9.1116、`ich_valid` -6.3296 ns。
  最差路径 412 个单元（409 个组合单元），起点 `_425530_` 的 `Q` 是
  `ich_request[105]`（= `cmd.arg0` bit 1，即 hpos），终点 `_425135_` 的 `Q` 是
  `ich_response[30]`（= `value2` bit 30），即 opcode 3 的 scan/pick/lookup 组合链
  写入响应寄存器；`ich_response` 端点的 D 锥为 444 级映射单元 / 75,984 单元。
- **归因能力边界**：ABC 已吸收 `always_comb` 的函数结果，`ich_pick_best_c`、
  `ich_picked_pixels_c` 在映射网表中只剩没有单元驱动的声明线网（26 个悬空命名网，
  含各函数的形式参数名）；组合单元只有触发器保留 `src` 属性。因此“匿名单元 →
  `ich_impl.svh` 具体函数”只能通过命名网触达关系与寄存器组归因完成，
  运行器把该限制显式写入结果，不冒充逐函数精确映射。
- **ICH MODULE_LEVEL P2（lab，HEAD e73cd9d）**：新增四配置
  （YCbCr444 w10/w12、native422 w20、native420 w20）× 九场景
  （opcode 全类型、命中/未命中、SAD 平局与 qerr 边界、保留项、MRU 更新、
  行首清空、背压、硬复位、随机）共 **36/36 PASS**，RTL 与 Chronon 在七条真实
  elastic 通道上零偏移比较 **XFER+STATE 零失配**，两侧均对 `subc/ich.c` oracle PASS，
  16 项覆盖判据全部满足（命中 27、未命中 54、平局 12、保留项 22、qerr 边界 4、
  清空 18、更新样本 193、软复位 36、硬复位 4、非法 opcode 10）。
  证据：`/home/xinghe/dsce-runs/G6/ich-p2/m2/result.json`
  （镜像 `/home/zys/dsce-runs/lab-evidence/ich-closure/p2/result.json`，
  SHA-256 `b6648e08…22dbf`）。
  P2 同时发现并修正 `IchUnit` 两处与 RTL 契约不一致：opcode 1/4 之外的命令响应
  在 RTL 为寄存器化 pending（下一拍起可发），模型原先同拍尝试发送；`reset()`
  未清 `phase_/cpnt_/read_index_`。两处修改后本机与 lab 均为零失配；按计划，
  Chronon 模型变更仍需在最终 HEAD 上重跑完整 83 项 G5 矩阵后才能作为最终功能证据。
- **限制**：TB 的行环境是激励定义的内存模型，不是 `line_store` RTL；本结果只证明
  ICH 模块及其七条真实通道的周期行为，不改变 G6 timing FAIL、PARTIAL_TOP 黑盒
  和 FULL_TOP/G7 NOT_RUN 的状态。

### 0.12 ICH M3 候选 c1-direct-history：更新匹配直接读取历史表（2026-12-12/13）

- **候选**：分支 `ich-c1-direct-history`，RTL 提交 `05a4b3e`（父 `17831e3`
  修复 flatten 候选实现的 include 重写，基 `0c50b1a`）。仅改
  `rtl/arch2code/user/ich_impl.svh` 的 `ich_w_update_location`：扫描 entry 恒小于
  `reserved`（首行 32、其它 25），该范围 `ich_w_lookup_pixels` 只走 history 分支，
  因此直接比较 `ich_w_hist[cpnt][entry]` 与 `ich_curr[cpnt][sample_hpos+2]`，
  删除 128 位 candidate 向量、hpos/除法/clamp 与上一行动态地址选择。空项优先、
  `selected` 条件、arg3 门控、默认 LRU、三样本顺序和 valid 更新均未改变。
- **组合等价（适用门槛）**：`synth/tests/ich_update_lookup_lemma.sv/.ys` 对 3/4
  分量分别做单 entry 全输入 SAT：`cond = entry>=0 && (entry<25 || first_line)`，
  覆盖 entry 0–24、`reserved=25`、首行 entry 25–31；本机与 lab 均
  `SAT proof finished - no model found: SUCCESS`（15,915 vars / 45,540 clauses）。
  该改写是纯函数内的局部组合化简，不跨周期、不改状态组织；扫描控制结构、
  valid/历史更新和样本顺序由 `git diff` 证明文本未变。
- **整模块补充证据**：`equiv_make + equiv_simple` 后仅剩 2 组 3,104 个未证明位
  （`ich_valid`、`ich_history`），其余匹配单元全部证明。新增
  `synth/tests/ich_update_miter.py`：从 gold/gate 扁平 RTLIL 提取 35 条匹配总线
  作为调试输出（只加验证端口，不改设计逻辑），`miter -equiv -make_assert` 后
  用 minisat 跑零初态基例和单步归纳。lab（冻结配置包 `230b9053…`）基例
  **PASS**（2,318,778 vars / 6,365,083 clauses）；单步归纳 4,767,906 vars /
  13,086,447 clauses，minisat 至 60 分钟仍未完成，运行约 2 小时后停止
  （**TIMEOUT**），不作为“整模块归纳通过”的声明。本机第二个配置
  （10 像素宽、3 分量）基例同样 PASS，归纳在 57 分钟后停止（**TIMEOUT**）。
- **功能回归**：候选 HEAD 的 ICH MODULE_LEVEL P2 为 **36/36 PASS**，七通道
  XFER+STATE 零失配，16 项覆盖判据全过（命中 27、未命中 54、平局 12、保留项 22、
  qerr 边界 4、清空 18、更新样本 193、软复位 36、硬复位 4、非法 opcode 10）。
  G5 directed 子集 **12/12 PASS**（8 functional + 4 backpressure），状态 LIMITED
  仅因为它不是完整 83 项；完整 83 项矩阵在候选 HEAD `4a0c340`（RTL 与
  `05a4b3e` 逐字节相同，仅新增验证脚本/单测）为 **PASS 83/83**
  （58 functional + 24 backpressure + 1 reset，全部 PASS；lab 运行目录
  `~/dsce-runs/G5/matrix-83-ich-c1-direct-history`）。
- **A/B（同一冻结配置包 `230b9053…`、同一 Yosys 0.68+118、同一 SDC/Liberty，
  仅 `dsce_ich__ich_impl.svh` 散列不同）**：
  - standalone：setup **-9.49→-9.41 ns**、TNS **-1310.20→-1300.49 ns**、
    min-period **19.49→19.41 ns**、面积 **309,155→282,128 µm²（-8.7%）**、
    DRV **5→4**、未约束端点 0；hold +0.10/0.00 不变。
  - 七通道 elastic 边界：setup **-9.49→-9.41 ns**、TNS **-1310.20→-1300.49 ns**、
    min-period **19.49→19.41 ns**、面积 **322,066→295,039 µm²（-8.4%）**、
    DRV **2→1**，七个 worker 全部 cache HIT。
- **路径归因（候选网表，`scripts/g6_ich_path_attribution.py`）**：映射单元
  **213,454→190,939（-10.5%）**，触发器 17,104 不变。端点最差 slack：
  `ich_response` **-9.4148**（D 锥 443 级/75,562 单元）、`ich_pixels` -9.3842、
  `ich_lookup_index` -9.1709；`ich_history` **+1.8445→+3.3619**、
  `ich_valid` **+1.9114→+3.4955**。即候选消除了更新扫描的可观逻辑与面积，
  但整体 WNS 仍由 response/pick_best/lookup 组合链主导，属 M4 目标。
- **结论**：M3 判据“组合全输入 SAT 通过 + standalone/boundary A/B 有改善”
  满足，且完整 83 项矩阵 **83/83 PASS**，候选 **ACCEPTED**；但明确它是
  面积/局部路径清理，不是 WNS 收敛修复。`ich_pick_best_c`/
  `ich_picked_pixels_c` 仍被 ABC 吸收为悬空命名网，PARTIAL_TOP 仍为 FAIL、
  FULL_TOP/G7 仍为 NOT_RUN。

### 0.13 ICH M4 候选 c2-qerr-or：qerr 扫描并行命中与归约 OR（2026-12-13）

- **候选**：分支 `ich-c2-qerr-or`，提交 `69cd106`（基于 M3 `0f782ad`）。
  仅改 `ich_scan_hit` 的聚合：函数只返回是否存在命中，原先的串行
  `finished` 首命中链替换为 32 个独立 hit 位与归约 OR；逐项 lookup、
  `modified_qp` 饱和、分量数、`absdiff > max_error` 边界和
  `hpos/vpos == 0` 特例不变。
- **等价（适用门槛）**：`synth/tests/ich_scan_hit_or_lemma.sv/.ys` 对 64 位
  全输入（32 个 `effective_valid` + 32 个 `entry_hit`）穷举 SAT，证明串行
  首命中链与归约 OR 等价，lab/local 均 SUCCESS（895 vars / 2,203 clauses）。
  逐项命中逻辑由 `git diff` 证明文本未变。
- **功能回归**：候选 HEAD 的 P2 **36/36 PASS**、七通道零失配、16 项覆盖全过；
  G5 directed **12/12 PASS**（8 functional + 4 backpressure，LIMITED 仅因
  不是完整 83 项）。
- **A/B（相对已接受的 M3 候选，同配置包/工具/SDC）**：
  - standalone：WNS **-9.41→-9.12 ns**、TNS **-1300.49→-1260.91 ns**、
    min-period **19.41→19.12 ns**、面积 **282,128→280,164 µm²**、
    DRV **4→6**（新增 2 个 max-cap）。
  - 七通道边界：WNS **-9.41→-9.12 ns**、TNS **-1300.49→-1260.91 ns**、
    min-period **19.41→19.12 ns**、面积 **295,039→293,075 µm²**、
    DRV **1→3**（新增 2 个 max-cap），七通道全 cache HIT。
  - 新增 DRV 随归约 OR 的新扇出出现；ABC 已把组合单元匿名化，未做逐引脚
    RTL 命名归因，**不隐藏**，按计划留到结构稳定后的 `g6_drv_resize`
    局部 sizing，不用 sizing 掩盖组合深度。
- **路径归因**：映射单元 190,939→190,249；端点 ich_response **-9.1163**
  （D 锥 440 级/74,044 单元）、ich_pixels -9.0883、ich_lookup_index -8.8628；
  ich_history +3.0251、ich_valid +3.1039。整体 WNS 仍由
  response/pick_best/lookup 链主导。
- **结论**：M4 判据（独立全输入 SAT + 独立 A/B）满足，候选 **ACCEPTED**，
  但 DRV 增加 2 个 max-cap，列为后续 sizing/结构工作。完整 83 项矩阵将在
  PickBest 候选决定后对最终树重跑，**不把 M3 的 83/83 结果拼接给新 RTL**。

### 0.14 ICH M4 候选 c3-pick-best-tree：PickBest 平衡最小值树（2026-12-13）

- **候选**：分支 `ich-c3-pick-best-tree`，提交 `2a3ceee`（基于 qerr
  `3a27e28`）。`ich_pick_best` 的串行最小值扫描替换为 32 项平衡树，按
  `(sad, index)` 归约：同 SAD 取较低 index，全无效返回 99；逐项
  `weighted_sad`、`ich_effective_valid` 门控和 native422/native420/DSC1.2
  权重表达式不变。
- **等价（适用门槛）**：`synth/tests/ich_pick_best_tree_lemma.sv/.ys` 在
  合法 SAD 域（`<= 6*(2**16-1) = 393210`，远低于串行哨兵 `1<<30`）内对
  32 项 valid/SAD 全输入 SAT，证明平衡树与串行扫描返回相同 index
  （50,560 vars / 141,539 clauses，lab/local SUCCESS）；qerr 的 64 位聚合
  引理继续通过。逐项 SAD/lookup/valid 逻辑由 `git diff` 证明文本未变。
- **功能回归**：P2 **36/36 PASS**、零失配、16 项覆盖全过；G5 directed
  **12/12 PASS**（8 functional + 4 backpressure，LIMITED 仅因不是完整 83）。
- **A/B（相对 qerr 候选）**：
  - standalone：WNS **-9.12→-0.30 ns**、TNS **-1260.91→-33.51 ns**、
    min-period **19.12→10.30 ns**、面积 **280,164→277,268 µm²**、
    DRV 6 不变、未约束端点 0。
  - 七通道边界：WNS **-9.12→-0.30 ns**、TNS **-1260.91→-33.51 ns**、
    min-period **19.12→10.30 ns**、面积 **293,075→290,179 µm²**、
    DRV 3 不变，七通道全 cache HIT。
- **路径归因**：映射单元 190,249→187,993；端点 ich_response **-0.3045**
  （D 锥深度 **440→202 级**、69,550 单元）、ich_pixels -0.3036、
  ich_lookup_index -0.0387；ich_history +4.6535、ich_valid +4.6912。
  串行 PickBest 最小值链确实是此前 WNS 的主要贡献者。
- **结论**：**ACCEPTED**（等价与定向回归通过、A/B 大幅改善）。最终接受树
  （M3+qerr+PickBest）的完整 83 项矩阵为 **PASS 83/83**
  （58 functional + 24 backpressure + 1 reset；lab
  `~/dsce-runs/G5/matrix-83-ich-c3-pick-best-tree`）。WNS 仅剩
  **-0.30 ns**，DRV 6/3 留待结构稳定后的局部 sizing，仍为 timing FAIL，
  不提升为 PARTIAL_TOP/FULL_TOP PASS。

### 0.15 PARTIAL_TOP 增量回归：最终 ICH 树（2026-12-13）

- **候选树**：M3+qerr+PickBest，RTL `2a3ceee`，证据提交 `6d4c908`。
- **Frontend**：先把 map-v2 原目录完整归档为
  `frontend-v1-map-v2-archive`（145 MB），再在同一规范路径
  `frontend-v1` 用候选树重新生成（172 modules、4 blackboxes、165 top
  direct cells）。逐文件比较新旧 split：仅 ICH 两个实例的
  `raw/stub part-0013/0014` 不同，其余 342 个 `.il` 文件逐字节一致。
- **缓存**：预期更新集为两个 ICH worker 加顶层 `dsce_dsce_frame`
  （顶层 dependency stub 含 ICH，故缓存键随之变化）。首次 168 项
  `--cache-only` 审计按计划报出顶层 1 个 MISS，未静默重综合；补映射顶层后
  第二次审计 **168/168 全部 HIT**。
- **Merge**：172 modules、165 顶层单元、175 层次单元、8 个黑盒
  （4 类 ×2 实例）、124 条 delay、2 个 SRAM 宏、无依赖桩、端口一致，
  `status PASS`。
- **STA（同一 SDC/Liberty/10 ns；map-v2 基线 → 候选）**：
  - setup WNS **-9.34→-7.30 ns**、TNS **-4324.41→-1882.47 ns**、
    min-period **19.34→17.30 ns**、面积 **16,924,769→16,860,198 µm²**、
    hold +0.06/0.00 不变、DRV **3128→3110**、未约束端点 **68 不变**
    （64 个顶层端点 + 4 个 PQR SRAM 控制端点，集合未变）。
  - 最差路径从 ICH 内部移到
    `frame_input/_5982_ → channel_003/_2242_`（**-7.3036 ns**），说明
    ICH 不再是 PARTIAL_TOP 的主要瓶颈。
- **结论**：增量回归完成（同一源码版本、无跨版本拼接、端点集合差分
  明确），集成改善属实；PARTIAL_TOP 仍 **timing FAIL**，下一瓶颈为
  frame_input/channel_003，FULL_TOP/G7 仍 **NOT_RUN**。

### 0.16 M6.1 `slice_ctrl.status` 外部契约修复与 Stage A 集成（2026-12-13）

- **缺口**：`contract/connections.yaml` 把两个 `slice_ctrl` 的 `status` 声明为
  外部输出（`Status`，delay=1、queue_depth=2），但 `scripts/g5_arch2code.py` 只
  投影 `connections`，忽略 `external_outputs`；生成 RTL 没有对应端口，用户 RTL
  则把 status 当作永远发送成功（忽略 ready）。
- **生成器修复**：读取 `external_outputs`，为 `slice_ctrl.status` 生成
  `slice_status_c0/c1` 帧端口、`channel_slice_status_c0/c1`
  （`dsce_delay_status`，depth=2）、connectionMaps、verif host 端口与
  verif 连接。源侧接口显式命名为 `slice_status_c0__src`；此前未命名时
  arch2code 自动名与 `slice_output` 的 `status_0` 合并，形成双驱动。
- **用户 RTL**：`slice_ctrl_impl.svh` 驱动 `status.vld/data`，状态推进改为
  `status_fire = slice_status_valid && status.rdy`；`rdy=0` 时状态与 payload
  保持。测试环境（`dsce_frame_tb_wrapper.sv`）把两个 status 通道的 ready
  固定为 1，这与修复前“每次 status 都被接受”的环境语义一致；真实 host 仍可
  反压。
- **端口/检查**：扁平化前端（`g6_flatten.py`）与综合顶层增加
  `slice_status_c0/c1` 的 `vld/data/rdy` 端口；`check_generation_contract.py`
  新增 external_outputs 投影审计，逐项核对生成 YAML 的块端口、弹性通道、
  源接口唯一性和 connectionMap，并核对生成 RTL 与扁平顶层端口。
  当前审计 PASS，`external_output_projection_count = 4`
  （2 个 frame_output + 2 个 slice_ctrl status）。
- **生成幂等**：arch2code 每次再生成会在 `endmodule` 前追加空行；
  `g5_arch2code.py` 现在把连续空行折叠为固定形状，重复 `--refresh`
  逐字节稳定。
- **lab 再生成**：`g5_arch2code.py --refresh` PASS（15 module types、33
  instances、124 connections）；lab 主树逐文件与本地提交一致。
- **Stage A 集成（契约修复，slice_ctrl 仍为黑盒）**：
  - 规范前端重新生成：174 modules、167 个顶层单元（新增 2 个 delay 通道，
    124→126）、8 个真实黑盒；契约状态 PASS。
  - 170 项 worker：先按完整 cache-only 审计暴露 13 个预期外 MISS
    （顶层 dependency stub 含新通道，PQR/直接叶子因 split 部件编号后移），
    补映射后第二次审计 **170/170 PASS**。直接叶子 RTL 内容与归档逐字节一致，
    重映射仅由绝对路径键变化引起，不是 RTL 改动。
  - Merge PASS：174 modules、167 顶层单元、177 层次单元、8 黑盒、
    126 delay、2 个 SRAM 宏。
  - 理想线 OpenSTA：setup WNS **-7.30 ns**、TNS **-1882.47 ns**、
    min-period **17.30 ns**、面积 **16,862,497 µm²**、hold +0.06/0.00 ns、
    DRV **3130**；未约束端点 **68**，与修复前逐项一致
    （64 个顶层端点 + 4 个 SRAM 控制端点）。最差路径仍为
    `frame_input/_5982_ → channel_003/_2242_`（-7.3036 ns）。
  - 第一次 STA 在 1800 s 超时被终止，保留为负面证据
    `map-v4b/sta-timeout-1800`；随后以 7200 s 超时重跑完成。
  - **结论**：status 契约修复本身时序中性、端点集合不变；PARTIAL_TOP
    仍是 timing FAIL。
- **G5**：当前源码完整 83 项矩阵在 lab 通过（83/83 PASS）。固定回归子集
  写入 `verif/g5-regression-subset-v1.txt`（RGB444 8/16bpc、YUV444 12bpc、
  native420 10bpc、native422 8bpc、SIMPLE422 directed、一个 backpressure
  seed、triple-reset，共 8 项）；`g5_matrix.py` 新增 `--subset`，并与可重复
  `--only` 取并集。后续候选默认只跑该子集，最终合入前再跑一次全量。

### 0.17 M6.2 `slice_ctrl` 黑盒解除：worker 映射与 Stage B（2026-12-13）

- **当前源码 standalone/split worker 复现**：历史 4 GiB 上限下的
  `PROC_DLATCH` 失败在 62 GB lab 上不再出现；`proc`、`memory_dff`、
  `memory_map`、techmap 与两次 ABC 均完成。两个实例映射结果：
  - c0：**633,585 cells / 132,495 DFF**，`ports_match=true`；
  - c1：**631,160 cells**（`ports_match=true`；逐类型 DFF 统计在 lab
    运行目录 `map-v5-c1b/stat.json`，未在本机复核）。
  两者均无 latch、无残余 process/memory，`check -assert -mapped` 通过。
- **真实代价**：`chunk_sizes[4096]` 被映射为触发器阵列，VBR 的
  `accumulated += chunk_sizes[i]` 仍是 4096 项组合求和链。两个实例合计约
  1.27 M cells；这是当前源码的真实实现，没有用 stub 或 setundef-zero 掩盖。
- **一次诊断事故**：c1 首次映射与 Stage A STA 并发时被内核 OOM 杀死
  （signal 9，约 97 分钟处）；保留失败日志并在 STA 结束后于规范路径重跑
  PASS。substream_mux 的诊断 worker 也在同一并发窗口被 OOM 杀死。
- **Stage B 前端**：解除 `dsce_slice_ctrl` 黑盒后重新生成，审计 PASS：
  175 modules、167 顶层单元、126 delay、3 类黑盒共 6 个实例、契约 PASS。
- **缓存问题**：解除黑盒会把共享黑盒模块替换为两个实例特化模块，split
  部件编号整体后移；首次 Stage B cache-only 审计只有 5/172 命中。已实现并
  提交“按 RTL 内容等价复用”的回退（`b9c0fb9`）：在 raw/stub 内容、端口、
  mapping 输入、Yosys 版本一致且用条目记录路径重建的 worker 脚本哈希一致时，
  复用旧缓存条目，并在结果/汇总中标记 `HIT_EQUIVALENT`。该回退有单测，
  但**尚未在 lab 主树验证**。
- **状态**：`synth/partial_top.yaml` 已移除 slice_ctrl 黑盒条目，但按计划
  移除条件，目前只完成“两个实例真实映射、端口审计”；**模块级理想线 STA、
  Stage B 全量 cache 审计、merge、STA 与端点集合差分均未完成**。在补齐前，
  本报告不把 slice_ctrl 写成“已解除黑盒”。
- **小证据镜像**：`scripts/g6_mirror_m6.py` 固定了 lab→本地的结果映射
  （stage-a、stage-b、slice-ctrl、g5、substream 的小 JSON 与
  `check_setup.rpt`），目标是 `/home/zys/dsce-runs/lab-evidence/m6/`；
  `--dry-run` 只打印 `scp` 计划。大网表、RTLIL 和完整日志仍留在 lab。

### 0.18 `pixel_frontend` slang 前端根因最小化（诊断，LIMITED）

- 当前源码 standalone 复现历史失败：
  `Assert '!entered' failed in frontends/slang/lib/src/statements.h:55`。
- 在扁平副本上做语句级最小化（仅用于诊断，不进入生产 RTL）：
  - 删除整个 `always_ff` 后 `read_slang` 通过（0.55 s / 152 MiB）；
  - 单独删除 `always_comb` 无效；
  - 用常量替换 `pf_converted_at`、`pf_orig_value_cmd`、`pf_orig_value`、
    `pf_make_response`、`pf_conversion_width` 的全部调用仍失败；
  - 同时删除 `PF_IDLE` 中两个 4×4111 复位循环后 `read_slang` 通过；
  - 单层 4111 次循环通过；嵌套 4×2000（8000 次）通过；4×4000（16000 次）
    与单层 16444 次失败 → 触发条件与**单个进程内的循环展开总量**相关，
    不是计划原先猜测的嵌套 function/return 调用链；
  - 扁平副本中把复位循环改为 `pf_orig <= '{default:'0}` 可通过 slang；
    但该写法在 Verilator 5.051 有已知 C++ 生成问题，不能直接用于接口 RTL。
- `PF_CONVERT/PF_POPULATE` 的 prepare 循环（3×height×packed_width）同样会被
  展开，尚未解决；因此没有形成可合入的修复，也没有启用备用的顺序路径
  （会改变同拍周期契约）。
- `line_store` 当前源码最小复现尚未开始；`substream_mux` 的 solo 诊断在
  lab 隧道中断前已越过上次 OOM 点，结果待取回。

### 时序与面积口径（历史过程，阅读本报告前必读）

- 本报告所有时序/面积均为**关键模块级**，**不是整机**；整机综合未尝试
  （`reports/status.json`：`whole-chip synthesis not attempted`）。
- 时序为 **pre-layout 理想互连 STA**：无 floorplan、无 placement、无 CTS、
  无布线、无 SPEF、无 propagated clock。**本版不存在 Pre-CTS STA**：
  G7 = `NOT_RUN`（`physical/` 为空，无 `reports/G7-physical.md`）。
- **本仓库内时钟周期目标不一致**：OpenSTA 判定用 **10 ns**
  （`create_clock -period 10.0`，I/O delay 2.0 ns，load 0.02 pF）；
  ABC 优化目标用 **`-D 8000`（8 ns）**（第 5.2 节）。报告中的“10 ns”
  仅指判定周期，不代表按 10 ns 优化。
- **约束未入库**：仓库内没有 `.sdc`，也没有 STA `.tcl`；OpenSTA 约束只存在于
  运行目录 `/home/zys/devdisk/dsce-runs/G6/synth/*/sta.tcl`，仓库仅在本报告
  正文记录其参数。ABC 侧约束为 `synth/memlib/abc_nangate.constr`
  （`set_driving_cell BUF_X1`、`set_load 2.0`）。
- **跨版本不可直接比较**：9 月版（`dsce_rtl_cmodel`）`constraints/fhd60.sdc`
  为 4.000 ns 且自述“no implemented STA is implied”；11 月版
  （`chronon_dsce`）为 10 ns（`repairs/physical-01/tests/ff_ram_16x8.sdc`
  与运行期生成的 `p04_fulltop.sdc` 占位）。三版均未完成 Pre-CTS 时序收敛，
  面积不构成等时序条件下的对比。

## 1. 范围与方法

用户指示：不做整机综合，先对关键模块做前端 elaborate。实现路径：

1. 生成 RTL 使用 SystemVerilog interface（`rdy_vld_if`）。Yosys 自带
   `read_verilog` 不支持接口；`read_slang` 直接吃整机接口 RTL 会失败
   （顶层有效性）且内存爆炸。
2. `scripts/g6_flatten.py` 生成**结构等价**的扁平化副本：
   - 接口端口 `P` → `P_vld/P_data/P_rdy`（方向由 modport 决定）；
   - 内部接口实例 → wire 三元组；
   - 实例连接按名字展成三路；
   - 用户实现文件按模块复制，仅做端口成员访问改名。
   Verilator 差分、lint 与全部 G5 结论继续使用原接口 RTL，不经过该脚本。
3. 每个关键模块以自身为顶层执行 `read_slang`（unroll 上限 32768），
   再做 `hierarchy/proc/opt`。扁平化后 slang 前端不再有接口顶层问题。

## 2. 关键模块 elaborate 结果

工作目录：`/home/zys/devdisk/dsce-runs/G6/flat-rtl`；配置：
`functional--base-rgb444-8bpc-cbr` 的冻结 `dsce_case_config_pkg.sv`。

| 模块 | 结果 | 墙钟 | 峰值 RSS | cells | memory bits |
|---|---|---|---|---|---|
| dsce_config | PASS | 0.02 s | 25 MB | 6 | — |
| dsce_frame_input | PASS | 0.02 s | 25 MB | 21 | — |
| dsce_frame_output | PASS | 2.1 s | 307 MB | 1,759 | 55,680 |
| dsce_slice_ctrl | PASS | 240.7 s | 11.3 GB | 8,007 | — |
| dsce_block_prediction | PASS | 4.5 s | 970 MB | 2,003 | 527,872 |
| dsce_pqr | PASS | 3.2 s | 100 MB | 5,271 | 25,088 |
| dsce_flatness | PASS | 1.6 s | 283 MB | 3,961 | 6,016 |
| dsce_ich | PASS | 16.0 s | 1.4 GB | 11,779 | 18,048 |
| dsce_entropy | PASS | 1.5 s | 258 MB | 7,155 | 1,280 |
| dsce_rate_control | PASS | 0.7 s | 151 MB | 2,150 | 2,944 |
| dsce_slice_output | PASS | 23.6 s | 2.6 GB | 486 | — |
| dsce_delay_chunk | PASS | 0.02 s | 25 MB | 28 | 144 |
| dsce_line_store | LIMITED | 214.7 s | 11.8 GB | — | — |
| dsce_substream_mux | LIMITED | 132.0 s | 12.7 GB | — | — |
| dsce_pixel_frontend | LIMITED | 10.3 s | 7.4 GB | — | — |

LIMITED 原因：

- `dsce_line_store` / `dsce_substream_mux`：`read_slang` netlist 生成超过
  16 GB 虚拟内存上限（进程被 abort）。二者的 4111/4096 深数组与组合
  复位循环在 slang 前端展开代价过高。
- `dsce_pixel_frontend`：触发 yosys-slang 内部断言
  `Assert '!entered' failed in frontends/slang/lib/src/statements.h:55`
  （工具缺陷，非 RTL 语法错误；同一文件由 Verilator 正常通过）。
- 曾尝试把大数组复位改写为整数组 `'{default:'0}`：slang 可接受，但
  Verilator 5.051 对非阻塞整数组赋值生成非法 C++（NBA 队列模板
  实例化错误），因此**已回退为原循环**。该限制记入本报告，不隐藏。

## 3. mode_commit 综合 + OpenSTA 试点

目标模块：`dsce_mode_commit`（12 项 PASS 模块之一）。

综合流程（Yosys 0.68，Nangate45）：

```text
read_slang --top dsce_mode_commit ...; hierarchy -check;
proc; opt -full;
memory_map; opt -full;        # 本次全部映射为触发器（见限制）
techmap; opt -full;
check -assert; select -assert-none t:$dlatch;
dfflibmap -liberty NangateOpenCellLibrary_typical.lib;
abc -liberty NangateOpenCellLibrary_typical.lib;
opt -fast; clean; stat; write_verilog -noattr mode_commit_mapped.v
```

结果（`/home/zys/devdisk/dsce-runs/G6/synth/mode_commit`）：

- 综合 PASS，墙钟 1,016 s，峰值 2.5 GB；
- 映射网表：**358,015 cells**，其中 **11,980 DFF_X1**；
- `check -assert` 在 techmap 后通过；无 latch（`select -assert-none t:$dlatch`）；
- OpenSTA（Nangate45 typical，10 ns 时钟，I/O delay 2 ns，load 0.02 pF，
  理想互连）：
  - 面积：**472,826 µm²**（无 floorplan，利用率数字无意义）；
  - WNS max：**-191.79 ns**；TNS max：**-74,250.27 ns**；
  - 最差建立路径起点 `cmd_vld`（输入），终点 `_714816_/D`（DFF_X1）；
  - 最差保持裕量：**+0.088 ns**（理想互连下成立，布线下不可直接沿用）。

结论：链路（elaborate → 标准单元映射 → STA）已打通；该试点**时序 FAIL**。
这不是"综合通过"：面积与时序均不可接受，且存储器全部映射为触发器，
与契约"大 RAM 保留"的要求不符，列为后续工作。

## 4. RAM 映射（OpenRAM 宏，`dsce_pqr.predictions`）

### 4.1 双端口宏可用性核查

- Nangate45 平台全部 19 个 `fakeram45_*` 宏只有 `addr_in` 一组地址口（1RW），
  无独立读写地址宏；
- 旧工程归档只有 `dsce_sram_256x8_1rw`（1RW、256×8）；
- 采用 OpenRAM（VLSIDA）stable 分支生成本工程所需宏：
  VERSION 1.2.50，commit `2f7b3866…`，源码 tarball
  sha256 `c79d5485…`；在独立 venv 安装 numpy/scipy/sklearn 运行；
- 旧 magic/ngspice 包装器依赖的 sysroot 已删除。本轮以**免 root** 方式
  补齐签核工具：`apt-get download` + `dpkg -x` 安装 magic 8.3.105、
  netgen 1.5.133、ngspice 45.2、KLayout 0.30.0（含 Qt5/Ruby 标准库/
  OpenGL/pulseaudio 依赖）到 `$RUN_ROOT/G6/tools/root`，并用本地 wrapper
  修正发行版写死的 `/usr/lib` 路径；复现脚本
  `scripts/g6_local_eda_tools.sh`；
- OpenRAM 的 freepdk45 技术没有 magic `.magicrc`，其 DRC/LVS 官方路径是
  KLayout（`freepdk45.lydrc`/`freepdk45.lylvs`），特征化使用 ngspice；
  magic/netgen 已安装并可用（netgen `lvs` 命令可用），用于其他技术或
  独立复核。

### 4.2 生成的宏

- OpenRAM freepdk45，2048×8，1rw1r（`words_per_row=8`），生成墙钟 58.6 s；
- 端口：Port0 RW = `clk0/csb0/web0/addr0[10:0]/din0[7:0]/dout0[7:0]`；
  Port1 R = `clk1/csb1/addr1[10:0]/dout1[7:0]`；
- Liberty：area 69,235.09 µm²，TT/1.0 V/25 °C，11 位地址；
  `route_supplies=True` 会在 liberty 中加入 vdd/gnd pg_pin；
- **签核产物**（`runs/out_2048x8_1rw1r_w8_drc`，证据副本在
  `runs/signoff_2048x8/`）：
  `…_drc_TT_1p0V_25C.lib` sha256 `dce02e66…`、
  `…_drc.lef` `3cc31b43…`、`…_drc.v` `9d5eccd0…`；
  DRC 报告 `f8ee51d3…`（**0 违例**）、LVS 报告 `97703eb0…`
  （**CONGRATULATIONS! Netlists match**）；GDS 3.8 MB 留在 RUN_ROOT；
- 生成配置：`synth/memlib/openram_cfg_2048x8_1rw1r.py`
  （check_lvsdrc=True、route_supplies=True、analytical_delay=True，见 4.4）。

### 4.3 映射接入与综合

- RTL 前置改造（已提交并在 4.4 验证）：`predictions` 变为同步读 1R1W，
  写端口 4097→1；
- memlib：`synth/memlib/dsc_sram_2048x8_1rw1r.txt`（`abits 14` 为容量写法，
  `widths 1 2 4 8 per_port`、`byte 8`、`sr` 读口 + `sw` 写口，`cost 64`）；
- techmap 适配：`synth/memlib/dsc_sram_2048x8_1rw1r_map.v`
  （14 位占位地址在宽度 8 下取 `[13:3]` 为宏的 11 位地址；
  `csb1=~PORT_R_CLK_EN` 常读、`csb0=~(CLK_EN & WR_EN)`、`web0=0`）；
- 综合（pqr，Nangate45，10 ns，理想互连）：

| 版本 | cells | SRAM 宏 | 面积 µm² | WNS max | TNS max |
|---|---|---|---|---|---|
| RAM 映射 | 54,344 | 1 | 155,085 | -119.87 ns | -334,043 ns |
| FF 映射（对照） | 102,656 | 0 | 209,222 | -110.37 ns | -306,846 ns |

面积 **-25.9%**、单元数 **-47%**；两版在 10 ns 下均未收敛（时序 FAIL）。

### 4.4 限制

- **DRC/LVS 已执行**：KLayout `freepdk45.lydrc` 报 0 违例；
  `freepdk45.lylvs` 输出 "CONGRATULATIONS! Netlists match"
  （`route_supplies=True`，vdd/gnd pg_pin 已在宏上）；
- **SPICE 特征化：部分完成**。16×8 1rw1r 宏用 ngspice 完成
  DRC+LVS+SPICE 特征化（258 s，LVS match、0 DRC 违例），证明工具链可用；
  2048×8 宏的单次瞬态仿真 >30 min（SPARSE 求解器），强制 KLU 后
  10 min 仍未完成，全量特征化在本机不可行，因此 2048 宏 liberty 仍为
  解析延迟模型——其 SPICE 时序为 **LIMITED**；
- 宏为 1.0 V corner，标准单元为 Nangate typical（1.1 V），corner 不完全一致；
- 签核宏的 vdd/gnd pg_pin 在综合网表中暂未连接（pre-P&R STA 不受影响，
  G7 布线前需接电源网络）；
- 宏无上电初值；`predictions` 依赖 valid 位只读有效项，等价性在 RTL 层
  （Verilator 差分 271,922 事件 0 失配、PQR 模块 94/94 与 6/6）验证，
  宏实例未做门级仿真；
- 读写同址碰撞语义未建模/未验证（RTL 内存模型与宏读优先行为），
  需在门级或时序仿真中补证。

## 5. 时序优化（约束 ABC 缓冲流）

### 5.1 根因

默认 `abc -liberty` 映射下，pqr 的关键路径**不是逻辑深度**，而是
未缓冲的高扇出与压摆：`predictions_valid[2047:0]` 的动态写位生成 2048 路
译码器，单个 OAI21_X1 驱动 **2048 个负载（2894 fF）**，输出压摆 40.9 ns
（限值 0.2 ns），单级延时 113 ns；`report_clock_min_period` 为 81.82 ns。
mode_commit 同为高扇出/压摆问题（WNS -191.79 ns）。

### 5.2 方法

- 综合前加入 `wreduce; alumacc; peepopt; opt -full`；
- ABC 使用约束脚本：`abc -liberty <Nangate45> -constr synth/memlib/abc_nangate.constr -D 8000`
  （约束文件 `set_driving_cell BUF_X1`、`set_load 2.0`；Yosys 的带约束脚本
  包含 `buffer; upsize -D; dnsize -D`，自动插入缓冲并调整驱动强度）；
- `-D` 在 6000/8000/10000 下结果一致（缓冲/尺寸调整在此设计上饱和）。

### 5.3 结果（10 ns，理想互连，无布局）

| 模块 / 版本 | cells | 面积 µm² | WNS max | 寄存器间 min period |
|---|---|---|---|---|
| pqr RAM 映射（默认 abc） | 54,344 | 155,085 | -119.87 ns | 81.82 ns |
| **pqr RAM 映射（约束 abc）** | 60,493 | 160,753 | **-0.25 ns** | **10.25 ns** |
| pqr FF 映射（约束 abc） | 113,027 | 222,415 | -0.18 ns | 10.18 ns |
| mode_commit（默认 abc） | 358,015 | 472,826 | -191.79 ns | — |
| **mode_commit（约束 abc）** | 428,569 | 531,280 | **-4.65 ns** | **3.00 ns** |

- pqr：RAM 版面积比 FF 版小 **27.7%**，寄存器间最小周期 10.25 ns
  （距 100 MHz 差 0.25 ns）；缓冲带来 +3.7% 面积；
- mode_commit：寄存器间最小周期从不可收敛降到 **3.00 ns**；剩余 WNS -4.65 ns
  是 **输入→输出组合路径**（`pqr_result_data[177]` → `resp_data[2]`，
  按 2 ns 输入/2 ns 输出延时假设需要 ≤6 ns，实际约 10.65 ns），
  面积 +12%（缓冲/upsize）。
- 口径提醒：上表面积为**模块级**、**理想互连**、**无布局**；判定周期 10 ns，
  而 ABC 优化目标为 `-D 8000`（8 ns，第 5.2 节；6000/8000/10000 结果一致，
  缓冲/尺寸调整已饱和）。“10 ns”因此不等于“本设计在 10 ns 下收敛”，
  也不等于面积可与其它版本或其它时钟目标直接比较。

### 5.4 残余与下一步

- pqr 的 0.25 ns 可通过对周期留 0.3 ns 余量或 RTL 消除 2048 位有效位
  译码器（改为 RAM 内 epoch/tag，见下）解决；
- mode_commit 的 I/O 组合路径需 RTL 流水或接收侧寄存；寄存器间已 3 ns；
- 本结果仍是理想互连 STA：无布局、无布线、无真实负载，G6/G7 需在
  布局后用真实 RC 复核；
- 下一步 RTL 优化：将 `predictions_valid[2047:0]` + 8 位数据改为
  `{epoch[7:0], data[7:0]}` 的 16 位 RAM 字（slice 切换时 epoch 自增），
  可彻底移除 2048 路有效位译码器；需生成 2048×16 宏并重跑差分与签核。

## 6. 限制与未覆盖

- 按用户指示**未做整机**综合；未覆盖的单元类型（line_store、
  substream_mux、pixel_frontend）仍只有 Verilator 差分结论。
- 本次为单配置（rgb444 8bpc CBR）试点；native/SIMPLE422 配置未做综合。
- 存储器分流：`mode_commit` 试点仍为全 FF 映射；`dsce_pqr.predictions`
  已用 OpenRAM 2048×8 1rw1r 宏完成映射验证（第 4 节）。其余模块的 SDP
  缓存需逐个确认宏几何/端口可覆盖后再映射。
- OpenRAM 宏：**DRC 0 违例、KLayout LVS match 已完成**（见 4.4）；
  但 **2048×8 宏 liberty 仍为解析延迟模型**，2048 深 SPICE 特征化本机不可行
  （单瞬态 >30 min、强制 KLU 后 >10 min），其 SPICE 时序为 **LIMITED**；
  16×8 宏的 SPICE+DRC+LVS 仅用于验证工具链可用性。
- 无布线/SPEF/时钟树：时序为理想互连 STA，不构成 signoff。
- **无 Pre-CTS STA**：G7 = `NOT_RUN`（`physical/` 为空），本报告不含任何
  floorplan/CTS/布线/SPEF/propagated-clock 结果。
- **无 SDC / STA 脚本入库**：时序约束只存在于运行目录 `sta.tcl`
  （10 ns、I/O delay 2 ns、load 0.02），仓库内既无 `.sdc` 也无 `.tcl`；
  复现需按第 7 节从运行目录取脚本，或先补仓库内约束文件。
- **时钟目标不一致**：判定 10 ns vs ABC `-D 8000`（8 ns）；与 9 月版 4 ns、
  11 月版 10 ns 亦不统一。面积与时序数字不可跨版本直接比较。
- G5 最终矩阵已为 **83/83 PASS**（`reports/G5-final-matrix.json`）；首轮 SIMPLE422
  与 native420 定向失败已修复并完整重跑。该结论不替代综合/STA；SIMPLE422 首轮
  参考 observer 风险仍保留在 G5 报告中。

## 7. 复现入口

```bash
# 1) 扁平化（仅综合使用；需冻结配置包）
RUN_ROOT=/home/zys/devdisk/dsce-runs python3 scripts/g6_flatten.py \
  --config-package <run>/config/dsce_case_config_pkg.sv \
  --out-dir $RUN_ROOT/G6/flat-rtl --refresh

# 2) 关键模块 elaborate（示例）
cd $RUN_ROOT/G6/flat-rtl
yosys -p "read_slang --top dsce_mode_commit --std 1800-2017 \
  --unroll-limit 32768 -I rtl -I user \
  rtl/dsce_dsce_frame_package.sv rtl/dsce_case_config_pkg.sv \
  rtl/direct_leaves.sv rtl/dsce_mode_commit.sv; \
  hierarchy -top dsce_mode_commit; proc; opt -fast; stat"

# 3) mode_commit 综合 + STA
#    见 /home/zys/devdisk/dsce-runs/G6/synth/mode_commit/{synth2.log,sta.tcl}

# 4) OpenRAM 宏生成（需外部源码与 venv，见 4.1/4.2）
#    cd <OpenRAM-stable> && OPENRAM_HOME=$PWD/compiler OPENRAM_TECH=$PWD/technology \
#      <venv>/bin/python sram_compiler.py synth/memlib/openram_cfg_2048x8_1rw1r.py

# 5) pqr RAM 映射综合 + STA（与 FF 对照）
#    证据：/home/zys/devdisk/dsce-runs/G6/synth/{pqr_ram,pqr_ff}
#    关键命令：
#    memory_dff; memory_collect; opt_mem;
#    select -set big dsce_pqr/predictions; setattr -set ram_style "block" @big;
#    memory_libmap -lib synth/memlib/dsc_sram_2048x8_1rw1r.txt \
#      -no-auto-block -no-auto-distributed;
#    techmap -map synth/memlib/dsc_sram_2048x8_1rw1r_map.v;
#    memory_map; opt -full; techmap; opt -full;
#    dfflibmap -liberty <Nangate45>; abc -liberty <Nangate45>;
#    stat; write_verilog -noattr pqr_ram_mapped.v
#    OpenSTA 需同时 read_liberty 宏 liberty 并 read_lef 宏 LEF。

# 6) 约束 ABC 时序优化流（第 5 节）
#    wreduce; alumacc; peepopt; opt -full; ...;
#    abc -liberty <Nangate45> -constr synth/memlib/abc_nangate.constr -D 8000;
#    opt -fast; clean; write_verilog -noattr <netlist>.v
#    证据：/home/zys/devdisk/dsce-runs/G6/synth/{pqr_ram_d,pqr_ff_opt,mode_commit_opt}

# 7) 汇总当前 G6 闭环证据（生成 reports/G6-closure.json 与 G6-evidence-manifest.json）
RUN_ROOT=/tmp/dsce-v2 python3 scripts/g6_collect.py \
  --closure-root /home/zys/devdisk/dsce-runs/G6/closure
```

## 8. RTL 规范化后的差分回归

为让 slang 前端可用，本轮对用户 RTL 做了语义等价的规范化
（`ich_impl` 声明前移、`mode_commit` while→32 次 for、`slice_ctrl`/
`substream_mux` 运行期上界改常量上界+guard、数据通延迟模块 payload 类型
宏）。已在 `base-rgb444-8bpc-cbr` 上重跑完整 Verilator 差分：

- DSC、PPS、reconstruction：PASS；
- 逐通道：271,922 条参考事件 / 271,922 条 RTL 事件，**0 失配**；
- reconstruction 逐拍：18,432 事件，**0 失配**。
