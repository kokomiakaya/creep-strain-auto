# 蠕变曲线与 EBSD 分析

本仓库包含蠕变应变曲线处理脚本，以及 Texture-Creep 项目的 EBSD、位错强化、双熔池晶粒模型和绘图代码。

## 蠕变应变曲线处理与稳态区间识别

读取时间—应变数据，自动识别近稳态候选区间，支持查看结果后人工修正范围并重新计算。

### 运行

1. 使用 MATLAB R2019a 或更新版本打开 [`creep_auto_steady_min_rate.m`](creep_auto_steady_min_rate.m)。
2. 修改顶部的 `filename`、工作表、数据范围与单位设置。仓库不包含实验数据，脚本中的本机输入路径需要替换。
3. 默认第一列是小时，第二列是百分数应变：数值 `1` 表示 `1%`。可通过 `time_unit`、`strain_unit` 调整。
4. 运行脚本，先查看自动识别图和区间。图窗支持缩放。
5. 点击“修改范围”，输入以小时计的起止时间，重新拟合速率与结束应变；可以多次修正。点击“确认并保存”结束并导出。

将 `enable_manual_review=false` 可直接导出自动结果。

### 方法与输出

- 使用真实时间坐标进行局部多项式平滑和局部回归求导，无需额外 MATLAB 工具箱。
- 自动排除初期快速减速段，以 R²≥0.98、CV、速率漂移等条件筛选近稳态候选区间。
- 当前自动规则优先最早合格起点，再选该起点下最长的合格区间；开头需通过三个局部窗口检查。
- 人工修正后重新计算原始应变的时间加权拟合斜率，单位 s⁻¹，并保留结束时刻的原始应变。
- 输出名为 `<输入文件名去掉扩展名>_creep_data_auto_steady.xlsx`。自动与最终结果分别保存在 `AutoSummary` 和 `SteadySummary`，各次修正保存在 `ManualHistory`。
- 图像单独保存为 PNG；人工修正后另保存 `_auto.png` 作为自动图对照。

完整阈值、字段和限制见[使用说明](使用说明_自动识别稳态.md)。这些条件是可调整的数值定义，不是 LPBF 材料通用标准，也不单独证明材料变形机制。

## Texture-Creep 分析

在仓库根目录运行 MATLAB 时，先将 `Texture-Creep/` 加入搜索路径。EBSD 相关脚本还需要启动 MTEX，并准备自己的 EBSD 数据文件。运行前核对 FCC 相名和导入后的样品坐标，特别是 `loadAxis`。部分脚本默认沿样品 Y 轴加载。

| 分析 | 脚本 | 用途 |
| --- | --- | --- |
| 晶粒 Taylor 因子 | [`taylor_factor_ebsd.m`](Texture-Creep/taylor_factor_ebsd.m)、[`Taylor_factor.m`](Texture-Creep/Taylor_factor.m) | 前者输出晶粒统计、分布和图像。后者是较早的交互式绘图脚本。 |
| 逐点 Taylor 因子 | [`taylor_factor_ebsd_points.m`](Texture-Creep/taylor_factor_ebsd_points.m) | 按原始已索引测点求解，并输出逐点和晶粒统计、分布及图像。 |
| Schmid 因子 | [`schmid_factor_ebsd.m`](Texture-Creep/schmid_factor_ebsd.m) | 统计 FCC 八面体滑移系的晶粒最大 Schmid 因子、并列最大值和分布。 |
| IPF-Y 预览 | [`preview_ipf_y_cleanup.m`](Texture-Creep/preview_ipf_y_cleanup.m) | 对比原图与孤立未索引点补色后的预览，保留原始 EBSD 文件。 |
| GND 密度 | [`kam_to_gnd.m`](Texture-Creep/kam_to_gnd.m) | 以平均 KAM（°）估算 GND 密度（m⁻²），脚本内默认步长为 1 μm、Burgers 矢量模为 0.25 nm。 |
| 位错强化 | [`hx_dislocation_strengthening.m`](Texture-Creep/hx_dislocation_strengthening.m) | 用 GND 密度和 Taylor 因子估算 Hastelloy X 的位错强化贡献（MPa），默认温度为 815 ℃。 |
| 双熔池晶粒模型 | [`run_uniform_grain_50.m`](Texture-Creep/run_uniform_grain_50.m)、[`run_uniform_grain_60.m`](Texture-Creep/run_uniform_grain_60.m)、[`run_uniform_grain_vshape.m`](Texture-Creep/run_uniform_grain_vshape.m) | 按等弧长布置 50 或 60 个晶粒起点，并分析或绘制一道与二道熔池中的晶粒。 |
| 815 ℃ 蠕变机制图 | [`draw-mechanism.mjs`](Texture-Creep/creep_mechanism_815C/draw-mechanism.mjs) | 用 Node.js 在脚本目录生成 HD50 与 HD70 的中英文 SVG。 |
| EBSD 汇报 | [`build.mjs`](Texture-Creep/.ebsd-ppt-build-20261117/build.mjs) | 构建中断蠕变汇报。运行需准备演示文稿构建工具、运行时依赖和两张输入图，并更新脚本中的输入路径。 |

例如，在仓库根目录启动 MATLAB 后可直接运行以下估算。

```matlab
addpath('Texture-Creep')
rhoGND = kam_to_gnd(0.50)
sigmaDisMPa = hx_dislocation_strengthening(rhoGND, 3.06, 815)
```

双熔池脚本还需要独立的 `hatch-texture` 模型代码，包括 `run_meltpool.m`。请将模型放在相对于 `Texture-Creep/` 的 `../Texture/hatch-texture/`，或把各脚本中的 `modelFolder` 指向模型目录。结果写入 `Texture-Creep/results/`。

从仓库根目录运行以下命令生成机制图。

```sh
node Texture-Creep/creep_mechanism_815C/draw-mechanism.mjs
```

## 版本与回退

蠕变曲线脚本与 Texture-Creep 脚本各有独立的提交记录，便于按文件查看版本。

查看版本历史：

```powershell
git log --follow --oneline -- creep_auto_steady_min_rate.m
```

将脚本恢复到改名后的某次提交，再以新提交记录回退（执行前先提交或备份当前未提交修改）：

```powershell
git restore --source <提交SHA> -- creep_auto_steady_min_rate.m
git add creep_auto_steady_min_rate.m
git commit -m "Restore creep script to an earlier version"
git push
```

也可以在 GitHub 文件页面的 **History** 中查看每次修改及对应代码。改名前的提交使用文件名 `creep_auto_steady.m`，可在对应的提交中查看或下载。

## 验证状态与仓库范围

蠕变曲线脚本已在本地以 Python 对区间映射和加权拟合做独立数值复核；未完成 MATLAB 端到端运行及交互按钮验证。历史数值复核用到的私有实验工作簿与 `.validation` 本地资料不随仓库发布。

仓库用于代码版本管理；`.gitignore` 排除实验工作簿、生成图表、MATLAB 临时文件和本地复核资料。

Texture-Creep 目录收录源代码。实验数据、生成图表和汇报文件由使用者自行准备或生成。
