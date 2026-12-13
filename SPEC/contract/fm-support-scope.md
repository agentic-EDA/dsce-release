# DSCE v2 support-source functional discovery scope

本次分析对象是原始 DSC 1.63 reference 中的 `dsc_utils.c`、`multiplex.c`、`fifo.c` 和 `codec_main.c` 只读快照。

- 不使用旧 functional C、Chronon、RTL、模块清单或历史结果，不预设模块数量。
- 只生成 source-only 功能契约、直接依赖、状态/存储职责和边界候选，不声称动态或周期验证通过。
- `dsc_utils.c`：区分位打包、RGB/YCoCg、simple422、PPS 序列化/解析；明确 MSB 位序、符号扩展、样本位深和区域边界。
- `multiplex.c` 与 `fifo.c`：区分 encoder 和 decoder 路径，描述 balance FIFO、SE size FIFO、shifter、读写指针、MSB 顺序和 post-mux bits；C 数组/ FIFO 不能直接当成已定义的硬件 RAM 周期契约。
- `codec_main.c`：重点覆盖 `populate_pps`、RC 参数合法性、slice/band/chunk 顺序和 DSCF 输入输出组织。命令行、PPM/DPX/YUV、PSNR、内存分配属于辅助软件，不应直接映射为硬件模块。
- 区分编码器必需路径与 decoder-only/自解码辅助路径，不为保留文件完整性而虚构编码硬件职责。
- 每个函数说明输入/输出、前置/后置条件、读取/修改的配置或状态、错误行为和跨 slice/frame 生命周期。
- 当前没有动态 trace 时写 source-only；不得引用旧 58/83/166 结果或旧绝对路径。
- 后续功能源码分组和硬件契约必须分别审核，源文件和函数名不直接等于 Chronon/RTL 模块。
