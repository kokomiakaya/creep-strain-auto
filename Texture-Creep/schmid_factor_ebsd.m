function [grainTable, summaryTable, distributionTable, maxTieTable] = schmid_factor_ebsd(ebsdFile)
% MTEX：统计 FCC 八面体滑移的晶粒最大 Schmid 因子。
% 启动 MTEX 后运行 schmid_factor_ebsd，或直接传入 EBSD 文件路径。

%% 参数
targetPhaseName = 'Ni-superalloy'; % 文件中 FCC 相的名称
loadAxis = [0 1 0];                % 导入后的样品坐标 [X Y Z]
grainAngleDeg = 10;                % 晶粒重建的错取向阈值（度）
minPixels = 5;                     % 每个晶粒至少包含的测点数
binEdges = linspace(0, 0.5, 51);   % 各组宽 0.01，末组包含 0.50
maxTieTolerance = 1e-10;           % 判定并列最大值的绝对数值容差
exportDpi = 900;                  % TIFF 导出分辨率（dpi）

validateattributes(loadAxis, {'numeric'}, {'real', 'finite', 'size', [1 3]});
axisLength = norm(loadAxis);
if axisLength == 0 || ~isfinite(axisLength)
    error('loadAxis 必须能归一化为单位向量。');
end
loadAxis = loadAxis / axisLength;

%% EBSD 导入与晶粒重建
if nargin == 0
    [fileName, pathName] = uigetfile({'*.ctf;*.ang;*.h5;*.osc', 'EBSD Files'}, ...
        '请选择您的 EBSD 数据文件');
    if isequal(fileName, 0)
        [grainTable, summaryTable, distributionTable, maxTieTable] = deal(table());
        return;
    end
    ebsdFile = fullfile(pathName, fileName);
end
[pathName, baseName, extension] = fileparts(char(ebsdFile));
fprintf('正在加载 %s\n', char(ebsdFile));
ebsd = EBSD.load(ebsdFile, 'convertSpatial2EulerReferenceFrame');

phaseList = ebsd.mineralList;
phaseMatch = find(strcmpi(phaseList, targetPhaseName), 1);
if isempty(phaseMatch)
    error('找不到相 "%s"。请修改 targetPhaseName。文件中的相为 %s。', ...
        targetPhaseName, strjoin(phaseList, ', '));
end
targetPhaseName = phaseList{phaseMatch};
ebsdPhase = ebsd(targetPhaseName);
if isempty(ebsdPhase)
    error('相 "%s" 中没有测点。', targetPhaseName);
end

% 用完整相图重建，保留目标相与其他相的界面。面积按重建的二维多边形计算。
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
grainCount = numel(pixelCount);
if grainCount == 0
    error('相 "%s" 中没有满足最少 %d 个测点要求的晶粒。', ...
        targetPhaseName, minPixels);
end

%% 单轴加载下的最大绝对 Schmid 因子
slip = slipSystem.fcc(ebsdPhase.CS);
slip = slip.symmetrise('antipodal'); % {111}<110>，正负滑移方向合并
slipCount = length(slip);
if slipCount ~= 12
    error('未生成 12 个 FCC 八面体滑移系，请检查目标相的晶体对称性。');
end

% 将同一个样品加载方向转入各晶粒的晶体坐标系。
loadSample = vector3d(loadAxis(1), loadAxis(2), loadAxis(3));
loadCrystal = inv(grains.meanOrientation) * loadSample;
sfBySystem = slip.SchmidFactor(loadCrystal); % 行为晶粒，列为滑移系
if ~isequal(size(sfBySystem), [grainCount, slipCount]) || any(~isfinite(sfBySystem(:)))
    error('未得到每个晶粒在 12 个滑移系上的有效 Schmid 因子。');
end
sfAbs = abs(sfBySystem);
sfMax = max(sfAbs, [], 2);
if any(sfMax <= 0 | sfMax > 0.5 + 1e-10)
    error('最大绝对 Schmid 因子超出物理范围，请检查目标相和取向。');
end
% 用同一判定列出并列取得 |m| 最大值的滑移系及其数量。
isMaxSlip = abs(sfAbs - sfMax) <= maxTieTolerance;
maxSlipCount = sum(isMaxSlip, 2);
sfMax = min(sfMax, 0.5); % 消除 0.50 处可能出现的浮点舍入误差

% 用晶体坐标系中的 (h k l)[u v w] 标记滑移面与滑移方向。
slipIndices = round([slip.n.hkl, slip.b.uvw]);
slipLabels = compose('(%d %d %d)[%d %d %d]', slipIndices);
maxSlipLabels = strings(grainCount, 1);
for grainIdx = 1:grainCount
    maxSlipLabels(grainIdx) = strjoin(slipLabels(isMaxSlip(grainIdx, :)), ' | ');
end

%% 晶粒统计与分组
grainId = grains.id;
grainArea = area(grains);
grainArea = grainArea(:);
totalArea = sum(grainArea);
if any(~isfinite(grainArea) | grainArea < 0) || ~isfinite(totalArea) || totalArea <= 0
    error('晶粒面积无效，无法计算面积加权统计。');
end
areaFraction = grainArea / totalArea;
meanArithmetic = mean(sfMax);
meanAreaWeighted = sum(areaFraction .* sfMax);
meanGeometric = exp(mean(log(sfMax)));

grainTable = table(grainId(:), pixelCount(:), grainArea, areaFraction, sfMax, ...
    maxSlipCount, maxSlipLabels, ...
    'VariableNames', {'GrainID', 'PixelCount', 'GrainArea', 'AreaFraction', ...
    'MaxSchmidFactor', 'MaxSchmidSlipCount', 'MaxSchmidSlipSystems'});
summaryTable = table({[baseName extension]}, {targetPhaseName}, ...
    loadAxis(1), loadAxis(2), loadAxis(3), grainAngleDeg, minPixels, grainCount, totalArea, ...
    meanArithmetic, meanAreaWeighted, meanGeometric, maxTieTolerance, ...
    'VariableNames', {'EBSDFile', 'Phase', 'LoadX', 'LoadY', 'LoadZ', ...
    'GrainAngleDeg', 'MinPixels', 'GrainCount', 'TotalGrainArea', ...
    'ArithmeticMean', 'AreaWeightedMean', 'GeometricMean', 'MaxTieTolerance'});

binIndex = discretize(sfMax, binEdges);
binCount = numel(binEdges) - 1;
grainsPerBin = accumarray(binIndex, 1, [binCount, 1]);
areaPerBin = accumarray(binIndex, areaFraction, [binCount, 1]);
leftEdge = binEdges(1:end-1).';
rightEdge = binEdges(2:end).';
distributionTable = table(leftEdge, rightEdge, grainsPerBin, grainsPerBin / grainCount, areaPerBin, ...
    'VariableNames', {'BinLeft', 'BinRight', 'GrainCount', 'GrainFraction', 'AreaFraction'});

slipCountValues = (1:slipCount).';
grainsPerSlipCount = accumarray(maxSlipCount, 1, [slipCount, 1]);
areaPerSlipCount = accumarray(maxSlipCount, areaFraction, [slipCount, 1]);
maxTieTable = table(slipCountValues, grainsPerSlipCount, grainsPerSlipCount / grainCount, ...
    areaPerSlipCount, 'VariableNames', {'MaxSchmidSlipCount', 'GrainCount', ...
    'GrainFraction', 'AreaFraction'});

% 并列时等分该晶粒的计数和截面积，使两组占比各自合计为 100%。
grainWeights = [1 ./ (grainCount * maxSlipCount), areaFraction ./ maxSlipCount];
slipFractions = double(isMaxSlip.') * grainWeights;
slipDistributionTable = table(slipLabels, slipFractions(:, 1), slipFractions(:, 2), ...
    'VariableNames', {'SlipSystem', 'GrainFraction', 'AreaFraction'});

%% 导出 CSV 到 EBSD 文件所在目录
prefix = fullfile(pathName, [baseName '_Schmid_']);
writetable(grainTable, [prefix 'grains.csv'], 'Encoding', 'UTF-8');
writetable(summaryTable, [prefix 'summary.csv'], 'Encoding', 'UTF-8');
writetable(distributionTable, [prefix 'distribution.csv'], 'Encoding', 'UTF-8');
writetable(maxTieTable, [prefix 'max_ties.csv'], 'Encoding', 'UTF-8');
writetable(slipDistributionTable, [prefix 'slip_system_distribution.csv'], 'Encoding', 'UTF-8');
disp(summaryTable);
fprintf('CSV 文件前缀 %s\n', prefix);

%% 晶粒空间分布图与直方图
mapFigure = figure('Name', 'Maximum Schmid factor map');
plot(grains, sfMax);
title(sprintf('Maximum Schmid factor, load [%g %g %g]', loadAxis));
mtexColorbar('title', 'Maximum Schmid factor');

binCenters = (leftEdge + rightEdge) / 2;
distributionFigure = figure('Name', 'Maximum Schmid factor distributions');
subplot(2, 1, 1);
bar(binCenters, 100 * distributionTable.GrainFraction, 1);
xlim([binEdges(1), binEdges(end)]);
ylabel('Grain fraction (%)');
xline(meanArithmetic, '--', sprintf('Grain mean = %.4f', meanArithmetic), ...
    'Color', [0.75 0.18 0.12], 'LineWidth', 1.5, ...
    'LabelOrientation', 'horizontal', 'LabelHorizontalAlignment', 'left');

subplot(2, 1, 2);
bar(binCenters, 100 * distributionTable.AreaFraction, 1);
xlim([binEdges(1), binEdges(end)]);
xlabel('Maximum Schmid factor');
ylabel('Area fraction (%)');
xline(meanAreaWeighted, '--', sprintf('Area-weighted mean = %.4f', meanAreaWeighted), ...
    'Color', [0.75 0.18 0.12], 'LineWidth', 1.5, ...
    'LabelOrientation', 'horizontal', 'LabelHorizontalAlignment', 'left');

maxTieFigure = figure('Name', 'Slip systems sharing the maximum Schmid factor');
bar(slipCountValues, 100 * [maxTieTable.GrainFraction, maxTieTable.AreaFraction]);
xticks(slipCountValues);
xlabel('Number of slip systems at the maximum |m|');
ylabel('Fraction (%)');
legend('Grain fraction', 'Area fraction', 'Location', 'best');

slipSystemFigure = figure('Name', 'Maximum Schmid factor by slip system', 'Color', 'w', ...
    'Position', [100 100 940 650]);
slipPercentages = 100 * slipFractions;
bars = barh(slipCountValues, slipPercentages, 'grouped');
yticks(slipCountValues);
yticklabels(slipLabels);
set(gca, 'YDir', 'reverse', 'TickLabelInterpreter', 'none', 'XGrid', 'on');
ylim([0.5, slipCount + 0.5]);
xMax = max(slipPercentages(:));
xlim([0, 1.18 * xMax]);
xlabel('Fraction (%)');
ylabel('Slip system (h k l)[u v w]');
title(sprintf('%s - slip systems at maximum |m|, load [%g %g %g]', ...
    baseName, loadAxis), 'Interpreter', 'none');
legend(bars, {'Grain fraction', 'Area fraction'}, 'Location', 'southoutside', ...
    'Orientation', 'horizontal');
drawnow;
for barIdx = 1:numel(bars)
    labels = compose('%.2f%%', slipPercentages(:, barIdx));
    text(bars(barIdx).YEndPoints + 0.015 * xMax, bars(barIdx).XEndPoints, labels, ...
        'VerticalAlignment', 'middle', 'FontSize', 9);
end

%% 导出 900 dpi TIFF 到 EBSD 文件所在目录
figureHandles = [mapFigure, distributionFigure, maxTieFigure, slipSystemFigure];
figureSuffixes = {'map.tif', 'distribution.tif', 'max_ties.tif', 'slip_system_distribution.tif'};
for figureIdx = 1:numel(figureHandles)
    figurePath = [prefix figureSuffixes{figureIdx}];
    exportgraphics(figureHandles(figureIdx), figurePath, ...
        'Resolution', exportDpi, 'BackgroundColor', 'white');
    fprintf('已导出 %d dpi TIFF %s\n', exportDpi, figurePath);
end
end
