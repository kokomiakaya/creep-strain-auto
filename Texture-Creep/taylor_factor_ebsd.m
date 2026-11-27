%% MTEX：Ni 基 FCC 相的晶粒 Taylor 因子
% 在已启动 MTEX 的 MATLAB 中运行此脚本，再选择 EBSD 文件。
clear; clc; close all;

%% 参数
targetPhaseName = 'Ni-superalloy'; % 填写 EBSD 文件中的 FCC 相名称
loadAxis = [0 1 0];                % 加载轴在导入后的样品坐标中的 [X Y Z]
grainAngleDeg = 10;                % 晶粒重建的错取向阈值（度）
minPixels = 5;                     % 保留至少含 5 个测点的晶粒
distributionBinWidth = 0.05;       % Taylor 因子分箱宽度
taylorColorLimits = [2.2 3.7];     % 晶粒图和独立图例共用的色限
exportDpi = 900;                   % 图像导出分辨率（dpi）
showIPF = true;                    % 绘制原脚本的 IPF-Y 图和图例

validateattributes(loadAxis, {'numeric'}, {'real', 'finite', 'size', [1 3]});
if norm(loadAxis) == 0
    error('loadAxis 必须是非零向量。');
end
loadAxis = loadAxis / norm(loadAxis);

%% EBSD 导入
[fileName, pathName] = uigetfile({'*.ctf;*.ang;*.h5;*.osc', 'EBSD Files'}, ...
    '请选择您的 EBSD 数据文件');
if isequal(fileName, 0)
    disp('用户取消了文件选择');
    return;
end

fullFilePath = fullfile(pathName, fileName);
fprintf('正在加载 %s\n', fullFilePath);
ebsd = EBSD.load(fullFilePath, 'convertSpatial2EulerReferenceFrame');

phaseList = ebsd.mineralList;
phaseMatch = find(strcmpi(phaseList, targetPhaseName), 1);
if isempty(phaseMatch)
    error('找不到相 "%s"。请修改 targetPhaseName。文件中的相为 %s。', ...
        targetPhaseName, strjoin(phaseList, ', '));
end
targetPhaseName = phaseList{phaseMatch};
ebsd_phase = ebsd(targetPhaseName);
if isempty(ebsd_phase)
    error('相 "%s" 中没有测点。', targetPhaseName);
end
fprintf('分析相 %s，样品坐标加载轴 [%g %g %g]\n', targetPhaseName, loadAxis);

%% 晶粒重建
% 用完整相图重建，保留其他相与目标相之间的边界。
grains = calcGrains(ebsd, 'angle', grainAngleDeg * degree);
grains = grains(targetPhaseName);
if isprop(grains, 'numPixel')
    pixelCount = grains.numPixel;
else
    pixelCount = grains.grainSize;
end
keep = pixelCount(:) >= minPixels;
grains = grains(keep);
pixelCount = pixelCount(keep);
if isempty(grains)
    error('相 "%s" 中没有满足最少 %d 个测点要求的晶粒。', ...
        targetPhaseName, minPixels);
end

%% 单轴 Taylor 因子
% n 为样品坐标中的单位加载轴。施加轴向拉伸，两个横向方向等量收缩。
% 主应变为 [1, -0.5, -0.5]，迹为零。
n = loadAxis(:);
strainSample = strainTensor(1.5 * (n * n.') - 0.5 * eye(3));
slip = slipSystem.fcc(ebsd_phase.CS); % {111}<110>，各滑移系 CRSS 相等
slip = slip.symmetrise;

% 用各晶粒的平均取向把样品应变旋转到晶体坐标系。
ori = grains.meanOrientation;
strainCrystal = inv(ori) * strainSample; %#ok<MINV>
M = calcTaylor(strainCrystal, slip);
if ~isnumeric(M) || numel(M) ~= numel(pixelCount) || any(~isfinite(M(:)) | M(:) <= 0)
    error(['calcTaylor 未返回每个晶粒的有效正值。请检查 MTEX 版本、' ...
        '线性规划求解器以及 EBSD 相和取向。']);
end
M = M(:);

%% 统计与导出
% 面积取自重建后的晶粒多边形，单位为 EBSD 扫描长度单位的平方。
grainArea = area(grains);
grainArea = grainArea(:);
if any(~isfinite(grainArea) | grainArea < 0) || sum(grainArea) <= 0
    error('晶粒面积无效，无法计算面积加权统计。');
end
grainId = grains.id;
grainTable = table(grainId(:), pixelCount(:), grainArea, M, ...
    'VariableNames', {'GrainID', 'PixelCount', 'GrainArea', 'TaylorFactor'});

totalArea = sum(grainArea);
meanGrain = mean(M);
meanAreaWeighted = sum(grainArea .* M) / totalArea;
summaryTable = table({fileName}, {targetPhaseName}, loadAxis(1), loadAxis(2), ...
    loadAxis(3), grainAngleDeg, minPixels, numel(M), meanGrain, std(M), ...
    median(M), min(M), max(M), meanAreaWeighted, ...
    'VariableNames', {'EBSDFile', 'Phase', 'LoadX', 'LoadY', 'LoadZ', ...
    'GrainAngleDeg', 'MinPixels', 'GrainCount', 'MeanM', 'StdM', ...
    'MedianM', 'MinM', 'MaxM', 'AreaWeightedMeanM'});
disp(summaryTable);

% 共用分箱统计晶粒数和晶粒面积，末组包含右边界。
[grainsPerBin, binEdges, binIndex] = histcounts(M, 'BinWidth', distributionBinWidth);
areaPerBin = accumarray(binIndex(:), grainArea, [numel(grainsPerBin), 1]);
leftEdge = binEdges(1:end-1).';
rightEdge = binEdges(2:end).';
distributionTable = table(leftEdge, rightEdge, grainsPerBin(:), ...
    grainsPerBin(:) / numel(M), areaPerBin / totalArea, ...
    'VariableNames', {'BinLeft', 'BinRight', 'GrainCount', 'GrainFraction', 'AreaFraction'});

[~, baseName] = fileparts(fileName);
grainCsv = fullfile(pathName, [baseName '_Taylor_grains.csv']);
summaryCsv = fullfile(pathName, [baseName '_Taylor_summary.csv']);
distributionCsv = fullfile(pathName, [baseName '_Taylor_distribution.csv']);
writetable(grainTable, grainCsv, 'Encoding', 'UTF-8');
writetable(summaryTable, summaryCsv, 'Encoding', 'UTF-8');
writetable(distributionTable, distributionCsv, 'Encoding', 'UTF-8');
fprintf('已导出晶粒表 %s\n', grainCsv);
fprintf('已导出汇总表 %s\n', summaryCsv);
fprintf('已导出分布表 %s\n', distributionCsv);

%% Taylor 因子晶粒分布图与直方图
mapFigure = figure('Name', 'Grain Taylor factor map');
plot(grains, M);
title(sprintf('Grain Taylor factor, load [%g %g %g]', loadAxis));
% AZtec 五节点色带：蓝、绿、黄、橙、红，等间距线性插值。
aztecNodes = [0 0 1; 0 1 0; 1 1 0; 1 0.5 0; 1 0 0];
aztecMap = interp1(0:0.25:1, aztecNodes, linspace(0, 1, 256));
taylorTicks = linspace(taylorColorLimits(1), taylorColorLimits(2), 6);
taylorTickLabels = compose('%.4g', taylorTicks);
mtexColorMap(mapFigure, aztecMap);
clim(gca, taylorColorLimits);
mapColorbar = mtexColorbar('title', 'Taylor factor M');
mapColorbar.Ticks = taylorTicks;
mapColorbar.TickLabels = taylorTickLabels;

mapTiff = fullfile(pathName, [baseName '_Taylor_map.tif']);
exportgraphics(mapFigure, mapTiff, ...
    'Resolution', exportDpi, 'BackgroundColor', 'white');
fprintf('已导出 %d dpi TIFF %s\n', exportDpi, mapTiff);

%% 导出独立 AZtec 图例
legendFigure = figure('Name', 'AZtec Taylor factor legend', 'Visible', 'off', ...
    'Color', 'white', 'Units', 'pixels', 'Position', [100 100 178 318], ...
    'PaperPositionMode', 'auto');
legendAxes = axes(legendFigure, 'Visible', 'off', 'Position', [0.03 0.09 0.18 0.77]);
colormap(legendAxes, aztecMap);
clim(legendAxes, taylorColorLimits);
aztecColorbar = colorbar(legendAxes);
set(aztecColorbar, 'Position', [0.29 0.09 0.18 0.77], ...
    'Ticks', taylorTicks, 'TickLabels', taylorTickLabels, ...
    'FontName', 'Arial', 'FontSize', 12, 'TickDirection', 'out', ...
    'TickLength', 0.035, 'LineWidth', 0.65);
annotation(legendFigure, 'textbox', [0.06 0.88 0.88 0.09], ...
    'String', 'Taylor factor {\itM}', 'Interpreter', 'tex', ...
    'FontName', 'Arial', 'FontSize', 13, 'HorizontalAlignment', 'center', ...
    'VerticalAlignment', 'middle', 'EdgeColor', 'none', 'Margin', 0);
legendJpg = fullfile(pathName, [baseName '_Taylor_AZtec_legend.jpg']);
print(legendFigure, legendJpg, '-djpeg100', sprintf('-r%d', exportDpi));
close(legendFigure);
fprintf('已导出 AZtec 图例 %s\n', legendJpg);

%% Taylor 因子直方图
distributionFigure = figure('Name', 'Taylor factor distributions');
meanLineStyle = {'Color', [0.7 0.15 0.12], 'LineWidth', 1.5, ...
    'LabelOrientation', 'horizontal'};
subplot(2, 1, 1);
histogram('BinEdges', binEdges, 'BinCounts', 100 * distributionTable.GrainFraction.');
xlim([binEdges(1), binEdges(end)]);
ylabel('Grain fraction (%)');
xline(meanGrain, '--', sprintf('Mean = %.3f', meanGrain), meanLineStyle{:});

subplot(2, 1, 2);
histogram('BinEdges', binEdges, 'BinCounts', 100 * distributionTable.AreaFraction.');
xlim([binEdges(1), binEdges(end)]);
xlabel('Taylor factor M');
ylabel('Area fraction (%)');
xline(meanAreaWeighted, '--', sprintf('Area-weighted mean = %.3f', meanAreaWeighted), ...
    meanLineStyle{:});

distributionTiff = fullfile(pathName, [baseName '_Taylor_distribution.tif']);
exportgraphics(distributionFigure, distributionTiff, ...
    'Resolution', exportDpi, 'BackgroundColor', 'white');
fprintf('已导出 %d dpi TIFF %s\n', exportDpi, distributionTiff);

%% IPF-Y 图和图例
if showIPF
    ipfKey = ipfTSLKey(ebsd_phase.CS);
    ipfKey.inversePoleFigureDirection = vector3d.Y;
    colors = ipfKey.orientation2color(ebsd_phase.orientations);
    figure;
    plot(ebsd_phase, colors);
    title('IPF-Y');

    figure;
    plot(ipfKey);
end
