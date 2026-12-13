# PqrUnit 的逐拍行为

以下说明对应 G3 测试使用的 `chronon/include/dsce_v2/pqr_unit.hpp`。

- 模型是普通 `TickableUnit`，输入 `InPort<PqrRequest>` 为 `QueueDepth{2}`，输出 `OutPort<PqrResult>` 为 `SendRate{1}`。
- 新驱动 `chronon/src/pqr_main.cpp` 中，`driver->out -> pqr->in` 和 `pqr->out -> driver->in` 都显式 `connect(..., 1)`；成功发送拍 N 的事务最早在拍 N+1 可见。当前没有 delay=0 通道。
- 状态机为 Idle、ClampMidpoint、Output。Idle 接受请求并计算普通结果/初始中点残差；ClampMidpoint 每 tick 最多向零调整一次；满足最大残差尺寸后在 Output 保存结果，`out.send` 成功才回 Idle。
- 输出遇到背压时，保持结果和状态，直到发送成功。每个请求只提交一次。普通预测和中点预测分别保存残差和重建值。
- 宿主在每次仿真前调用 `PqrUnit::reset()`，清空状态机和计数器。帧中复位、清空输入队列和复位后重启均为 `NOT_RUN`。
- `samplePredict` 现在直接实现原始 C 的 MAP/LEFT/BLOCK 预测，输入为显式邻域、组内残差和 line_store 读响应，不再把 predicted 仅当作外部答案。BLOCK 的读地址语义为 `max(hPos+PADDING_LEFT-1-bp_offset,0)`，block_sample 是该读响应。
- 动态证据来自 `${RUN_ROOT}/G3/pqr-smoke/g3-pqr-result.json`：bounded/backpressure/bounded-repeat 各 18 个 PQR 事务，覆盖 SamplePredict、量化、重建和残差收敛；原始 C 与新 C++ 功能一致；定向背压使最后结果拍从 49,548 延至 49,549。
- 这组测试用原始 C 核对 PQR 算术结果，用 C++ 跟踪记录检查拍序。测试未采集 RTL 通道数据。
