# G6 综合后时序收敛记录

另见 [250 MHz 复测](G6-250MHz/README.md)。现有网表 4 ns setup 未通过，原 10 ns 验收仍有效。

## 2026-12-15 · 紧凑双核 FULL_TOP 通过

源版本 `42874e3`。本轮更新 substream_mux 的字级写入、ICH 中心值预计算和
mode_commit 的最大误差归约。保留 32 位计数器和原有外部协议。
10 ns 时钟、2 ns I/O、20 fF、Nangate45 TT，理想连线，同步复位参与时序检查。
仅两个 substream_mux 使用 direct_nf 映射，其余 176 个模块沿用基线配置。

| 网表 | setup WNS (ns) | hold WNS (ns) | DRV | 未约束端点 |
|---|---:|---:|---:|---:|
| 原始合并 | +0.100286 | +0.087196 | 5,995 | 64 |
| 加 5,988 个驱动缓冲器及 17 个复位缓冲器 | +1.507774 | +0.087197 | 0 | 64 |
| 再为 64 个常量输出配置固定电平和缓冲 | +1.507774 | +0.087197 | 0 | 0 |

三组 setup 和 hold TNS 均为零。最终网表 6,698,769 个单元，564,579 个 DFF，
0 个 SRAM 宏。RTL 回归 58 项功能、24 项背压、1 项复位均通过。
固定 96×64 RGB444 8bpc CBR 门级用例接收 18,432 个样本，
6,276 字节 DSC 完全匹配，状态完成事件零基周期 5,617,437。

- [STA 结果](G6-compact-final/isolate-ties/result.json)及[网表来源](G6-compact-final/isolate-ties/source.json)
- [门级回放](G6-compact-final/gate-01/result.json)及[运行输出](G6-compact-final/gate-01/sim.txt)
- [联合验收报告](G6-compact-final/gate-01/sta_with_oracle.json)

报告已移除本机目录前缀，并重新计算归档文件间的哈希。外部工具、测试输入和
网表路径仅标记来源。快照保留 RTL 与 Chronon 构建入口，未附带完整综合环境或网表。
G7 仍需冻结工艺视图和 RC 规则，核准面积、功耗、端口及固定电平单元布放。
双宏对照配置另需核实 SRAM 表征与冲突语义。以下为历史阶段记录。

## 2026-12-14 · M12–M14 增量综合

设计提交 `1a6bcb5`。配置仍为 RGB444 8bpc CBR、双核 96×64。
在下文紧凑 PQR 的前端和 G5 命令中同时加 `--compact-line-store` 即可复现。
两个开关独立，独立 line_store 默认仍接受地址 4110，拒绝 4111。

| 全顶层映射前 | 可写 RAM 位 | ROM 位 | 独立 FF 位 |
|---|---:|---:|---:|
| 紧凑 PQR | 1,611,902 | 1,920 | 65,403 |
| 再收窄当前行 | 571,518 | 1,920 | 32,891 |

- 178 个模块中仅两个 line_store 的 RTLIL 和桩发生变化。两者及引用桩的顶层
  重新统计，其余按模块与依赖桩内容复用。每核当前行与有效位从四组 4111 项
  改为四组 47 项，保留 32 位样本。ICH、BP 按带填充行宽读取，PQR 由分组位置、
  邻域及预测距离决定地址，mode_commit 由重建位置和覆盖索引写入。
  在 Verilator 监测三路读和一路写的所有握手地址。8 项重放断言均未触发，
  输出逐文件与基线一致。非声明域未证明，独立 3 项边界回归通过。
- 映射前 c0 的 Yosys `ltp -noff` 逻辑级数为 line_store 13、pixel_frontend 13、
  PQR 22。单网最大输入引脚连接数分别为 1269、1512、4097，包含宽端口。
  这些是筛查值。映射后按真实时序路径与电容判定。
- 紧凑模式只在 PQR 跳过宏映射，合并及 STA 均要求 PQR 宏数量为零。原模式仍要求
  两个宏。合并结构审计流式保留端口、层次引用、顶层单元、通用单元、宏和残余
  进程信息，避免再次展开整份标准单元清单。G5/G6 单元测试 111 项通过。
- lab 目录 `~/dsce-runs/G6/full-top/m12-1a6bcb5`。前端通过，缓存命中
  169/178。单 worker 队列 `g6-m14-1a6bcb5.service` 依次处理 line_store、
  pixel_frontend、substream_mux、PQR 各两个实例和顶层，随后全量缓存复核、
  FULL_TOP 合并和 STA。内存上限 50 GiB、交换上限 2 GiB。查看 `queue.log`、
  各 `map-*/worker.log` 和 `all/sta/result.json`。
- 两个 line_store 均映射通过，各 59,286 个单元，分别用时 13.04、12.90 秒，
  峰值 RSS 约 286 MiB。旧配置各 3,845,351 单元。c0 独立 setup WNS +5.54 ns、
  hold +0.10 ns，TNS 均为零。四个输出共用 INV_X1，80 fF 超过 60.73 fF。
  对独立网表运行 `g6_drv_resize.py --target line_store_compact` 将该单元替换为
  INV_X4 后结构比较及 SAT 通过，setup +5.67 ns、hold +0.10 ns、DRV 0。
  OpenSTA 的 minperiod 报告为 0、fmax 为 inf，不能用于频率推算。真实寄存器间
  setup 最差 slack +9.183828 ns。独立调整没有写入集成缓存。
- pixel_frontend c0 映射为 749,976 个单元，用时 237.66 秒，峰值 RSS
  2,340,660 KiB。独立 setup WNS +4.94 ns、hold +0.10 ns，两项 TNS 均为 0，
  DRV 0，check_setup 为空。寄存器间最差 setup slack +8.584237 ns。
  原版在 ABC 超过九小时后由操作员停止，无法计算完整加速比。
- FULL_TOP STA 尚未取得，G6 未通过，G7 不准入。此前的停止记录仅指旧队列。

## 2026-12-14 · 全顶层存储位数

按本轮验收要求，已终止 lab 的 `g6-serial-e5c1b5a.service` 和本机单模块映射。
lab 停止时第一个像素实例仍在 ABC，cgroup OOM 为零。下表来自独立的
Yosys 前端审计，流程止于 `memory_dff / memory_collect / opt_mem`，
没有运行 `memory_map`、ABC 或 STA。G6 的 10 ns 时序结论仍待验证。

配置为 RGB444 8bpc CBR、96×64、双核、内部行宽 32。基线为 `e5c1b5a`。
三组前端均有 178 个模块，0 算法黑盒。对相同的专用模块只计一次，
在复用统计前核对该模块的 RTLIL 及依赖桩。默认版替换四个实例，
紧凑版再替换两个 PQR。原始运行目录为 `.tmp/local-g6/`。

| 配置 | 可写 RAM 位 | ROM 位 | 独立 FF 位 |
|---|---:|---:|---:|
| 基线 | 1,955,958 | 1,920 | 69,505 |
| 默认版 | 1,644,670 | 1,920 | 69,301 |
| 紧凑 PQR | 1,611,902 | 1,920 | 65,403 |

紧凑版相对基线减少 344,056 位可写 RAM 和 4,102 位独立 FF。
所有模块均完成统计。顶层依赖桩发生变化时单独重跑顶层统计。

每个 `$mem_v2` 按 WIDTH × SIZE 统计，有写端口的计为 RAM，其余计为 ROM。
FF 取独立触发器单元的 WIDTH 之和。已合入存储的读寄存器不再另计。
这些数字描述 RTL 推断的位数。多读写端口、分块、复制、宏利用率及后续
RAM 展开都会影响实际面积和物理位数。

- 每个像素前端的原始缓存由 18,432 × 16 位变为 192 × 768 位，读口由
  126 降至 1，按分量局部写。RGB 行起点由 slice_ctrl 按切片宽度对齐。
  非整列切片及需要色度滤波的配置仍按标量寻址。输入按配置位深存储，
  只覆盖该位深允许的样本范围。YCoCg 保留额外色度位，16 位输入沿用舍入规则。
- 每个 line_store 的上一行缓存由 6,016 位变为 1,692 位。取行缓冲深度
  和各有效分量深度的最大值，足以容纳量化后左移的样本。当前行完整地址
  与写入语义不变，单实例 `curr_mem` 仍占 526,208 位，是后续优化重点。
- 默认配置沿用两个 2048×8 PQR 预测表。可选 `--compact-pqr` 使用
  `ceil(MODEL_INTERNAL_WIDTH / 3)` 项寄存器。唯一写端 BP 在行宽内按
  `hpos / 3` 编号，读端使用同样分组。每核只有 11 个 8 位值和 11 个有效位，
  所以节省两份 16,384 位预测 RAM 的同时，PQR 独立 FF 也由 2,450 降至 501。
  此配置仅用于整机资源评估和仿真，不能套用原双宏网表的验收结论。

### 功能检查

默认与紧凑版均在 `verif/g5-regression-subset-v1.txt` 的八项场景上
重新编译、执行 RTL，与基线 `bp-replay` 输出逐文件比较，均为 8/8 一致。
紧凑版另跑 RGB444 8bpc CBR 独立 G5 整机单例并通过，未重跑完整 83 项。
三种格式的行存储定向测试及 109 项 G5/G6 单元测试通过。
实现提交为 `8d3cd77`、`80f0973` 和 `6f6f1c5`。

### 复现

在仓库根目录执行，P 指向上述配置包，R 为新工作目录。去掉两处
`--compact-pqr` 即可测试默认版。基线比较可在 `e5c1b5a` 运行原版
`--full-top` 前端，再用新版审计脚本读取其 split 清单。

```bash
python3 scripts/g6_map_hierarchy.py --full-top --compact-pqr \
  --config-package "$P" --run-dir "$R/front"
python3 scripts/g6_memory_audit.py --all \
  --split-manifest "$R/front/split/manifest.json" --run-dir "$R/storage"
python3 scripts/g5_matrix.py --compact-pqr --execute --prune-builds \
  --subset verif/g5-regression-subset-v1.txt --run-dir "$R/subset"
```

## 2026-12-13 · 分支复核与决策

保留 `m6-by-deepseek` 继续综合验证。**G6 尚未通过，G7 暂不准入。**
比较点为 `ich-m6-status-contract` 的 `0738dbb` 和当前分支设计提交 `e5c1b5a`。
后者包含前者，增加四个提交，改动涉及四个 RTL 模块、两个 TB 文件、
Chronon、子 C 和本报告。M7 的输入计数、slice 控制和 STA 入口两侧共有。
`712fdfc` 的 8/8 证据对应恢复校验和的中间版本，不能直接沿用。

### 跨分支功能差分

- 基线使用本机 `g5-m7b` 的 8/8 G5 结果。同步更新 Chronon、子 C 和三个存储模块
  的候选在修正失效的 TB 调试探针后，分批通过 8 个不同场景。再用收窄 BP 的
  RTL 重编译并重放全部 8 项，输出与该候选逐文件相同。`bp` 副本的 `rtl`、
  `chronon/full` 和 `subc` 均与 `e5c1b5a` 逐文件相同。当前检出源码另跑了
  RGB444 8bpc CBR 的完整 G5 单例，PASS 且输出与重放一致。
- 对比基线和最终重放的 `rtl/output` 文件集合及内容。1,622 个文件中 1,600 个
  完全相同，22 个 `ctrl-c*.events.tsv` 有差异。逐行核对全部变化，仅
  `R`、target 1、opcode 2 的第九列 `value1` 由非零 FNV 低 32 位变为 0。
  总计 1,690 条，RGB444 两例、YUV444、SIMPLE422、背压各 192 条，
  native420 和 native422 各 128 条，三次复位 474 条。周期号、其余字段、
  事务顺序、DSC 输出和重建不变。未修改 G5 比较器。
- 这是内部诊断语义变化。旧 Chronon 与新 RTL 混配会产生通道失配。
  `SC_LINE_ADVANCE` 发出提交后转入 `SC_BP_LINE`，该响应的 `value1` 不参与
  控制。子 C 仍支持独立校验。提交未写入样本时改用分量中点，避免读取未初始化
  数据。没有证明任意输入下新旧内部信号逐位等价。
- 只静态复查了已有 83 份配置包的容量边界。内部宽度均为 32，左右填充为 5 和 10，
  输入位深不超过 16，native420 为三分量，双平面目标最大为 3。
  BP 的读请求仅在索引小于 47 时发出，等待响应期间索引不变。
  配置检查不代表当前源码通过 83 项回归。本轮按交接要求停止完整矩阵调度。
- `python3 -m unittest discover -s tests` 通过 166 项。
  `bash synth/tests/g6_line_store.sh "$G5" "$R/line-store"` 覆盖 RGB444、
  native420 和 native422 的同拍写与提交、边缘填充、未写入中点、背压保持、
  4110/4111 地址边界、交替平面和初始化。三项均通过。变量见下文重放章节。

### 映射与时序

- CBR 下 `block_prediction` 每实例从历史的 3,354,544 个单元降至 51,486 个，
  含 7,143 个 DFF。独立 STA 的 setup WNS +2.68 ns、hold WNS +0.10 ns，
  两项 TNS 与 DRV 均为 0，面积 80,750 µm²。该面积包含按 FF 映射的行缓存。
- lab 的 `frontend2` 审计通过，178 个模块、167 个顶层单元、126 个 delay、
  0 算法黑盒。缓存审计命中 169 项，另有顶层和两个 BP 实例通过映射。
  两个 `line_store` 的端口和映射均通过，每个 3,845,351 个单元、545,939 个 DFF，
  峰值 RSS 各约 28.1 GiB，用时分别为 1:12:49 和 1:12:57。
  移除 FNV 后，大数组展开的面积与内存成本依然很高。
- 以上分散证据覆盖 174/178 项。剩余 `pixel_frontend` 和 `substream_mux` 各两个。
  2026-12-13 23:47 在 lab 启动 `g6-serial-e5c1b5a.service`，目录位于
  `~/dsce-runs/G6/full-top/m6-deepseek/serial-e5c1b5a`。cgroup 限制内存
  50 GiB、交换空间 2 GiB、CPU 400%，单 worker 串行复核缓存并补映射。
  仅在 workers 全部通过后执行 FULL_TOP merge，结构检查通过后再执行 STA。
  启动时可用内存 60 GiB，23:56 首个像素实例仍在优化，OOM 计数 0。
  未取得该次完整 workers、merge 和 STA 报告。
- 本机 OpenRAM 非解析表征在 1.1 V、25 °C 的首个工作点达到 480 秒探测时限，
  未得到可替换的 Liberty，分析模型仍为 LIMITED。

### G7 准入条件

1. 固定同一设计与配置，所有 worker 通过，FULL_TOP 合并后端口、层次、
   存储容量和映射单元符合契约。无算法黑盒、依赖桩、锁存器或残余进程。
   复核两个 PQR 宏，明确其余大数组的实现与资源预算。
2. 在统一 10 ns SDC 下完成全顶层综合后 STA。真实寄存器路径存在，
   setup 和 hold 的 WNS 均非负、TNS 均为零，无 DRV、漏约束或未约束端点。
3. 最终设计通过 83 项 G5 回归和映射功能验证，确认外部协议、复位、背压、
   稳态吞吐与内部字段契约。收集 SRAM 同址冲突语义及对应 PVT 的实测表征。
4. 冻结 PDK、标准单元与 SRAM 的 LEF/Liberty、RC 规则、PVT、I/O 约束，
   核准寄存器与宏的面积、端口和功耗边界。布局、CTS、布线与 SPEF 留在 G7。

## M6.3 到 M7

接手基线为 `524f3d4`。在本机重建了 Stage B 前端，175 个模块、167 个顶层单元、
33 个算法实例、126 条 delay、6 个算法黑盒，契约检查通过。本地历史缓存只复用
148/172 个 worker，均为内容等价命中，另外 24 个缺失。Stage B 没有完成 merge
和 STA，不能给出相对 Stage A 的端点差分。

以下实测使用同一 RGB444 8 bpc CBR 配置、Nangate45 typical 1.1 V / 25 °C、
10 ns、2 ns 输入输出延迟、20 fF 输出负载、理想互连。运行目录位于
`.tmp/local-g6/`。表中为 post-synthesis STA，面积单位 µm²，时间单位 ns。

| 范围与运行目录 | Setup WNS / TNS | Hold WNS / TNS | DRV | 面积 |
|---|---:|---:|---:|---:|
| frame_input 原版 frame-base | −9.21 / −289.64 | +0.12 / 0 | 0 | 3,988 |
| frame_input 计数器 frame-next | +5.85 / 0 | +0.09 / 0 | 0 | 423 |
| 原版通道边界 bound2-base | −7.30 / −1681.99 | +0.09 / 0 | 0 | 10,183 |
| 新版通道边界 bound2-next | +7.29 / 0 | +0.09 / 0 | 0 | 6,618 |
| slice_ctrl 块长优化 slice-next | −8.21 / −300.82 | +0.10 / 0 | 341 | 22,436 |
| 加上编号收窄 slice-grid | +6.03 / 0 | +0.10 / 0 | 312 | 17,949 |
| 加上输出缓冲 slice-buf | +6.03 / 0 | +0.10 / 0 | 3 | 19,989 |
| 加上驱动调整 slice-resize2 | +6.03 / 0 | +0.10 / 0 | 0 | 19,999 |

- `frame_input` 仅在握手成功时递增分量、列、行。真实 fanout 和 channel_003、
  channel_067、channel_130 组成的边界复现了 Stage A 的最差路径
  `frame_input/_5982_ → channel_003/_2242_`，原始 slack −7.303628 ns。
  新旧边界均无未约束端点。早期仅接像素通道的试验把常量 task_port_rdy 暴露为
  顶层输出，留下一个未约束端点，已通过接回实际配置通道解决。
- `slice_ctrl` 在 CBR 下直接发送固定块长。VBR 在接受 RC 事件时累加，按有效
  前缀读取历史，末项包含同拍尾项。配置固定为 CBR 时，VBR 求和链会被消去，
  因此表中改善不能外推到 VBR。另将 slice 编号收窄至能覆盖最后一次 +2 的位宽。
  映射后两个核心分别为 11,702 和 11,950 个单元。独立模块的缓冲与三个
  NOR4_X1 → NOR4_X4 替换仅应用于独立网表，后者通过结构比较和局部 SAT。
  首次结构比较发现 14 个悬空别名仅在优化后清理，改为对两侧先统一清理再比较。
- 定向测试覆盖两种模式各 18,432 个分量、输入气泡、背压、中途复位、帧尾停发、
  VBR 同拍尾项、4096 项容量边界和清空后重用。测试直接调用块长任务，
  整机握手由 G5 另验。未做全顶层门级功能仿真。

## 重放

从仓库根目录执行。G5 指向已导出的完整矩阵目录，R 应是新的运行目录。
本机使用的配置与下列矩阵配置只在源目录注释上存在差异。

```bash
export RUN_ROOT=$PWD/.tmp/replay
G5=$HOME/devdisk/dsce-runs/G5/matrix-83-full
R=$RUN_ROOT/G6
P=$G5/runs/functional--base-rgb444-8bpc-cbr/config/dsce_case_config_pkg.sv
bash synth/tests/g6_m7.sh "$G5" "$R/directed"
for unit in frame_input slice_ctrl block_prediction; do
  python3 scripts/g6_synth.py --target "$unit" --config-package "$P" --run-dir "$R/$unit"
done
python3 scripts/g6_drv_resize.py --target slice_ctrl --src-run "$R/slice_ctrl" --out-run "$R/sized"
python3 scripts/g6_map_hierarchy.py --config-package "$P" --run-dir "$R/frontend"
python3 scripts/g6_mode_commit_boundary.py --frame-input-netlist "$R/frame_input/frame_input.v" \
  --split-manifest "$R/frontend/split/manifest.json" --run-dir "$R/boundary"
```

## M8 和 M9 的验证范围

- `pixel_frontend` 原版在 slang 的 statements.h 断言失败。改为按配置限制行缓存，
  将原始输入存为一维 16 位样本数组。原有可达路径从原始样本直接生成当前行，
  整帧 prepared 数组只被写入和调试读取。删除这份副本及不可达状态后保留原握手。
- `line_store` 原版读入超时（240 s）。当前行保留 4 × 4111 地址，复位仅清有效位。
  前一行按实际带填充宽度存储，以整平面为单位标记有效性。未写入的当前行样本
  在提交时也使用与 Chronon 一致的中点。opcode 2 的内部响应 `value1` 改为 0，
  原先的 FNV 校验值未被 slice_ctrl 消费。子 C 仅在提供 checksum 指针时计算它，
  独立差分驱动仍校验完整 64 位值。
- `substream_mux` 原版在 PROC_DLATCH 达到探测内存上限。post-mux 缓冲按字节写入，
  已写前缀之外返回零。余额和语法元素 FIFO 使用线性地址，余额写入从 task
  移到时钟进程。去掉从不读取的 shifter 数据副本，保留指针、占用和错误判断。
- 使用 `--full-top` 时，前端和合并均显式清空算法黑盒列表。STA 从已审计的
  merge 继承范围，要求无依赖桩、端口一致、两个 PQR SRAM。未知目标不再默认为
  全顶层。保留默认 PARTIAL_TOP 的三类黑盒，直至两个实例均通过映射和集成验证。

### 映射前存储审计

对 FULL_TOP 切出的六个实例逐个执行与正式 worker 相同的 Yosys 流程，停在
`memory_dff; memory_collect; opt_mem`。同类两个实例的结果一致。
表中是逻辑读写端口，包含并行分片、不同条件下的访问，不能直接当成物理宏端口。

| 存储 | 深度 × 位宽 | 读 / 写 |
|---|---:|---:|
| pf_raw | 18432 × 16 | 126 / 1 |
| pf_orig | 4 × 1344 | 3 / 502 |
| curr_mem | 16444 × 32 | 99 / 1 |
| prev_mem | 4 × 1504 | 3 / 141 |
| mux_balance_mem | 11968 × 1 | 144 / 128 |
| mux_se_size_mem | 2656 × 1 | 24 / 24 |
| mux_postmux_mem | 1088 × 8 | 8 / 18 |
| mux_row_band 和 mux_row_position 各自 | 32 × 32 | 1 / 1 |

现有 2048×8 1RW1R 适配器只覆盖 PQR。其余大数组尚需做存储分组、访存调度
及相应周期验证。直接调用通用 `memory_map` 会把这些数组展开成寄存器和选择树。
本轮未以这种方式替代 SRAM。先用下列命令复核真实需求，运行时间主要在
line_store 和 substream_mux 的优化阶段。

```bash
python3 scripts/g6_map_hierarchy.py --full-top --config-package "$P" --run-dir "$R/full"
python3 scripts/g6_memory_audit.py --split-manifest "$R/full/split/manifest.json" \
  --module dsce_pixel_frontend --module dsce_line_store --module dsce_substream_mux \
  --run-dir "$R/memory"
```

正式合并时使用 `--action merge --full-top`，随后用同一目录执行 `--action sta`。
将该目录传给 `g6_collect.py --full-run` 汇总。仅完成前端不会产生 FULL_TOP STA 结论。

## 历史记录 · M8/M9 候选接手验证（2026-12-13，分支 `m6-by-deepseek`）

上一轮的 M8/M9 改动只存在于 `.tmp/local-g6/candidate/`，未提交。接手后已把
三个模块实现和对应的 TB 调试口对齐提交为 `d019fe1`，并把候选正式落到
`rtl/arch2code/user/`。验证使用 lab（单进程上限 56 GB），运行根
`lab:~/dsce-runs/G6/full-top/m6-deepseek/`。

### G5 通道失配与修正

- 首次单 case `functional--base-rgb444-8bpc-cbr`：DSC、重建、PPS、PQR 重复
  和 recon 逐拍均 PASS，但 `channel_trace` 有 **192** 条失配，全部是
  `line_store` opcode 2 响应的 `value1`：Chronon 为 FNV 校验值
  （例如 2713225827），候选 RTL 为 0。
- 候选删除 FNV 的前提是“slice_ctrl 不消费”，但 G5 逐通道比较把该字段当作
  冻结接口的一部分；因此按契约优先恢复 FNV 计算（`b49ad01`），没有修改
  比较器或参考模型。
- 修正后单 case 完全 PASS；固定 8 项回归子集
  （`verif/g5-regression-subset-v1.txt`）**8/8 PASS**，覆盖 RGB444 8/16bpc、
  YUV444 12bpc、native420/422、SIMPLE422 directed、背压和 triple-reset。

### FULL_TOP 前端与 worker 状态

- `g6_map_hierarchy.py --full-top` 前端 PASS：**178 modules、167 顶层单元、
  0 黑盒、126 delay**，审计与契约均 PASS，峰值约 0.7 GB。
- 全量 worker 缓存审计（178 项）：**168 项 `HIT_EQUIVALENT`**（内容一致、
  仅 split 路径编号变化），10 项需要重映射：顶层、M7 改动的 `frame_input`
  和两个 `slice_ctrl`，以及 M8 的六个实例。
- 已完成映射：顶层、`frame_input`、`slice_ctrl` c0/c1。
- `line_store` c0 正在映射：`memory_map` 后进入 ABC 时约 37 GB、约 40 分钟；
  `pixel_frontend` 单实例约 22 GB，`substream_mux` 单实例约 19 GB。
  由于两个 `line_store` 或 `line_store`+`pixel_frontend` 并发会超过 56 GB，
  按上限纪律杀掉并排队重跑（pixel c0/c1、line_store c1、substream c0/c1
  当前为 ERROR/MISS，需单独补映射）。
- 统计口径更正：上一轮的 “六个实例逐个执行” 是映射前存储端口审计
  （`g6_memory_audit.py`），不是正式 worker 综合；`full-light/workers.json`
  只包含 16 个轻量模块，不能当作六实例已通过的证据。

### 映射前存储端口（full-top 审计）

- `pf_raw` 18432×16、126 读 / 1 写；`pf_orig` 4×1344、3 读 / 502 写；
  `curr_mem` 16444×32、99 读 / 1 写；`prev_mem` 4×1504、3 读 / 141 写；
  `mux_balance_mem` 11968×1、144 读 / 128 写；`mux_se_size_mem` 2656×1、
  24/24；`mux_postmux_mem` 1088×8、8 读 / 18 写。
- 这些端口数说明当前 RTL 仍以 FF 展开（`memory_map`）实现大数组，
  真实 SRAM 化需要存储分组和访存调度；本轮没有用通用 `memory_map`
  掩盖这一需求，也没有把 FF 展开写成 SRAM 通过。

### 712fdfc 阶段结论

- M8/M9 候选的功能证据：单 case 与 8 项子集 PASS；FULL_TOP 前端与 0 黑盒
  结构 PASS。
- **FULL_TOP worker 未齐、merge/STA 未运行**；`line_store` 单实例映射已是
  数十分钟/40 GB 量级，全部实例按 56 GB 上限串行补映射后才有合并条件。
- 未执行任何 false path、比较器放宽或黑盒回退。
