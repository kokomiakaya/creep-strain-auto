function [pointTable, grainTable, summaryTable, distributionTable] = taylor_factor_ebsd_points(ebsdFile)
% MTEX：逐个 EBSD 测点计算 Ni 基 FCC 相的单轴 Taylor 因子。
% 启动 MTEX 后运行 taylor_factor_ebsd_points，或直接传入 EBSD 文件路径。

%% 参数
targetPhaseName = '';             % 留空时按相列表选首个非 notIndexed 相，也可手动指定
loadAxis = [0 1 0];                % 导入后的样品坐标 [X Y Z]
grainAngleDeg = 10;                % 晶粒重建阈值（度），用于晶粒归属和汇总
batchSize = 5000;                  % 每批求解的取向数
distributionBinWidth = 0.05;       % Taylor 因子分箱宽度
exportDpi = 900;                   % TIFF 导出分辨率（dpi）

validateattributes(loadAxis, {'numeric'}, {'real', 'finite', 'size', [1 3]});
axisLength = norm(loadAxis);
if axisLength == 0 || ~isfinite(axisLength)
    error('loadAxis 必须能归一化为单位向量。');
end
loadAxis = loadAxis / axisLength;

%% 导入 EBSD 并选取原始已索引测点
if nargin == 0
    [fileName, pathName] = uigetfile({'*.ctf;*.ang;*.h5;*.osc', 'EBSD Files'}, ...
        '请选择您的 EBSD 数据文件');
    if isequal(fileName, 0)
        [pointTable, grainTable, summaryTable, distributionTable] = deal(table());
        return;
    end
    ebsdFile = fullfile(pathName, fileName);
end
[pathName, baseName, extension] = fileparts(char(ebsdFile));
fprintf('正在加载 %s\n', char(ebsdFile));
ebsd = EBSD.load(ebsdFile, 'convertSpatial2EulerReferenceFrame');

phaseList = ebsd.mineralList;
if isempty(targetPhaseName)
    phaseMatch = find(~strcmpi(phaseList, 'notIndexed'), 1);
    if isempty(phaseMatch)
        error('文件相列表中没有有效的晶体相。');
    end
else
    phaseMatch = find(strcmpi(phaseList, targetPhaseName), 1);
    if isempty(phaseMatch)
        error('找不到相 "%s"。请修改 targetPhaseName。文件中的相为 %s。', ...
            targetPhaseName, strjoin(phaseList, ', '));
    end
end
targetPhaseName = phaseList{phaseMatch};
ebsdPhase = ebsd(targetPhaseName);
if isempty(ebsdPhase)
    error('相 "%s" 中没有可用于计算的已索引测点。', targetPhaseName);
end

%% 逐点计算单轴 Taylor 因子
% 与 Taylor_factor.m 的 q_y 一致，Y 轴主应变为 diag([-0.5, 1, -0.5])。
n = loadAxis(:);
strainSample = strainTensor(1.5 * (n * n.') - 0.5 * eye(3));
slip = slipSystem.fcc(ebsdPhase.CS);
if length(slip.symmetrise('antipodal')) ~= 12
    error('未生成 12 个 FCC 八面体滑移系，请检查目标相的晶体对称性。');
end
slip = slip.symmetrise;

fprintf('分析相 %s，样品坐标加载轴 [%g %g %g]\n', targetPhaseName, loadAxis);
M = solveTaylor(ebsdPhase.orientations, strainSample, slip, batchSize, '测点');

%% 晶粒重建和测点归属
fprintf('正在重建晶粒并汇总逐点结果。\n');
% MTEX 6 直接返回晶粒 ID，MTEX 7 返回带 ID 的 EBSD 对象。
[grains, grainAssignment] = calcGrains(ebsd, 'angle', grainAngleDeg * degree);
if isa(grainAssignment, 'EBSD')
    grainAssignment = grainAssignment.grainId;
end
pointId = ebsdPhase.id;
allPointIds = ebsd.id;
[~, pointRows] = ismember(pointId(:), allPointIds(:));
pointGrainId = grainAssignment(pointRows);
pointGrainId = pointGrainId(:);
position = ebsdPhase.pos;
pointTable = table(pointId(:), pointGrainId, position.x(:), position.y(:), M, ...
    'VariableNames', {'PointID', 'GrainID', 'X', 'Y', 'TaylorFactor'});

%% 按晶粒汇总逐点结果，并与晶粒平均取向的结果对照
grains = grains(targetPhaseName);
targetGrainIds = grains.id;
targetGrainIds = targetGrainIds(:);
[assigned, grainIndex] = ismember(pointGrainId, targetGrainIds);
[grainRows, ~, groups] = unique(grainIndex(assigned));
grainId = targetGrainIds(grainRows);
grainStats = zeros(0, 5);
MAtMeanOrientation = zeros(0, 1);
if ~isempty(grainRows)
    grainStats = splitapply(@(v) [numel(v), mean(v), std(v), ...
        reshape(prctile(v, [10 90]), 1, 2)], M(assigned), groups);
    MAtMeanOrientation = solveTaylor(grains(grainRows).meanOrientation, ...
        strainSample, slip, batchSize, '晶粒平均取向');
end

grainTable = table(grainId, grainStats(:,1), grainStats(:,2), grainStats(:,3), ...
    grainStats(:,4), grainStats(:,5), MAtMeanOrientation, ...
    grainStats(:,2) - MAtMeanOrientation, 'VariableNames', ...
    {'GrainID', 'PointCount', 'PointMeanM', 'PointStdM', 'PointP10M', ...
     'PointP90M', 'MAtMeanOrientation', 'PointMeanMinusMAtMeanOrientation'});

%% 逐点统计与输出
pointCount = numel(M);
meanM = mean(M);
summaryTable = table({[baseName extension]}, {targetPhaseName}, {char(ebsdPhase.scanUnit)}, ...
    loadAxis(1), loadAxis(2), loadAxis(3), grainAngleDeg, pointCount, ...
    height(grainTable), nnz(~assigned), meanM, std(M), median(M), min(M), max(M), ...
    'VariableNames', {'EBSDFile', 'Phase', 'ScanUnit', 'LoadX', 'LoadY', 'LoadZ', ...
    'GrainAngleDeg', 'PointCount', 'GrainCount', 'UnassignedPointCount', ...
    'PointMeanM', 'PointStdM', 'PointMedianM', 'PointMinM', 'PointMaxM'});
disp(summaryTable);

[pointsPerBin, binEdges] = histcounts(M, 'BinWidth', distributionBinWidth);
distributionTable = table(binEdges(1:end-1).', binEdges(2:end).', ...
    pointsPerBin(:), pointsPerBin(:) / pointCount, ...
    'VariableNames', {'BinLeft', 'BinRight', 'PointCount', 'PointFraction'});

prefix = fullfile(pathName, [baseName '_Taylor_points_']);
fprintf('正在导出统计表和图像。\n');
writetable(pointTable, [prefix 'values.csv'], 'Encoding', 'UTF-8');
writetable(grainTable, [prefix 'grain_summary.csv'], 'Encoding', 'UTF-8');
writetable(summaryTable, [prefix 'summary.csv'], 'Encoding', 'UTF-8');
writetable(distributionTable, [prefix 'distribution.csv'], 'Encoding', 'UTF-8');

%% 逐点分布图、独立色标与比例尺
mapFigure = figure('Name', 'Pointwise Taylor factor map', 'Color', 'white');
mapAxes = axes(mapFigure, 'Position', [0 0 1 1]);
plot(ebsdPhase, M, 'parent', mapAxes, 'micronbar', 'off', 'coordinates', 'off');
axis(mapAxes, 'off');
aztecNodes = [0 0 1; 0 1 0; 1 1 0; 1 0.5 0; 1 0 0];
aztecMap = interp1(0:0.25:1, aztecNodes, linspace(0, 1, 256));
colormap(mapAxes, aztecMap);
mapFile = [prefix 'map.tif'];
exportgraphics(mapAxes, mapFile, ...
    'Resolution', exportDpi, 'BackgroundColor', 'white');
exportTaylorLegend([prefix 'legend.jpg'], aztecMap, mapAxes.CLim, meanM, exportDpi);
exportScaleBar([prefix 'scalebar.tif'], mapFile, mapAxes, char(ebsdPhase.scanUnit), exportDpi);

%% 测点比例直方图
distributionFigure = figure('Name', 'Pointwise Taylor factor distribution');
histogram('BinEdges', binEdges, 'BinCounts', 100 * distributionTable.PointFraction.');
xlim([binEdges(1), binEdges(end)]);
xlabel('Taylor factor M');
ylabel('EBSD point fraction (%)');
xline(meanM, '--', sprintf('Mean = %.3f', meanM), 'LabelOrientation', 'horizontal');
exportgraphics(distributionFigure, [prefix 'distribution.tif'], ...
    'Resolution', exportDpi, 'BackgroundColor', 'white');

fprintf('已导出逐点结果，文件前缀：%s\n', prefix);
end

function exportTaylorLegend(fileName, colorMap, colorLimits, meanM, dpi)
fig = figure('Visible', 'off', 'Color', 'white', 'Units', 'pixels', ...
    'Position', [100 100 440 46], 'PaperPositionMode', 'auto');
ax = axes(fig, 'Position', [0 0 1 1]);
barBounds = [0.56 0.24 0.25 0.52];
rgbStrip = repmat(reshape(colorMap, 1, [], 3), 2, 1, 1);
halfStepX = barBounds(3) / (2 * size(rgbStrip,2));
halfStepY = barBounds(4) / (2 * size(rgbStrip,1));
x = [barBounds(1) + halfStepX, sum(barBounds([1 3])) - halfStepX];
y = [barBounds(2) + halfStepY, sum(barBounds([2 4])) - halfStepY];
image(ax, x, y, rgbStrip);
set(ax, 'XLim', [0 1], 'YLim', [0 1], 'YDir', 'normal', 'Visible', 'off');
rectangle(ax, 'Position', barBounds, 'EdgeColor', 'k', 'LineWidth', 1.1);
textStyle = {'FontName', 'Times New Roman', 'FontSize', 14, 'FontWeight', 'bold', ...
    'VerticalAlignment', 'middle', 'Interpreter', 'none'};
text(ax, 0.035, 0.5, sprintf('Average: %.3f', meanM), textStyle{:});
text(ax, 0.55, 0.5, sprintf('%.4g', colorLimits(1)), ...
    'HorizontalAlignment', 'right', textStyle{:});
text(ax, 0.82, 0.5, sprintf('%.4g', colorLimits(2)), textStyle{:});
print(fig, fileName, '-djpeg100', sprintf('-r%d', dpi));
close(fig);
end

function exportScaleBar(fileName, mapFile, mapAxes, scanUnit, dpi)
% 将地图的水平视场宽度换算为实际导出像素，比例尺和主图可按原像素尺寸配用。
screenRight = cross(mapAxes.CameraTarget - mapAxes.CameraPosition, mapAxes.CameraUpVector);
screenRight = screenRight / norm(screenRight);
mapSpan = abs(screenRight(1:2)) * [diff(mapAxes.XLim); diff(mapAxes.YLim)];
[suggested, unit, unitFactor] = switchUnit(0.1 * mapSpan, scanUnit);
roundLengths = [1 2 5 10 15 20 25 50 75 100 125 150 200 500 750];
[~, closest] = min(abs(roundLengths - suggested));
scaleLength = roundLengths(closest);
mapInfo = imfinfo(mapFile);
barPixels = max(1, round(mapInfo.Width * scaleLength * unitFactor / mapSpan));
if strcmp(unit, 'um')
    unit = [char(181) 'm'];
end

fontSize = 14;
fontPixels = fontSize * dpi / 72;
canvas = [ceil(max(barPixels + fontPixels, 4.2 * fontPixels)), ceil(1.6 * fontPixels)];
fig = figure('Visible', 'off', 'Color', 'white', 'PaperUnits', 'inches', ...
    'PaperPositionMode', 'manual', 'PaperPosition', [0 0 canvas / dpi]);
ax = axes(fig, 'Position', [0 0 1 1], 'XLim', [0 canvas(1)], 'YLim', [0 canvas(2)], ...
    'Visible', 'off');
rectangle(ax, 'Position', [(canvas(1) - barPixels) / 2, 0.19 * fontPixels, ...
    barPixels, 0.16 * fontPixels], 'FaceColor', 'k', 'EdgeColor', 'none');
text(ax, canvas(1) / 2, 0.45 * fontPixels, sprintf('%g %s', scaleLength, unit), ...
    'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
    'FontName', 'Times New Roman', 'FontSize', fontSize, 'FontWeight', 'bold', 'Interpreter', 'none');
print(fig, fileName, '-dtiff', sprintf('-r%d', dpi));
close(fig);
end

function M = solveTaylor(orientations, strainSample, slip, batchSize, label)
count = length(orientations);
M = zeros(count, 1);
lastPercent = 0;
fprintf('%s Taylor 因子进度：0%%\n', label);
for first = 1:batchSize:count
    last = min(first + batchSize - 1, count);
    strainCrystal = inv(orientations(first:last)) * strainSample; %#ok<MINV>
    batchM = calcTaylor(strainCrystal, slip, 'silent');
    if ~isnumeric(batchM) || numel(batchM) ~= last - first + 1 || ...
            any(~isfinite(batchM(:)) | batchM(:) <= 0)
        error(['%s %d–%d 未得到有效 Taylor 因子。请检查 MTEX、' ...
            '线性规划求解器和 EBSD 取向。'], label, first, last);
    end
    M(first:last) = batchM(:);
    percent = floor(100 * last / count);
    if percent > lastPercent
        fprintf('%s Taylor 因子进度：%d%%\n', label, percent);
        lastPercent = percent;
    end
end
end

