# DSC 辅助源码的功能分析范围

本次分析对象是原始 DSC 1.63 reference 中的 `dsc_utils.c`、`multiplex.c`、`fifo.c` 和 `codec_main.c` 只读快照。

从这四个文件提取功能契约、直接依赖、状态和存储职责。没有动态跟踪记录的条目标为 `source-only`。

- `dsc_utils.c`：区分位打包、RGB/YCoCg、simple422、PPS 序列化/解析；明确 MSB 位序、符号扩展、样本位深和区域边界。
- `multiplex.c` 和 `fifo.c` 分开分析编码和解码路径，记录 balance FIFO、SE size FIFO、shifter、读写指针、MSB 顺序和 post-mux bits。硬件 RAM 的访问时序另行定义。
- `codec_main.c`：重点覆盖 `populate_pps`、RC 参数合法性、slice/band/chunk 顺序和 DSCF 输入输出组织。命令行、PPM/DPX/YUV、PSNR、内存分配属于辅助软件，不应直接映射为硬件模块。
- 单独标出仅供解码和自解码检查使用的路径。
- 每个函数说明输入/输出、前置/后置条件、读取/修改的配置或状态、错误行为和跨 slice/frame 生命周期。
- 分别审核功能分组和硬件映射。根据状态和存储职责确定 Chronon 与 RTL 的模块划分。
