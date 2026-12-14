# DSCE v2 PqrUnit cycle-analysis scope

本次只分析新写的 `chronon/include/dsce_v2/pqr_unit.hpp`，不是旧 Chronon 或 RTL。

- 模型是普通 `TickableUnit`，输入 `InPort<PqrRequest>` 为 `QueueDepth{2}`，输出 `OutPort<PqrResult>` 为 `SendRate{1}`。
- 新驱动 `chronon/src/pqr_main.cpp` 中，`driver->out -> pqr->in` 和 `pqr->out -> driver->in` 都显式 `connect(..., 1)`；成功发送拍 N 的事务最早在拍 N+1 可见。当前没有 delay=0 通道。
- 状态机为 Idle、ClampMidpoint、Output。Idle 接受请求并计算普通结果/初始中点残差；ClampMidpoint 每 tick 最多向零调整一次；满足最大残差尺寸后在 Output 保存结果，`out.send` 成功才回 Idle。
- 输出背压时 result 和状态必须保持，不能重复提交或丢弃。普通和中点残差/重建是不同字段。
- `PqrUnit::reset()` 只在每次仿真前由宿主调用，清空状态机和计数器；没有帧中 reset、输入队列冲刷或复位后重启证据，必须标为 NOT_RUN，不能虚构 reset tick 语义。
- `samplePredict` 现在直接实现原始 C 的 MAP/LEFT/BLOCK 预测，输入为显式邻域、组内残差和 line_store 读响应，不再把 predicted 仅当作外部答案。BLOCK 的读地址语义为 `max(hPos+PADDING_LEFT-1-bp_offset,0)`，block_sample 是该读响应。
- 动态证据来自 `${RUN_ROOT}/G3/pqr-smoke/g3-pqr-result.json`：bounded/backpressure/bounded-repeat 各 18 个 PQR 事务，覆盖 SamplePredict、量化、重建和残差收敛；原始 C 与新 C++ 功能一致；定向背压使最后结果拍从 49,548 延至 49,549。
- 这只是 PQR 算术子链，不是整帧 P0/P1、完整 G3 或 C++↔RTL 周期等价。没有 RTL trace channel，必须明确写 no RTL dynamic channel。
- 原始 C 只作算法参考，不是独立周期 oracle。未知 RAM、FIFO 仲裁和整机时序不得推断。
