function [fig, filledPointIds] = preview_ipf_y_cleanup(ebsdFile, outputFile)
% MTEX：对比原始与孤立未索引点补色后的 IPF-Y 图。
% 运行 preview_ipf_y_cleanup 选择文件，或传入 EBSD 文件和预览 JPG 路径。

targetPhaseName = ''; % 留空选首个已索引相，多相文件可指定目标相名
grainAngleDeg = 10;

if nargin == 0
    [fileName, pathName] = uigetfile({'*.ctf;*.ang;*.h5;*.osc', 'EBSD Files'}, ...
        '选择用于 IPF-Y 补色预览的 EBSD 文件');
    if isequal(fileName, 0)
        fig = gobjects(0);
        filledPointIds = zeros(0, 1);
        return;
    end
    ebsdFile = fullfile(pathName, fileName);
end
[pathName, baseName] = fileparts(char(ebsdFile));
if nargin < 2 || isempty(outputFile)
    outputFile = fullfile(pathName, [baseName '_IPF_Y_cleanup_preview.jpg']);
end

ebsd = EBSD.load(ebsdFile, 'convertSpatial2EulerReferenceFrame');
phaseNames = ebsd.mineralList;
if isempty(targetPhaseName)
    phaseMatch = ebsd.indexedPhasesId;
else
    phaseMatch = find(strcmpi(phaseNames, targetPhaseName), 1);
end
if isempty(phaseMatch)
    error('找不到用于预览的目标相。请检查 EBSD 索引状态和 targetPhaseName。');
end
phaseMatch = phaseMatch(1);
phaseIds = ebsd.phaseId;
isIndexed = ebsd.isIndexed;
pointMask = isIndexed(:) & phaseIds(:) == phaseMatch;
target = ebsd(pointMask);
if isempty(target)
    error('相 "%s" 中没有已索引测点。', phaseNames{phaseMatch});
end

%% 用同一晶粒的原始邻点估算孤立未索引点的取向，仅供预览
filledRows = zeros(0, 1);
neighborPoints = zeros(0, 1);
missingCount = nnz(~isIndexed);
if missingCount > 0
    [~, grainIds] = calcGrains(ebsd, 'angle', grainAngleDeg * degree);
    if isa(grainIds, 'EBSD')
        grainIds = grainIds.grainId;
    end
    [filledRows, neighborPoints] = isolatedPoints(ebsd, pointMask, isIndexed(:), grainIds(pointMask));
end

ori = target.orientations;
ipfKey = ipfTSLKey(target.CS);
ipfKey.inversePoleFigureDirection = vector3d.Y;
colors = nan(length(ebsd), 3);
colors(pointMask, :) = ipfKey.orientation2color(ori);
if ~isempty(filledRows)
    filledOri = ori(neighborPoints(:,1));
    for k = 1:numel(filledRows)
        % MTEX 的取向均值先考虑晶体对称等价，再做平均。
        filledOri(k) = mean(ori(neighborPoints(k,:)));
    end
    colors(filledRows, :) = ipfKey.orientation2color(filledOri);
end
ids = ebsd.id;
filledPointIds = ids(filledRows);
cleanedMask = pointMask;
cleanedMask(filledRows) = true;

%% 原始与补色图共用观察范围，从补色点较集中的位置选取放大区
scanLimits = ebsd.extent;
pos = ebsd.pos;
x = pos.x(:);
y = pos.y(:);
windowCount = min(14, floor(sqrt(nnz(pointMask)) / 16));
hasDetail = windowCount > 1 && ~isempty(filledRows);
if hasDetail
    xEdges = linspace(scanLimits(1), scanLimits(2), windowCount + 1);
    yEdges = linspace(scanLimits(3), scanLimits(4), windowCount + 1);
    countInWindow = histcounts2(x(filledRows), y(filledRows), xEdges, yEdges);
    [~, bestWindow] = max(countInWindow(:));
    [ix, iy] = ind2sub(size(countInWindow), bestWindow);
    detailLimits = [xEdges(ix:ix+1), yEdges(iy:iy+1)];
    detail = x >= detailLimits(1) & x <= detailLimits(2) & ...
        y >= detailLimits(3) & y <= detailLimits(4);
end

font = 'Microsoft YaHei';
fig = figure('Name', 'IPF-Y 孤立点补色预览', 'Color', 'white', ...
    'Position', [70 55 1200 640 + 470 * hasDetail], 'PaperPositionMode', 'auto');
layout = tiledlayout(fig, 1 + hasDetail, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
title(layout, sprintf('%s  |  IPF-Y 补色预览', baseName), 'Interpreter', 'none', ...
    'FontName', font, 'FontSize', 16);
subtitle(layout, sprintf('目标相 %s    ·    %d / %d 个原始未索引点符合补色条件', ...
    phaseNames{phaseMatch}, numel(filledRows), missingCount), 'Interpreter', 'none', 'FontName', font);

left = nexttile(layout);
right = nexttile(layout);
plotPanel(left, ebsd, colors, pointMask, scanLimits, '原始 · 全图', font);
plotPanel(right, ebsd, colors, cleanedMask, scanLimits, '补色后 · 全图', font);
if hasDetail
    zoomBox = [detailLimits(1), detailLimits(3), diff(detailLimits(1:2)), diff(detailLimits(3:4))];
    for ax = [left right]
        rectangle(ax, 'Position', zoomBox, 'EdgeColor', [0.12 0.12 0.12], 'LineWidth', 1.3);
    end
    plotPanel(nexttile(layout), ebsd, colors, pointMask & detail, detailLimits, '原始 · 框内放大', font);
    plotPanel(nexttile(layout), ebsd, colors, cleanedMask & detail, detailLimits, '补色后 · 框内放大', font);
end
print(fig, outputFile, '-djpeg100', '-r120');
fprintf('IPF-Y 预览：%d / %d 个未索引点已补色。\n%s\n', numel(filledRows), missingCount, outputFile);
end

function plotPanel(ax, ebsd, colors, selected, limits, label, font)
plot(ebsd(selected), colors(selected,:), 'parent', ax, 'micronbar', 'off');
axis(ax, 'image');
xlim(ax, limits(1:2));
ylim(ax, limits(3:4));
axis(ax, 'off');
title(ax, label, 'FontName', font, 'FontSize', 12);
end

function [filledRows, neighborPoints] = isolatedPoints(ebsd, pointMask, isIndexed, pointGrainId)
% 方格取八邻点，六边形网格取最近六邻点；用一次原始邻域判定。
[grid, gridIndex] = gridify(ebsd);
[rowCount, columnCount] = size(grid);
gridIndex = gridIndex(:);
missing = find(~isIndexed);
[row, column] = ind2sub([rowCount, columnCount], gridIndex(missing));
interior = row > 1 & row < rowCount & column > 1 & column < columnCount;
filledRows = missing(interior);
centers = gridIndex(filledRows);
neighbors = centers + [-1 0 1 -1 1 -1 0 1] + rowCount * [-1 -1 -1 0 0 1 1 1];

if isa(grid, 'EBSDhex') && ~isempty(centers)
    pos = grid.pos;
    distances = (pos.x(neighbors) - pos.x(centers)).^2 + (pos.y(neighbors) - pos.y(centers)).^2;
    [~, nearest] = mink(distances, 6, 2);
    neighbors = neighbors(sub2ind(size(neighbors), repmat((1:numel(centers)).', 1, 6), nearest));
end

gridToPoint = zeros(rowCount, columnCount);
gridToPoint(gridIndex(pointMask)) = 1:nnz(pointMask);
neighborPoints = reshape(gridToPoint(neighbors), size(neighbors));
valid = all(neighborPoints > 0, 2);
neighborPoints = neighborPoints(valid, :);
filledRows = filledRows(valid);
neighborGrains = reshape(pointGrainId(neighborPoints), size(neighborPoints));
sameGrain = neighborGrains(:,1) > 0 & all(neighborGrains == neighborGrains(:,1), 2);
neighborPoints = neighborPoints(sameGrain, :);
filledRows = filledRows(sameGrain);
end
