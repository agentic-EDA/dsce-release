# 减少输入行槽和 SRAM 分配浪费

四带版沿用 24 个切片引擎，每片处理 320×8，像素格式为 RGB444、8 bpc、8 bpp CBR。对照[上一版](rows.md)，本轮把四个工作单元的输入槽放在一起调度，再将原图和重建行重新分配给 256×8 位单端口 R6 宏。三类存储合计节省 **462 个宏，约 3.3005 mm²**。其中 270 个来自共享输入槽，72 个来自原图，120 个来自色度高位打包。

| 配置 | 原宏数 → 新宏数 | 宏面积 mm² | 逻辑阵列容量 KiB | 宏分配容量 KiB |
|---|---:|---:|---:|---:|
| 水平，6 个引擎 | 189 → **141** | 1.3502 → **1.0073** | 29.0625 → 29.25 | 47.25 → 35.25 |
| 四带，24 个引擎 | 1,188 → **726** | 8.4869 → **5.1864** | 206.25 → 150.75 | 297 → 181.5 |

[上一版宏清单](evidence/rows/r6.csv)和[当前宏清单](evidence/packed/r6.csv)由 Yosys 0.68+118 与 slang 展开 RTL 后逐个核对。面积按 [R6 LEF](https://github.com/agentic-EDA/chronon_dsce/blob/eca3922/sram/r6/dsce_sram_256x8_1rw.lef) 的 60.05 × 118.965 µm 外形计算。这里只统计输入、原图和重建行，不含子流复用、其他 FIFO、标准单元和布线留白。

## 存储组织

| 用途 | 每个存储器深度 × 位宽 | [水平数量](evidence/packed/banks1.csv) | [四带数量](evidence/packed/banks4.csv) | 四带宏数 |
|---|---|---:|---:|---:|
| 输入行槽 | 640 × 24 | 3 | 30 | 270 |
| 两行原图 | 640 × 24 | 6 | 24 | 216 |
| 重建 Y、Co、Cg 低八位 | 640 × 8 | 18 | 72 | 216 |
| 重建 Co、Cg 第九位 | 256 × 6 | 6 | 24 | 24 |

Yosys 的逻辑阵列各有一个读端和一个写端。地址选择与握手仲裁保证同一阵列每拍只读或只写，宏实现使用单个物理端口。最大数据位宽仍是 24 bit。

### 四个工作单元共享输入行槽

原四带版的每个工作单元为三个水平切片对各留五个行槽，共 60 个。像素按光栅顺序到达，同一时刻只有一个工作单元接收新像素。其他单元编码时，空闲槽可以提前归还。[新的行槽分配逻辑](../rtl/arch2code/user/runtime_pool.svh)为三个水平位置各建一个十槽池，输入缓存从 112.5 降至 56.25 KiB。十槽是本轮实测的容量，未证明它是满足吞吐预算的最小值。

```mermaid
flowchart LR
    X[24 位像素] --> S[按横坐标选三个池之一]
    S --> A[首像素锁定空槽]
    A --> B[末个有效像素到达后发布行号和归属]
    B --> C[按工作单元和带内行号匹配]
    C --> D[同步读出并保持到三个分量均被接收]
    D --> E[整行传送结束归还行槽]
    E --> A
```

写入期间，即使输入暂停，行槽选择也保持不变。上一带同一工作单元的同号行未释放时，下一带不能复用这个标签。多个单元可同时从不同槽读数据。无空槽时允许反压上游。每槽的两位归属和三位行号用局部寄存器保存，避免把小型标签表推断成 10 读 10 写的 RAM。水平版仍采用每对一个固定行槽。

### 原图用三页代替四页

[像素前端](../rtl/arch2code/user/pixel_frontend_impl.svh)原来每个切片用两个 320×24 位阵列，每行都要向上取整到两页，每页三个字节通道。现在把两行放进同一片 640×24 位地址空间，页数从四降到三，每片从 12 个宏减到 9 个。R、G 分量先暂存在寄存器，收到 B 时写入完整像素。这一拍优先写，其余拍处理读请求。正在返回的读数据有独立寄存器，避免消费端停顿时被覆盖。

### 两个色度分量的第九位放在一起

[重建行](../rtl/arch2code/user/line_store_rows.svh)原来按 8、9、9 位各自分配字节通道，每个 9 位样本都浪费 7 位。新实现把三个分量的低八位分别存储。第九位按每组三个像素、每像素两个色度分量打包，一组只需 6 位。每行有 107 组，最高地址位区分两行，低七位选择组号。一片 256×8 位宏容纳这两行的高位。每个切片的重建行从 15 个宏降到 10 个。

对列号 `x`，组号为 `(171 × x) >> 9`，组内位置为 `(x + 组号) mod 4`。因为 3 × 171 = 512 + 1，在 0～319 的范围内向下取整与除以 3 一致。组内两分量的写回只替换一个高位。普通写回与 ICH、中点覆盖均在进入下一组前完成，因此同组已写位可保留在六位寄存器中，后续覆盖无需先读 SRAM。

[Yosys SAT 检查](../tests/runtime/prove_chroma.py)从实际 RTL 提取组合表达式，用除法、取余和逐位更新为参照，覆盖所有合法列、两个页号、两种高位值和任意原六位数据。跨周期顺序由仿真断言检查，包括写回组号单调、当前行先写后读、发布前覆盖整行。末组只有两个可见像素。显式保留每页 128 个组地址，使逻辑阵列比精确存满 640 个色度对多 256 bit，水平版因此多 0.1875 KiB。

## 面积与时序如何比较

[外围逻辑映射](evidence/packed/cells.csv)在两个版本中都保留 R6 实例。Yosys / ABC 按 Nangate45 典型角标准单元库映射，目标 4 ns、负载 20 fF。适配层把 12 套切片对引擎当作黑盒，保留行槽控制、输入读取、宏选通、数据选择和输出排序。另将每对中左右两套像素前端和重建行分别展开，逐个映射，按 12 对计数。脚本校验黑盒数量和所有标准单元的 Liberty 面积。

| 四带版被测范围 | 上一版 mm² | 本版 mm² | 变化 mm² |
|---|---:|---:|---:|
| 适配层逻辑 | 0.01976 | 0.02087 | +0.00111 |
| 原图前端逻辑 | 0.11448 | 0.11286 | −0.00162 |
| 重建行逻辑 | 0.02767 | 0.03499 | +0.00732 |
| 标准单元小计 | 0.16192 | 0.16872 | +0.00680 |
| R6 宏 | 8.48689 | 5.18643 | −3.30046 |
| **合计** | **8.64881** | **5.35515** | **−3.29366** |

这部分面积减少 **38.08%**。新增逻辑约占宏面积节省量的 0.21%。结果使用映射后的单元面积与宏外形，不含模式提交、PQR、熵编码等其他模块，也未计入布局布线。参考设计 [chronon_dsce](https://github.com/agentic-EDA/chronon_dsce/blob/eca3922/README.md) 总共使用 226 个相同规格的宏，实例面积为 2.7311 mm²。本设计四带版仅行存储就使用参考设计全部宏数的 3.21 倍。进一步缩小面积仍需提高单个切片引擎吞吐，减少并行复制的数量。

作为独立的时序诊断，下面将存储也映射为标准单元。Yosys / ABC 使用 Nangate45 典型角，OpenROAD 进行布局前缓冲修复，OpenSTA 采用 4 ns 周期、输入输出各 2 ns、负载 20 fF、无时序例外。同一网表额外加入 0.5 ns 建立不确定度。该实验与上面的 R6 实现分别计量，面积不能相加。

| 模块 | 修复后面积 µm² | 建立裕量 ns | 保持裕量 ns | 寄存器间建立 ns | 额外预留后 ns |
|---|---:|---:|---:|---:|---:|
| 原图前端 | 145,638 → 145,061 | −1.546 | +0.083 | +2.199 | −2.046 |
| 重建行 | 157,752 → 160,321 | −0.326 | +0.092 | +2.377 | −0.826 |

[映射面积](evidence/packed/area.csv)、[原始时序](evidence/packed/timing.csv)和[修复后时序](evidence/packed/margin.csv)均为单实例。与[原版](evidence/rows/margin.csv)相比，前端、重建行的接口建立裕量分别减少 0.022 和 0.003 ns。修复后未约束端点和电气违例均为零。接口仍有负裕量，不能据此判定整机 250 MHz 收敛。未运行详细布局布线。

## 吞吐和正确性

[Verilator 整帧记录](evidence/packed/parallel.csv)与[上一版](evidence/rows/parallel.csv)使用相同的帧输入和接收策略。每帧按 C Model 逐字节核对，检查末拍、停顿稳定性和完成状态。水平版在同一实例连续切换前三种分辨率。640×481 另启一个实例，并在输入端插入停顿。

| 配置 | 帧尺寸 | 原周期 | 新周期 | 输出字节 | 假设 250 MHz 的帧率 |
|---|---|---:|---:|---:|---:|
| 水平 | 640×480 | 5,901,972 | 5,902,466 | 307,332 | 42.36 fps |
| 水平 | 800×600 | 7,476,042 | 7,478,076 | 576,132 | 33.43 fps |
| 水平 | 1920×1080 | 13,699,649 | 13,701,995 | 2,073,732 | 18.25 fps |
| 水平 | 640×481 | 6,001,597 | 6,002,213 | 312,452 | 41.65 fps |
| 四带 | 1920×1080 | 3,488,824 | 3,493,697 | 2,073,732 | 71.56 fps |
| 四带 | 640×481 | 2,251,391 | 2,251,428 | 312,452 | 111.04 fps |

四带版 FHD 比上一版多用 4,873 拍，增加 0.14%。单帧周期比 250 MHz 下的 60 fps 预算少 16.15%，按这项工作量推算需要至少 209.62 MHz。测试允许暂停输入，未覆盖固定节拍且不能反压的视频源。

八项 640×8 短帧的[合计周期](evidence/packed/engine.csv)从 789,543 变为 789,834。增加的 291 拍来自原图读写仲裁。只合并原图的版本与再打包重建行的版本在相同输入下逐项周期一致。[平均行内组间隔](evidence/packed/cadence.csv)从 102.561 变为 102.604 拍。[控制器各阶段](evidence/packed/stages.csv)和[15 路事务](evidence/packed/transactions.csv)可分别复核，独立通道按握手顺序比较。常规、输出常开、内部停顿和中途复位重放均通过。R6 行为模型和推断阵列的短帧结果一致。

[传输压力测试](evidence/packed/transport.csv)用替代引擎核对一至四个工作单元、三种分辨率和长短输出停顿，共 24 项。该测试检查数据顺序、补边与反压。Verilator 5.051 的[告警](evidence/packed/warnings.csv)按内容匹配上一版，保留原有 33 条位宽扩展、45 条截断和 3 条多驱动提示。固定配置的 83 项 G5 未重跑，它使用另一条顶层路径。

## 复测

`SHORT`、`RUNTIME`、`EDGES` 分别指向短帧、整帧和边界向量目录，包含像素和 C Model 码流。`OUT` 为新目录。`R6_ROOT` 指向 [R6 来源版本](https://github.com/agentic-EDA/chronon_dsce/tree/eca3922)。复测本页使用 `DSCE_RUNTIME_FAST=0` 关闭[后续的组调度优化](tri.md)，四带配置每个水平位置有 10 个共享槽，其他配置保留固定行槽。设置 `DSCE_RUNTIME_PACKED=0` 可恢复上一版。单独设置 `DSCE_POOL_SLOTS=0` 关闭共享，`DSCE_DENSE_ORIG=0` 分开存原图两行，`DSCE_PACK_CHROMA=0` 分开存色度高位。

```bash
mkdir -p "$OUT"
export DSCE_RUNTIME_FAST=0
export DSCE_R6_MODEL="$R6_ROOT/rtl/dsce_sram_256x8_1rw.sv"
python3 tests/runtime/prove_chroma.py
bash tests/window/feedback.sh "$SHORT" packed
python3 tests/window/collect_vector.py "$SHORT" "$OUT" packed
DSCE_RUNTIME_ROWS=1 bash tests/runtime/stripe_stress.sh "$OUT" >"$OUT/transport.log" 2>&1

for n in 1 4; do
    export DSCE_RUNTIME_WORKERS=$n
    log="$OUT/horizontal.log"
    sizes=(640x480 800x600 1920x1080)
    pool=0
    if [[ $n == 4 ]]; then
        log="$OUT/four_bands.log"
        sizes=(1920x1080)
        pool=10
    fi
    bash tests/runtime/run.sh "$RUNTIME" "${sizes[@]}" >"$log" 2>&1
    DSCE_INPUT_GAPS=1 "$RUNTIME/obj/Vdsce_runtime" "$EDGES" 640x481 >>"$log" 2>&1
    mkdir -p "$OUT/$n"
    bash tests/runtime/run.sh "$OUT/$n" --memory
    python3 tests/runtime/check_banks.py "$OUT/$n/memories.il" --workers "$n" \
        --rows --dense --packed --pool "$pool" >"$OUT/banks$n.csv"
    bash tests/runtime/run.sh "$OUT/$n" --r6
done
python3 tests/runtime/check_r6.py "$R6_ROOT/sram/r6/dsce_sram_256x8_1rw.lef" \
    "$OUT/1/macros.txt" "$OUT/4/macros.txt" --dense --packed --pool 10 >"$OUT/r6.csv"
python3 tests/runtime/collect_feedback.py "$OUT" --rows
python3 tests/runtime/verify_packed.py
```

最后一条命令检查随仓库保存的汇总结果。若保留了上一版日志，可用 `python3 tests/runtime/compare_warnings.py --packed "$OLD" "$OUT"` 核对告警。去掉 `DSCE_R6_MODEL` 后可用推断阵列做功能仿真，此时跳过宏清单和面积检查。
