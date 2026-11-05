# 蠕变应变曲线处理与稳态区间识别

MATLAB 脚本：读取时间—应变数据，自动识别近稳态候选区间，支持查看结果后人工修正范围并重新计算。

## 运行

1. 使用 MATLAB R2019a 或更新版本打开 [`creep_auto_steady.m`](creep_auto_steady.m)。
2. 修改顶部的 `filename`、工作表、数据范围与单位设置。仓库不包含实验数据，脚本中的本机输入路径需要替换。
3. 默认第一列是小时，第二列是百分数应变：数值 `1` 表示 `1%`。可通过 `time_unit`、`strain_unit` 调整。
4. 运行脚本，先查看自动识别图和区间。图窗支持缩放。
5. 点击“修改范围”，输入以小时计的起止时间，重新拟合速率与结束应变；可以多次修正。点击“确认并保存”结束并导出。

将 `enable_manual_review=false` 可直接导出自动结果。

## 方法与输出

- 使用真实时间坐标进行局部多项式平滑和局部回归求导，无需额外 MATLAB 工具箱。
- 自动排除初期快速减速段，以 R²≥0.98、CV、速率漂移等条件筛选近稳态候选区间。
- 当前自动规则优先最早合格起点，再选该起点下最长的合格区间；开头需通过三个局部窗口检查。
- 人工修正后重新计算原始应变的时间加权拟合斜率，单位 s⁻¹，并保留结束时刻的原始应变。
- 输出名为 `<输入文件名去掉扩展名>_creep_data_auto_steady.xlsx`。自动与最终结果分别保存在 `AutoSummary` 和 `SteadySummary`，各次修正保存在 `ManualHistory`。
- 图像单独保存为 PNG；人工修正后另保存 `_auto.png` 作为自动图对照。

完整阈值、字段和限制见[使用说明](使用说明_自动识别稳态.md)。这些条件是可调整的数值定义，不是 LPBF 材料通用标准，也不单独证明材料变形机制。

## 版本与回退

当前上传是初始基线，后续修改应分别提交，避免把多个算法调整混在同一次提交中。

查看版本历史：

```powershell
git log --oneline -- creep_auto_steady.m
```

将脚本恢复到某次提交，再以新提交记录回退（执行前先提交或备份当前未提交修改）：

```powershell
git restore --source <提交SHA> -- creep_auto_steady.m
git add creep_auto_steady.m
git commit -m "Restore creep script to an earlier version"
git push
```

也可以在 GitHub 文件页面的 **History** 中查看每次修改及对应代码。

## 验证状态与仓库范围

已在本地以 Python 对区间映射和加权拟合做独立数值复核；未完成 MATLAB 端到端运行及交互按钮验证。历史数值复核用到的私有实验工作簿与 `.validation` 本地资料不随仓库发布。

仓库用于代码版本管理；`.gitignore` 排除实验工作簿、生成图表、MATLAB 临时文件和本地复核资料。
