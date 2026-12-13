# G0：输入冻结与合法域

状态：**PASS（仅限声明的初始合法域）**
覆盖：**LIMITED**，当前为 DSC 1.2、RGB444、8bpc、8bpp 和固定 32 像素 slice 几何。

## 独立输入

- 原始模型：`${DSCE_ROOT}/reproduction_inputs/reference_model/`，DSC reference 1.63；
- Git 提交：`f2fbdc4be80a1116c87362cfb447917b1b383691`；
- 原始源树 tracked 状态干净，全程只读；
- 未读取旧 case 清单、`run_stage05.py`、旧 functional C、Chronon 或 RTL 作为新实现输入；
- 完整输入文件散列见 `contract/input-manifest.json`，schema 见 `contract/input-domain.json`。

## 构建与 populate_pps 探针

原始 C 在 `/tmp/dsce-v2/G0/bootstrap/` 独立构建。通过 `FUNCTION=3` 实际进入原 C `populate_pps`，不是 Python 重新实现 PPS 检查。

| 探针 | 实际退出码 | 预期 | 结果 |
|---|---:|---|---|
| RGB444 CBR | 0 | 成功并输出匹配几何的 PPS | PASS |
| RGB444 VBR、BP=0 | 0 | 成功并输出匹配几何的 PPS | PASS |
| 9bpc | 2 | 原始模型拒绝 | PASS |
| 图像宽度 0 | 2 | 原始模型拒绝 | PASS |
| 4bpp（低于当前合法范围） | 2 | 原始模型拒绝 | PASS |
| native420 与 native422 同时开启 | 2 | 原始模型拒绝 | PASS |

合法探针的 PPS 字段包含 `64×64`、`32×32 slice`、8bpc 和 8bpp（PPS 存储值 128，即 8×16）。

## 独立 case 生成

`scripts/cases.py` 从 dsce-v2 自有 schema 生成 PPM 和配置。初始 schema 支持 flat/ramp/random/checker、CBR/VBR 和 BP 开关组合。其他色深、格式、bpp 和几何尚未验证，不得称为全 DSC 覆盖。

## 证据

- 运行目录：`/tmp/dsce-v2/G0/bootstrap/`
- 汇总：`reports/g0-summary.json`
- 权威输入清单：`contract/input-manifest.json`
- 原始构建和六个探针日志：运行目录的 `logs/`

G0 通过不表示 G1 功能拆分、周期、RTL、综合或物理设计已经完成。

## 完整功能域扩展

在初始 RGB444/8bpc G0 之后，又由独立 `contract/functional-domain.json` 生成 50 个基础组合（RGB444、YCbCr444、simple422、native422、native420 × 8/10/12/14/16bpc × CBR/VBR）和 8 个新定向 case。

- 58/58 配置均由原始 `populate_pps` 实际接受，PPS 的图像/slice 几何、bpc 和 bpp 字段逐项匹配；
- native422 使用原始 7bpp RC（PPS 值为 224），native420 使用原始 8bpp RC（PPS 值为 256），没有按 444 码率误配；
- 新定向输入包含高色深随机图、右侧/底部残片、native420 边缘、full ICH precision 和 BP 关闭；
- 合法性清单：`contract/full-input-manifest.json`；汇总：`reports/g0-full-domain-summary.json`；日志：`/tmp/dsce-v2/G0/full-domain/`。

该扩展仍只是输入合法性证据，58 项实际 reference/split 编码差分由 G1 单独判定。
