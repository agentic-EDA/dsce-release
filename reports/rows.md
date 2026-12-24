# 逐行送入像素，用单端口存储器保存原图和重建行

本文记录固定行槽版本。默认运行时脚本的存储组织和面积见[共享行槽与高位打包](packed.md)。

一帧 FHD 分成 6 列、135 个八行带。[上一版](feedback.md)为每个切片对保存两整带输入和一整带输出。以四带并行为例，十二个切片对仅在适配层就占用 420 KiB。把输入分配单位缩到一行，再从引擎直接选取输出，可以把这一项降到 **112.5 KiB**。各切片内部也去除了重复的重建行副本。

## FHD 下的容量与帧周期

[实测帧周期](evidence/rows/parallel.csv)包含帧头、数据收发、内部切换和排空。FHD 采用 RGB444、8 bpc、8 bpp CBR、320×8 切片。各版均逐字节匹配参考 C Model 的 2,073,732 字节。按 250 MHz 换算，60 fps 的单帧预算约 4,166,667 拍。

| 组织方式 | 并行切片引擎 | 适配层数据缓存 | FHD 拍数 | 假设 250 MHz 的帧率 |
|---|---:|---:|---:|---:|
| [原水平版](evidence/feedback/parallel.csv) | 6 | 105 KiB | 14,895,077 | 16.78 fps |
| 水平，每对一行 | 6 | 5.625 KiB | 13,699,649 | 18.25 fps |
| [原四带版](evidence/feedback/parallel.csv) | 24 | 420 KiB | 3,795,738 | 65.86 fps |
| 四带，每对四行 | 24 | 90 KiB | 4,182,619 | 59.77 fps |
| 四带，每对五行 | 24 | **112.5 KiB** | **3,488,824** | **71.66 fps** |

多带配置轮流接收完整的八行带。槽不足时，上游必须等本带释放空间，后面的工作单元也会推迟启动。每对增加一个行槽，共增加 22.5 KiB 逻辑容量和 108 个 R6 宏，单帧少用 693,795 拍。测试脚本据此为多带配置选用五槽，可用 `DSCE_ROW_PREFETCH=0` 切回四槽。相对原四带版，五槽版适配层数据缓存减少 73.21%，帧周期减少 8.09%。按单帧工作量推算，60 fps 至少需要 209.33 MHz。允许上游停顿，尚未验证恒定速率连续视频输入。

[参考设计 chronon_dsce](https://github.com/agentic-EDA/chronon_dsce/blob/eca3922/README.md)用两个编码引擎处理 960×60 切片，297 MHz 下有连续三帧 FHD 零输入等待记录。其全部 226 个 R6 宏占 1.6145 mm²，含标准单元的实例面积为 2.7311 mm²。这里的四带版仅三类行存储就要 1,188 个同规格宏，数量为参考设计全部宏的 5.26 倍。压缩整带缓存后，复制 24 份切片数据通路的面积代价仍然很大。两边的切片、背压和时序约束不同，单帧周期不能直接代表同条件下的持续吞吐。

## 一行像素在硬件中怎么走

```mermaid
flowchart LR
    A[24 位 RGB 光栅输入] --> B[按带和横坐标分配行槽]
    B -->|本段有效像素到齐| C[向相邻两个切片顺序送入分量]
    C -->|最后一个像素的 B 分量送出| B
    C --> D[原图两行交替读写]
    D --> P[PQR]
    D --> I[颜色历史查找]
    D --> F[平坦度检测]
    P --> M[模式选择和提交]
    I --> M
    F --> M
    M --> L[写回三分量重建行]
    L -->|已发布行| P
    L --> I
    L --> Q[行末块预测]
    M --> E[熵编码与子流复用]
    E --> O[按带、行、切片列选择输出]
```

[适配层](../rtl/arch2code/user/runtime_rows.svh)按 640 像素划分一行，某段收齐即可送给对应的切片对。最右一段不足 640 像素时，读取地址停在末个有效像素。帧底缺行时生成灰色像素。写入端只能占用空槽，读出端送完三分量才释放，停顿期间槽内容和当前像素保持不变。单带配置每对一个槽，在 VGA 下只有一对工作，读写交叠计数为零。

[运行时顶层](../rtl/arch2code/user/dsce_runtime.sv)只发送一次帧头和 PPS。各引擎已有输出寄存器，顶层按顺序给当前切片返回就绪信号，跳过内部帧头及奇数列最后一个无效切片。外部停顿可逐级传回输入。最后一个有效字发出后，控制器继续接收内部填充数据，核对所有引擎的完成状态后才释放该带。

[像素前端](../rtl/arch2code/user/pixel_frontend_impl.svh)用两个同步单端口存储器交替保存当前行和下一行。对当前行的读请求按 PQR、ICH、平坦度的顺序仲裁，响应按请求方分别保持。[平坦度检测](../rtl/arch2code/user/flatness_impl.svh)分别计数已发请求和已收响应，允许提前发出后续地址。

[模式提交](../rtl/arch2code/user/mode_commit_impl.svh)计算下一组的左邻时，本组末个有效像素的三个普通 PQR 结果已到达，或在决策当拍到达。先选这些结果，再应用 ICH 和中点模式覆盖。仅输出码流的配置因此可以删除每片 9,280 bit 的调试镜像及每行 960 次分量输出。真实重建写入和三次左邻传递保留。仿真逐组检查三个分量是否齐备。

[重建行](../rtl/arch2code/user/line_store_rows.svh)按分量存两行，写入当前页，整行发布时翻转页号。左右扩展样本在读端生成，不占存储。写入优先，其余访问依次为 ICH、PQR、块预测。三个分量同址读，受阻时保存数据和路由。仿真检查整行覆盖、当前行先写后读和互斥访问。此规则依赖 RGB888、320×8 切片的顺序写回，支持任意地址和局部发布的旧接口仍走通用实现。

## 逻辑容量和实际分配的宏

Yosys 0.68+118 与 slang 展开运行时顶层，在 `memory_collect` 后检查[水平版](evidence/rows/banks1.csv)和[四带版](evidence/rows/banks4.csv)。以下只含三类行存储，未统计子流复用、内部输出队列、其他 FIFO 和寄存器。1 KiB 为 1,024 字节。

| 用途 | 单个阵列深度 × 位宽 | 水平版数量 | 水平版 KiB | 四带版数量 | 四带版 KiB |
|---|---|---:|---:|---:|---:|
| 输入行槽 | 640 × 24 | 3 | 5.625 | 60 | 112.5 |
| 切片原图 | 320 × 24 | 12 | 11.25 | 48 | 45 |
| 重建 Y | 640 × 8 | 6 | 3.75 | 24 | 15 |
| 重建 Co、Cg | 640 × 9 | 12 | 8.4375 | 48 | 33.75 |
| 合计 | 最大 24 bit | 33 | **29.0625** | 180 | **206.25** |

旧重建行每片有三个 670×9 位数组，各 2 读 1 写。新阵列在 RTLIL 中各有一个逻辑读端和一个逻辑写端，读写互斥。[宏封装](../rtl/arch2code/user/dsce_row_1rw.sv)把读写地址合并到同一个物理端口。Yosys 再次展开显式实例化版本，[核查脚本](../tests/runtime/check_r6.py)逐个匹配每个阵列的页号与字节通道。R6 每宏 256×8 位，LEF 外形为 60.05 × 118.965 µm。表中面积由宏数量乘外形面积得到，未计间距、布线和外围逻辑。

| 配置 | 输入宏 | 原图宏 | 重建宏 | [合计](evidence/rows/r6.csv) | 分配容量 | 宏面积 |
|---|---:|---:|---:|---:|---:|---:|
| 水平 | 27 | 72 | 90 | 189 | 47.25 KiB | 1.3502 mm² |
| 四带 | 540 | 288 | 360 | 1,188 | 297 KiB | 8.4869 mm² |

640×24 位需要 3 页、每页 3 个宏。320×24 位需要 2 页、每页 3 个宏。9 位色度各占两个字节通道，第二个通道只用 1 bit。两种取整共同造成逻辑容量与分配容量的差距。

## 每组花了多少拍

八项 640×8 短帧使用同一套输入。下表的总周期包含行末和起停开销。[组间隔](evidence/rows/cadence.csv)统计首个切片引擎同一行内相邻组的 6,784 个间隔，跨行的开销另计。

| [配置](evidence/rows/engine.csv) | 八项合计拍数 | 平均组间隔 |
|---|---:|---:|
| 上一版 feedback | 847,738 | 102.01 |
| 仅删除调试镜像及输出 | 786,679 | 102.01 |
| 仅提前发平坦度读请求 | 817,853 | 97.86 |
| 仅共享原图读端 | 881,339 | 106.79 |
| 以上三项合并 | 786,227 | 102.07 |
| 再使用单端口重建行 | **789,543** | **102.56** |

总周期下降 6.86%，主要收益来自行末。[控制器各阶段](evidence/rows/stages.csv)中，模式提交从 81,615 拍降至 20,544 拍。平坦度阶段少用 36,471 拍，模式配置入口多占 36,085 拍，两者几乎抵消。

共享重建行还增加了模式决策的重试次数。常规八项从 0 次增至 1,291 次，内部停顿下从 11 次增至 520 次。PQR 结果尚未到齐时，模式单元返回忙应答，控制器随后重新请求。两版都完成了 6,848 次有效决策。

要把 FHD60 收缩到六个切片引擎，在 250 MHz 下每个引擎每帧要做 1,080 × 107 组，连同行末和起停平均每组只有 36.06 拍。仍需缩短组内等待并让相邻组重叠。

## 四个模块的面积和时序

[映射面积](evidence/rows/area.csv)和[原始时序](evidence/rows/timing.csv)来自 Yosys / ABC 和 OpenSTA，使用 Nangate45 典型角标准单元库。下表为 OpenROAD 在布局前修复缓冲后的[单模块结果](evidence/rows/margin.csv)。时钟 4 ns，输入和输出各 2 ns，输出负载 20 fF，无时序例外。最后一列在同一网表上再留 0.5 ns 建立裕量。原重建行沿用[三分量 PQR 版本](evidence/vector/margin.csv)的同一实现。

| 模块 | 原面积 µm² | 新面积 µm² | 新建立 ns | 新保持 ns | 寄存器间建立 ns | 预留后建立 ns |
|---|---:|---:|---:|---:|---:|---:|
| 平坦度 | 27,986 | 28,348 | −0.298 | +0.101 | +0.172 | −0.798 |
| 像素前端 | 228,530 | 145,638 | −1.524 | +0.094 | +2.431 | −2.024 |
| 模式提交 | 191,546 | 99,603 | −3.061 | +0.089 | +0.917 | −3.561 |
| 重建行 | 302,581 | 157,752 | −0.323 | +0.092 | +2.656 | −0.823 |

各取一个实例，面积合计从 0.75064 降到 0.43134 mm²，下降 42.54%。这里用标准单元实现存储，不能再加上 R6 面积。全部模块修复后均无电气违例或未约束端点。最差路径都在接口，模式提交的命令到应答由 −2.998 ns 变为 −3.061 ns。输入输出延迟已占满周期，直通组合路径没有剩余预算。平坦度的寄存器间裕量也小于 0.5 ns。整机及含宏时序尚未闭合，未做详细布局布线。

## 复核范围

- [测试驱动](../tests/runtime/check.cpp)使用 Verilator 5.051，对照 C Model 的每个输出字节，检查越界配置、停顿稳定性、末拍和状态。水平版在同一实例依次运行 VGA、800×600 和 FHD。另用间歇输入测 640×481，五槽四带版用 2,251,391 拍，匹配 312,452 字节。输出每 17 拍暂停一次。
- [适配层测试](evidence/rows/transport.csv)替换编码运算，覆盖一至四个工作单元、长短两种输出停顿、三种尺寸共 24 项，检查顺序、补边和反压。它单独检验数据传送。
- 八项短帧在常规、输出常开和内部停顿下均通过。按独立通道握手顺序比较[15 路事务](evidence/rows/transactions.csv)，包括 61,440 个 PQR 结果、107,682 次重建写入和 20,544 次左邻传递。插入复位后重放的总周期一致。默认停顿下，推断数组与 R6 行为模型的周期、计数和事务序列一致。
- [Verilator 告警](evidence/rows/warnings.csv)去除行列号后逐条匹配旧版，仍有 33 条扩展、45 条截断和 3 条多驱动提示。沿用原八项子集，未重跑固定配置 83 项 G5。该矩阵使用另一套顶层，未覆盖本页的运行时行槽。

## 复测方法

`SHORT`、`RUNTIME` 和 `EDGES` 分别指向八项短帧、整帧及边界向量目录，含输入和参考码流。`OUT` 为新目录。下例通过 `R6_ROOT` 指向 [R6 参考版本](https://github.com/agentic-EDA/chronon_dsce/tree/eca3922)，只需其中的行为模型和 LEF。省略 `DSCE_R6_MODEL` 可用同步数组运行功能测试，此时跳过宏清单与面积统计。设置 `DSCE_RUNTIME_COMPACT=0` 可恢复[整带双缓冲和原调度](feedback.md)，仅设 `DSCE_RUNTIME_HISTORY=0` 可恢复两读一写的重建行。

```bash
mkdir -p "$OUT"
export DSCE_RUNTIME_PACKED=0
export DSCE_R6_MODEL="$R6_ROOT/rtl/dsce_sram_256x8_1rw.sv"
bash tests/window/feedback.sh "$SHORT" compact
python3 tests/window/collect_vector.py "$SHORT" "$OUT" compact
DSCE_RUNTIME_ROWS=1 bash tests/runtime/stripe_stress.sh "$OUT" >"$OUT/transport.log" 2>&1
for variant in horizontal four_slots four_bands; do
    export DSCE_RUNTIME_WORKERS=4 DSCE_ROW_PREFETCH=1
    sizes=(1920x1080)
    if [[ $variant == horizontal ]]; then
        export DSCE_RUNTIME_WORKERS=1
        sizes=(640x480 800x600 1920x1080)
    elif [[ $variant == four_slots ]]; then
        export DSCE_ROW_PREFETCH=0
    fi
    bash tests/runtime/run.sh "$RUNTIME" "${sizes[@]}" >"$OUT/$variant.log" 2>&1
    DSCE_INPUT_GAPS=1 "$RUNTIME/obj/Vdsce_runtime" "$EDGES" 640x481 >>"$OUT/$variant.log" 2>&1
done
python3 tests/runtime/collect_feedback.py "$OUT" --rows
for n in 1 4; do
    export DSCE_RUNTIME_WORKERS=$n
    mkdir -p "$OUT/$n"
    bash tests/runtime/run.sh "$OUT/$n" --memory
    python3 tests/runtime/check_banks.py "$OUT/$n/memories.il" --workers "$n" --rows >"$OUT/banks$n.csv"
    bash tests/runtime/run.sh "$OUT/$n" --r6
done
python3 tests/runtime/check_r6.py "$R6_ROOT/sram/r6/dsce_sram_256x8_1rw.lef" \
    "$OUT/1/macros.txt" "$OUT/4/macros.txt" >"$OUT/r6.csv"
python3 tests/runtime/verify_rows.py
```

最后一条命令核对仓库中的汇总。若已保留上一版编译日志，可运行 `python3 tests/runtime/compare_warnings.py "$OLD" "$OUT"` 对照两版告警。
