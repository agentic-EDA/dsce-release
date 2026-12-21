# Linux 显示模式与帧尺寸回归

**25 种有效帧尺寸通过配置导出、整机 RTL 静态检查和帧接口仿真。** [83 项矩阵计划](evidence/frame-sizes/matrix.csv)中，58 项功能、24 项内部反压和 1 项三次复位的总数不变。标记为 `daily=1` 的 8 项包含 VGA、FHD 和 96×64 小帧。本轮完成六项 G5 和两项整机外部码流对照，未跑完整 83 项。[上轮 83 项](pipeline.md)使用原来的帧尺寸。

## 帧尺寸怎么选

按 Linux v6.12 [DRM EDID 模式表](https://github.com/torvalds/linux/blob/v6.12/drivers/gpu/drm/drm_edid.c)的 `drm_dmt_modes` 和 `edid_cea_modes_1`，另补 [fbdev modedb](https://github.com/torvalds/linux/blob/v6.12/drivers/video/fbdev/core/modedb.c) 中的有效像素尺寸。宽度取 640 到 1920，高度取 480 到 1080，均含端点。相同宽高只保留一次。输入为逐行有效像素，测试不覆盖消隐、扫描方式、刷新率或显示链路带宽。

| 来源 | 去重后新增的宽 × 高 |
|---|---|
| DMT | 640×480、800×600、848×480、1024×768、1152×864、1280×720、1280×768、1280×800、1280×960、1280×1024、1360×768、1366×768、1400×1050、1440×900、1600×900、1680×1050、1920×1080 |
| CTA | 720×480、720×576、1440×480、1440×576、1680×720 |
| fbdev | 800×520、864×480、1152×768 |

## DSC 配置如何落到 RTL

显示模式给出有效宽高。编码参数由每个用例单独选择，通过参考 C Model 生成 128 字节 PPS。矩阵保留原有像素格式、位深、CBR/VBR 模式和输入种子，调整 25 项的帧宽高、切片和目标码率。每行安排 1、2 或 4 个切片，切片高 8 或 16 行，另有小图覆盖 32 行。表中的 bpp 按有效像素计，Native 4:2:0 和 Native 4:2:2 的 PPS 定点字段取 bpp × 32，其余取 bpp × 16。这些组合是工程测试选择，DSC 1.2b 没有为每种分辨率指定唯一切片。

| 有效帧 | 格式和码率 | 切片 | 每行列数 × 切片行数 | 检查重点 |
|---|---|---|---|---|
| 640×480 | Native 4:2:2，8 bpc，7 bpp CBR | 320×8 | 2×60 | 色度采样 |
| 800×600 | Simple 4:2:2，10 bpc，10 bpp CBR | 400×16 | 2×38 | 底部 8 行有效 |
| 1366×768 | RGB，10 bpc，8 bpp CBR | 684×8 | 2×96 | 右侧 682 列有效 |
| 1920×1080 | RGB，8 bpc，8 bpp CBR | 960×8 | 2×135 | 270 个切片连续复用缓存 |

本页的固定配置矩阵每项单独编译。需要帧间切换分辨率时，使用[运行时顶层](runtime.md)。 每个分辨率只验证选定组合。修正了 Chronon 对切片编号的计算，先把每行切片数向上取整，再乘以切片行号，避免第三个切片行起编号漂移。

## FHD 数据流和存储

FHD 主配置启用 `DSCE_COMPACT` 和 `DSCE_BAND_STREAM`。流式路径限定为每行两块完整等宽的 RGB CBR 切片。其他配置保留原帧缓存路径。宽切片按请求读取像素，避免为每列复制颜色转换电路。

```mermaid
flowchart LR
  A[光栅输入] --> B[左右各缓存两行 RGB]
  B --> C[按请求取样和颜色转换]
  C --> D[预测、量化与模式提交]
  D --> E[重建行分页存储]
  E --> D
  D --> F[熵编码与子码流复用]
  F --> G[当前切片行的两个载荷槽]
  G --> H[按行交错输出]
  H -->|末拍握手后释放| G
```

[Yosys 存储审计](evidence/frame-sizes/fhd-storage.csv)共 330 个阵列。RAM 662,422 bit（80.86 KiB），ROM 1,920 bit。深度超过 16 的阵列最大位宽 64 bit。最宽的 232 bit 仅用于深度 2 的通道。端口是映射前的逻辑访问数。

| 用途 | 数量 × 深度 × 位宽 | 每个阵列读 / 写 |
|---|---:|---:|
| RGB 输入 | 2 × 1920 × 24 bit | 3 / 1 |
| 分页行存储 | 2 × 7800 × 9 bit | 6 / 1 |
| 重建分量 | 2 × 960 × 8 bit、4 × 960 × 9 bit | 1 / 1 |
| 块预测行 | 2 × 2880 × 9 bit | 1 / 1 |
| 输出载荷 | 16 × 968 × 8 bit | 1 / 1 |

原图缓存由一帧 RGB 的 6,220,800 字节缩到 11,520 字节。输出槽仅保留 15,488 字节。多读口行存储和部分浅表的多写口仍增加映射成本。综合省去测试台专用的重建图副本，保留重建握手。容量不能直接换算成 SRAM 宏面积。

## 验证结果

- [25 项 C 模型对照](evidence/frame-sizes/reference.csv)逐字节核验参考实现和拆分实现的 PPS、码流、重建图，并检查配置包中的 PPS。
- [帧接口仿真](evidence/frame-sizes/frame-sizes.csv)检查全部输入分量、合成载荷、双路元数据、背压和复位。[流式专项](evidence/frame-sizes/band-test.txt)还检查下一切片行的提前写入、末拍停顿与 CBR 错误行长。这里的周期只反映接口测试。
- [无豁免 Verilator lint](evidence/frame-sizes/lint.csv)覆盖 25 组普通配置和 FHD 流式配置。WIDTHCONCAT、SELRANGE、UNDRIVEN、UNOPTFLAT 均为零。保留位宽转换、未用信号和帧输出任务赋值的 MULTIDRIVEN 诊断。
- [日常 8 项记录](evidence/frame-sizes/daily.txt)中，6 项通过 G5 内部通道与结果对照。另两项用 Verilator 每 17 拍暂停一次接收，检查停顿稳定性、结束状态和完整参考码流。VGA 用 35,074,080 拍，输出 268,932 字节。FHD 用 328,725,849 拍，输出 2,073,732 字节。两项均未比较内部 26 通道和重建图。FHD 即使按 250 MHz 折算也需 1.315 秒一帧，尚不能实时编码。

## FHD 整机映射

Nangate45 TT，时钟 4 ns，输入、输出延迟各 2 ns，负载 20 fF，无时序例外。178 个模块完成 Yosys / ABC 映射。[原始单元统计](evidence/frame-sizes/cell_usage.rpt)对应 9.051195 mm² 标准单元面积，未使用 SRAM 宏。OpenSTA [原始结果](evidence/frame-sizes/timing.json)显示[同步复位建立路径](evidence/frame-sizes/setup.rpt)约 −1.14 ns，[保持](evidence/frame-sizes/hold.rpt) +0.085 ns，[像素前端寄存器间路径](evidence/frame-sizes/reg2reg_setup.rpt) −0.026670 ns。原始网表有 64 个未约束端点和 750 项电气违例。以上均为布局前数据。

在同一份映射网表上增加同步复位缓冲树、隔离超负载驱动，并将 64 个常量输出接到带缓冲的常量单元。两列切片下，切片编号的高 15 位与切片行号相同，网表修复保留了综合器合并的连线。脚本核验修改范围并用 Yosys SAT 检查替换片段。

**修复后通过 4 ns 布局前检查。** [OpenSTA 结果](evidence/frame-sizes/buffered.json)显示未约束端点、电气违例和建立、保持总负裕量均为零。[建立](evidence/frame-sizes/buffered-setup.rpt) +0.026687 ns，[保持](evidence/frame-sizes/buffered-hold.rpt) +0.084994 ns。[寄存器间最紧路径](evidence/frame-sizes/buffered-reg2reg_setup.rpt)位于像素前端。[OpenROAD 单元统计](evidence/frame-sizes/buffered-cells.rpt)对应 9.052152 mm²，增加 957 µm²。26.7 ps 的裕量很小，下一步应检查像素读地址到采样寄存器之间的逻辑和布线。FHD 尚未完成门级回放、整机布局布线和寄生参数提取。
