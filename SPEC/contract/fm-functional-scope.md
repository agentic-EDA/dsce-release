# DSCE v2 functional discovery scope

本次分析对象是 `${DSCE_ROOT}/reproduction_inputs/reference_model/source/dsc_codec.c` 的只读快照。

- 这是 DSC 1.63 原始 C reference，不是旧 `functional_per_module`、Chronon 或 RTL。
- 不读取、不采用旧 M00–M17 清单，也不预设新的模块数量。
- 本阶段只推导功能契约、直接依赖、状态读写和边界候选，不生成周期契约，不声称动态验证通过。
- 对每个函数说明：输入/输出、前置/后置条件、读取和写入的 `dsc_cfg_t`/`dsc_state_t` 字段、跨组/行/slice 状态寿命、边界与错误行为。
- 区分 encoder 数据通路与 decoder-only VLD 函数；文件 I/O、测试台和 trace helper 不属于 DUT。
- 可以提出职责内聚、状态所有者、生产者/消费者和存储访问边界，但不能把 C 函数调用或源文件直接当作硬件模块。
- PQR 相关函数使用事务键 `(slice, hpos, vpos, sample, unit, qp)`，并区分普通/中点残差、普通/中点重建和原始样本。
- 证据必须来自当前原始 C 源码；没有动态结果时明确写 `source-only`，不得引用旧工程的 58/83/166 结果。
- 后续模块归并必须重新审核，不允许仅按函数名、文件名或旧模块名称拼接。
