# 提前发起平坦度检测

[上一轮](response-pipe.md)中，ICH 查找结束后，控制器会等最后一笔 PQR 请求被接收，再启动平坦度检测。平坦度检测读取原始像素，所需的组末位置、QP 和量化参数此时已经确定。它返回的字段也不会改变正在发送的 PQR 请求。

新版在 ICH 结束后立即发出平坦度命令。若结果先到，就用已有寄存器保存，并在码率控制应用结果前等待最后一笔 PQR 请求完成握手。若 PQR 先完成，就直接等待平坦度响应。这个改动保留了原有握手顺序约束，没有添加像素缓存。

## 8 项短帧实测

Verilator 使用相同的 8 种 640×8 图案。两种输出条件下，每帧 5,252 字节均匹配参考 C Model。首路 ICH 响应和供后续行使用的块预测输出分别逐笔匹配上轮。数据见[上轮基线](evidence/response-pipe/engine.csv)和[本轮逐图计数](evidence/early-flat/engine.csv)。

| 输出条件 | 上轮总拍数 | 本轮总拍数 | 减少 |
|---|---:|---:|---:|
| 每 17 拍暂停一拍 | 1,938,984 | 1,735,362 | 10.50% |
| 持续接收 | 1,938,655 | 1,735,034 | 10.50% |

[首路阶段统计](evidence/early-flat/stages.csv)解释了有背压时的净变化。阶段 10 原先等待 PQR 的 279,179 拍降为零。阶段 11 仍需等待 39,384 拍，合计消除 85.9% 的显式等待。平坦度命令发起和响应等待仍为 13,696 和 255,856 拍。阶段 18 模式决策增加 33,492 拍，阶段 40 首路完成后等待整帧结束增加 2,681 拍，最终净省 203,622 拍。阶段 18 的新增等待还需拆分定位。

Yosys / ABC 以 Nangate45 典型角库、4 ns 目标映射第一路切片控制器。[单元面积](evidence/early-flat/area.csv)从 17,647.504 增至 17,850.196 µm²，增加 1.15%。本轮没有重测 FHD、完整 83 项回归或整机时序，短帧收益不能直接外推到 FHD。

## 复核

```bash
for mode in stream early; do
    DSCE_TRACE=1 bash tests/window/run.sh "$SHORT" "$mode"
    DSCE_TRACE=1 DSCE_NO_STALLS=1 bash tests/window/run.sh "$SHORT" "$mode"
done
for channel in ich bp; do
    cmp "$SHORT/stream.$channel" "$SHORT/early.$channel"
    cmp "$SHORT/stream-open.$channel" "$SHORT/early-open.$channel"
done
python3 tests/window/verify_early.py
```

设置 `DSCE_RUNTIME_MODE=0` 可重现本轮调度。本轮在上一轮宏组合上启用 `DSCE_EARLY_FLAT`。设置 `DSCE_RUNTIME_EARLY_FLAT=0` 恢复上一轮调度。
