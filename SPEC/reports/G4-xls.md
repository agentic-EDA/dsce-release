# G4：有界 XLScc 算术切面与直接 RTL 对照

日期：2026-12-06
状态：**PASS（声明范围内）**
范围：**MODULE_LEVEL / LIMITED**；不把组合叶子结果写成整机、可综合 signoff 或物理时序结论。

## 方法与工具链

```text
已审核子 C/参考函数
→ freestanding C++ 有界叶子（无 std::，无动态分配/文件 I/O）
→ xlscc IR
→ opt_main
→ combinational codegen_main SystemVerilog
→ Verilator 子 C 逐值差分
→ 手工直接 RTL 的同一输入差分
→ Yosys hierarchy/proc/check/stat 结构检查与单元数对照
```

工具使用实际参数：`opt_main <input.ir> --output_path <output.ir>`。XLScc 循环使用原生 `[[xlscc::hls_unroll]]`；不依赖已删除的 frontend-build/Bazel 缓存。

## 覆盖结果

| 叶子 | 输入向量 | XLS cells | 直接 RTL cells |
|---|---:|---:|---:|
| quantize | 8,653 | 33 | 74 |
| find_residual_size | 3,163 | 128 | 245 |
| map_qp_to_qlevel | 3,840 | 400 | 148 |
| max_residual_size | 152 | 1 | 1 |
| find_midpoint | 1,360 | 11 | 5 |
| sample_predict | 5,240 | 139 | 630 |
| pqr_reconstruct | 3,090 | 13 | 9 |
| ent_predict_size | 6,859 | 3 | 4 |
| rc_force_mpp | 6,081 | 24 | 42 |
| samp_to_linebuf | 6,048 | 24 | 14 |
| ich_lookup | 11,240 | 170 | 237 |
| flatness_check_orig | 3,960 | 1,155 | 2,578 |
| **合计** | **59,686** | — | — |

每个叶子的 XLS 和直接 RTL 都通过同一组子 C 参考差分，且 Yosys `check -assert` 通过。上述 cells 是 Yosys 工艺无关单元数，不是标准单元面积；物理时序/OpenSTA 保留到 G6，未运行。

## 边界与参考适配

- 预测：显式携带 reference 使用的 padded-line 邻域，块地址按 reference 钳制；
- ICH：32 项历史与 4×8 上一行窗口打包，覆盖 444/420/422、奇偶行、组中心和边界地址；
- flatness：两个固定窗口、QP 阈值和 slice 末尾；QP→qlevel 由已单独验证的映射叶子提供；
- RC：仅覆盖 `subc_rc_force_mpp` 的纯判定，不包含 RC 状态机、buffer 反馈或帧控制；
- 行存储：只覆盖 `SampToLineBuf` 算术，不包含 RAM 读写时序。

## 复现

```bash
python3 scripts/g4_xls.py --refresh
python3 -m unittest discover -s tests -p 'test_*.py' -q
```

报告：`reports/G4-xls.json`；清单：`xls/leaves.json`；源文件：`xls/leaves/`；直接 RTL：`rtl/direct_leaves.sv`。
原始证据归档：`evidence/G4-xls-leaves.tar.gz`（不提交、不发布）。

## 后续边界

通过验证的叶子才可作为 G5 的候选算术模块。FSM、FIFO、RAM、reset、跨模块反馈、双核保序和整帧控制仍由直接 RTL 与显式周期契约负责；G4 不允许把整个 DSCE C++ 模型交给 XLScc。
