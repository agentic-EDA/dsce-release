# 复现一帧编码与架构图

当前源码已包含帧输出改版。[帧输出分组](frame-bank.md)和[全机存储审查](storage-review.md)分别记录前两轮改动。最新 83 项回归、面积与时序见[4 ns 裕量与局部布线报告](pipeline.md)。

[总报告](../README.md)引用的开发期实验包括参考 C 差分、全量回归和综合。快照提供可直接构建的 Chronon 与 RTL 源码和 arch2code 工程描述。上游转换脚本、全套测试输入及综合环境未随附。以下每组命令从仓库根目录开始。

## 可选步骤：核对参考 C 模型

通过[官方登记入口](https://fs16.formsite.com/VESA/form714826558/secure_index.html)取得软件包后，将 `DSC_MODEL` 指向包含 `CHANGELOG.TXT`、`source/` 和码率配置文件的解压目录。以下命令只读取文件。若校验失败，先核对版本和换行格式，再决定能否沿用原有结果。

```bash
python3 - "$DSC_MODEL" <<'PYTHON'
from pathlib import Path
import hashlib, json, sys
root = Path(sys.argv[1])
files = json.loads(Path("SPEC/contract/input-manifest.json").read_text())["reference"]["inputs"]
bad = []
for entry in files:
    path = root / entry["path"]
    if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
        bad.append(entry["path"])
if bad:
    sys.exit("缺失或不匹配的文件 " + ", ".join(bad))
print(f"{len(files)} 个文件全部匹配")
PYTHON
```

## 构建编码器

### 在容器里构建运行时并比较 Chronon C++ 与 RTL 的输出

```bash
podman build --layers -t dsce:release .
podman run --rm dsce:release
```

镜像用同一张 96×64 的图片运行 Chronon 和 RTL，逐字节比较两个 DSCF 文件。使用本机回环地址上的代理时，构建命令加上 `--network=host`。

### 本机构建 Chronon 模型

先安装 [Chronon](https://github.com/chronon-sim/chronon)，将 `CHRONON_PREFIX` 设为安装目录。

```bash
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$CHRONON_PREFIX"
cmake --build build --parallel 4
# 生成 dsce_v2_full 与 dsce_v2_full_reset
cd chronon
../build/dsce_v2_full chronon/yaml/baseline.yaml
```

`chronon/yaml/baseline.yaml` 使用 96×64 示例（`example-case/`，
`run_cycles` 上限 2000 万），输出写到当前目录的 `out.dsc`。
参数使用相对路径，命令需在 `chronon/` 目录执行；更换输入时更新 YAML 中的
`example-case/...` 路径和 `run_cycles`。

### 本机构建 RTL 测试台

RTL 工程依赖 Verilator；`rdy_vld_if.sv` 已随仓库提供：

```bash
cd rtl/arch2code
cmake -S . -B build -G Ninja \
  -DDSCE_COMPACT=ON \
  -DCASE_PACKAGE=$PWD/example-config/dsce_case_config_pkg.sv
cmake --build build --parallel 4        # 生成 dsce_frame_rtl
cmake --build build --target rtl-lint   # 仅 lint
```

`DSCE_COMPACT=ON` 启用紧凑 PQR、行存储和固定子码流路由，省略该选项保留原默认配置。
`example-config/` 是示例导出的配置包，对应随附的 96×64 输入；替换
`CASE_PACKAGE` 可编译其他用例。按[帧尺寸验证说明](frame-sizes.md)可以单独测试输入光栅及输出帧。

本次以 Verilator 5.051 构建紧凑版，96×64 示例输出 6,276 字节，与预期码流逐字节一致。
使用已有 `lint_waivers.vlt` 时，示例配置的紧凑版和默认版均通过 `rtl-lint`。去除豁免后的警告见[逐项对照](evidence/frequency/lint.csv)。

## 用 arch2code 重绘实例图

本次使用 [arch2code dcc0b3c](https://github.com/arch2code/arch2code/tree/dcc0b3c) 和 Graphviz 的 `dot`。将 `A2C_DIR` 设为 arch2code 仓库的绝对路径，并在配置好其 Python 依赖的环境中运行。第一条工具命令从 YAML 建库，第二条重新打开数据库绘图。建库可能提示缺少 SystemC 文件 `dsce_frameIncludes.cppm`，本工程的 RTL 绘图不依赖该文件。深度 1 只能看到测试端和帧模块，深度 2 才能展开双核内部。

```bash
set -eu
out=$(mktemp -d)
cp -R rtl/arch2code/arch "$out/"
cp -R rtl/arch2code/rtl "$out/"
(
  cd "$out"
  python3 "$A2C_DIR/arch2code.py" -y arch/yaml/project.yaml --db frame.db
  python3 "$A2C_DIR/arch2code.py" --db frame.db --diagram --depth 2 -dof full
)
python3 reports/figures/pqr.py "$out/gv_out/full.gv" "$out/pqr.svg"
printf '%s\n' "$out/gv_out/full.gv.svg" "$out/pqr.svg"
```

[完整实例图](figures/dsce.svg)是 arch2code 的直接输出。[局部图](figures/pqr.svg)由[提取脚本](figures/pqr.py)沿 `pqr_result_if` 从第一个核的 PQR 出发，保留广播模块、五个队列和五个接收实例。脚本用 Graphviz 重新布局并标出实例名。数据库与中间图文件只留在临时目录。
