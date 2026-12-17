# 从设计契约追到一条 RTL 通道

[总报告](../README.md)中的双核编码器有 33 个功能实例。打开 [arch2code 完整实例图](figures/dsce.svg)后，还能看到 8 个广播适配器和 126 个队列。124 个队列对应内部连接，另外两个传递两个切片控制器对外输出的状态。图中的 `verif_host` 是测试端。

[![arch2code 生成的完整双核实例图，点击放大](figures/dsce.svg)](figures/dsce.svg)

完整图以模块类型标注节点，因此同名节点可能对应不同实例。下面从同一份 Graphviz 数据提取一组连接，用实例名标注。

## 工具生成了什么

```mermaid
flowchart LR
    H["模块、端口、连接表"] --> G["工程转换脚本"]
    C["子 C 接口及字段"] --> G
    G --> Y["arch2code YAML"]
    Y --> A["arch2code"]
    A --> S["类型包、接口、模块与连线"]
    A --> I["实例图"]
    S --> R["可仿真的整帧 RTL"]
    U["用户代码区引入状态机、队列和算术"] --> R
    H --> M["Chronon 模型"]
    M --> T["逐拍比较"]
    R --> T
```

开发期的转换脚本读取[实例连接表](../SPEC/contract/connections.yaml)和[端口定义](../SPEC/contract/ports.yaml)，把一对多关系展开成广播模块，再给各分支加上指定深度的队列。脚本写出[工程描述](../rtl/arch2code/arch/yaml/dsce_frame.yaml)，由 [arch2code](https://github.com/arch2code/arch2code) 根据[项目入口](../rtl/arch2code/arch/yaml/project.yaml)生成[类型包](../rtl/arch2code/rtl/dsce_dsce_frame_package.sv)和[帧顶层](../rtl/arch2code/rtl/dsce_dsce_frame.sv)。

以 [dsce_pqr.sv](../rtl/arch2code/rtl/dsce_pqr.sv) 为例，生成区声明请求、行存储和结果接口，用户区引入 [pqr_impl.svh](../rtl/arch2code/user/pqr_impl.svh)。后者决定怎样读数据、调用组合算术和更新寄存器。修改连接关系要检查 YAML 和生成后的实例，修改残差调整条件则要检查状态机。

## 一次计算什么时候算发送成功

PQR 在 `PQR_CLAMP` 状态检查中点残差需要多少位。如果超出允许位数，每拍向零调整一步，直到满足要求。此后进入 `PQR_SEND` 等待发送。因此从请求到结果的拍数同时取决于数据和下游负载。[局部周期规格](../SPEC/contract/pqr-cycle.yaml)只覆盖算术和反压，完整请求还可能等待行存储与原始像素返回。

![PQR 五路广播及接收实例](figures/pqr.svg)

[广播模块](../rtl/arch2code/user/pqr_c0_i0__fanout_result_impl.svh)把五路 `rdy` 相与。帧顶层给 `channel_006` 到 `channel_010` 各分配两个队列位置。假设 PQR 正准备发出结果 A，只有 `channel_007` 已满，其他四路始终有空位。下面是按[队列实现](../rtl/arch2code/user/stream_delay_impl.svh)推演的例子。

| 时钟拍 | 007 拍初占用 | 本拍动作 | 结果 A 的位置 |
|---|---|---|---|
| n | 2 / 2 | 接收端取走旧队首。拍初队列已满，输入就绪为 0 | PQR 保留 A，五路都没有写入 |
| n+1 | 1 / 2 | 五路同时就绪，广播完成 | 五个队列各写入一次 A，PQR 返回空闲 |
| n+2 | 取决于上一拍是否出队 | 各接收端独立读取队首 | 没有旧数据排在前面的分支可以取到 A |

这里有一处值得核对的源码注释。注释提到满队列可以同拍替换，但实际表达式只比较 `channel_count` 与 `CHANNEL_DEPTH`。队列满时即使同拍出队，也要到下一拍才会重新拉高输入就绪。上表按当前逻辑推演。

## 为什么算术单独做两种实现

预测和量化函数可以给定有限位宽的输入，逐个比较结果。开发时先把这些计算整理为不依赖文件或动态分配的 C++ 函数，用 `xlscc` 生成中间表示，再经 `opt_main` 优化和 `codegen_main` 输出组合 SystemVerilog。Verilator 用相同向量把 XLS 版本及[手写版本](../rtl/direct_leaves.sv)分别与子 C 参考函数对照。

12 个函数共 59,686 组输入，两种实现均通过。以下三例说明相同算法的硬件结构可能差别很大。

| 函数 | 输入数 | XLS 单元数 | 手写 RTL 单元数 |
|---|---:|---:|---:|
| 采样预测 sample_predict | 5,240 | 139 | 630 |
| 量化参数映射 map_qp_to_qlevel | 3,840 | 400 | 148 |
| 重建 pqr_reconstruct | 3,090 | 13 | 9 |

这里统计的是 Yosys 工艺无关单元。不同函数的排序会反转，不能据此直接推断标准单元面积或时钟频率。整机采用手写算术，状态和握手由外层模块负责。[下一篇](verification.md)介绍怎样检查这些模块在同一拍看到的数据。
