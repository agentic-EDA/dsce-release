# DSC 编码器的功能分析范围

本次分析对象是 `${DSCE_ROOT}/reproduction_inputs/reference_model/source/dsc_codec.c` 的只读快照。

以 DSC 1.63 原始 C 为准，按函数整理功能契约、直接依赖和状态读写。只有源码分析结果时标为 `source-only`。周期行为由 Chronon 单独分析。

- 对每个函数说明：输入/输出、前置/后置条件、读取和写入的 `dsc_cfg_t`/`dsc_state_t` 字段、跨组/行/slice 状态寿命、边界与错误行为。
- 区分 encoder 数据通路与 decoder-only VLD 函数；文件 I/O、测试台和 trace helper 不属于 DUT。
- 按状态归属、生产者与消费者关系、存储访问方式提出模块划分方案。
- PQR 相关函数使用事务键 `(slice, hpos, vpos, sample, unit, qp)`，分别记录普通和中点残差、普通和中点重建以及原始样本。
- 合并功能组时重新审核硬件边界和模块数量。
