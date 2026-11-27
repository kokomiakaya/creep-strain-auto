% Two melt pools with 50 equally spaced starts each and epitaxial grain IDs.
workspace = fileparts(mfilename('fullpath'));
modelFolder = fullfile(workspace, '..', 'Texture', 'hatch-texture');
assert(isfile(fullfile(modelFolder, 'run_meltpool.m')), ...
    'Melt-pool model not found in %s.', modelFolder);
addpath(modelFolder);

cfg = meltpool_config();
cfg.shapes = meltpool_geometry('preset', 'conduction');
cfg.overlapList = 1/3;
cfg.seedCount = 50;
cfg.seedSpacing = 'arclength';
cfg.pool2UniformSeeds = true;
cfg.pool2SeparateGrains = true;
cfg.makeFigures = false;
cfg.saveResults = false;
cfg.createGIF = false;
outputFolder = fullfile(workspace, 'results', 'uniform_grain_vshape');

trial = run_meltpool(cfg);
c = trial.shapes{1}.cases{1};
seeds = c.pool2;
motherID = seeds.parentID;
inherited = motherID > 0;
firstDirections = c.pool1.direction(motherID(inherited), :);
secondDirections = seeds.direction(inherited, :);
dotProduct = sum(firstDirections .* secondDirections, 2);
crossProduct = firstDirections(:,1).*secondDirections(:,2) ...
    - firstDirections(:,2).*secondDirections(:,1);
axisAngle_deg = nan(size(motherID));
axisAngle_deg(inherited) = atan2d(abs(crossProduct), abs(dotProduct));

% A mother trunk crosses the interface at one representative start. A broad
% raster contact interval must not replicate that trunk at every sample.
angleTolerance_deg = 1e-6;
sameAxis = axisAngle_deg <= angleTolerance_deg;
orthogonalAxis = abs(axisAngle_deg - 90) <= angleTolerance_deg;
retained = c.retainedGrainID1;
eligible = inherited & (sameAxis | orthogonalAxis) ...
    & retained(seeds.solidCellIndex) == motherID;
offset = seeds.seed(inherited,:) - c.pool1.seed(motherID(inherited),:);
axisOffset_um = nan(size(motherID));
axisOffset_um(inherited) = abs(offset(:,1).*firstDirections(:,2) ...
    - offset(:,2).*firstDirections(:,1));
selected = false(size(motherID));
for parent = unique(motherID(eligible))'
    candidates = find(eligible & motherID == parent);
    [~, closest] = min(axisOffset_um(candidates));
    selected(candidates(closest)) = true;
end

% Unpaired starts keep the local dendrite family with a partial rotation
% toward the interface normal, avoiding a fan of strongly divergent axes.
independent = inherited & ~selected;
normal = seeds.localNormal(independent,:);
inheritedDirection = seeds.direction(independent,:);
normalTurn_deg = atan2d(inheritedDirection(:,1).*normal(:,2) ...
    - inheritedDirection(:,2).*normal(:,1), sum(inheritedDirection.*normal,2));
turnFraction = 0.05;
angle_deg = atan2d(inheritedDirection(:,2), inheritedDirection(:,1)) ...
    + turnFraction*normalTurn_deg;
direction = [cosd(angle_deg), sind(angle_deg)];
seeds.axis1(independent,:) = direction;
seeds.axis2(independent,:) = [-direction(:,2), direction(:,1)];
seeds.direction(independent,:) = direction;
seeds.selectedCode(independent) = 1;
seeds.alignmentCos(independent) = sum(direction.*normal, 2);
seeds.source(independent) = "Independent_Overlap";
delta = [c.grid.X(seeds.cellIndex(independent)), c.grid.Y(seeds.cellIndex(independent))] ...
    - seeds.seed(independent,:);
seeds.startDistance(independent) = abs(sum(delta.*seeds.axis1(independent,:), 2)) ...
    + abs(sum(delta.*seeds.axis2(independent,:), 2));
growth = meltpool_region_growth(c.growth2.mask, c.grid, seeds, cfg);
sources = growth.sourceSeed;
motherLookup = [0; motherID];
motherAtCell = motherLookup(sources + 1);
faceContact = motherAtCell > 0 & ( ...
    motherAtCell == [zeros(size(retained,1),1), retained(:,1:end-1)] | ...
    motherAtCell == [retained(:,2:end), zeros(size(retained,1),1)] | ...
    motherAtCell == [zeros(1,size(retained,2)); retained(1:end-1,:)] | ...
    motherAtCell == [retained(2:end,:); zeros(1,size(retained,2))]);
touchesMother = ismember(c.pool2SeedTable.SeedID, unique(sources(faceContact)));
joinsMother = selected & touchesMother;
assert(nnz(joinsMother) == nnz(selected), 'A selected branch lost contact with its mother.');

epitaxy = c.pool2SeedTable;
epitaxy.CandidateMotherID = motherID;
epitaxy.ParentPool1GrainID(~joinsMother) = 0;
epitaxy.Source = seeds.source;
epitaxy.FrameAxis1X = seeds.axis1(:,1);
epitaxy.FrameAxis1Y = seeds.axis1(:,2);
epitaxy.FrameAxis2X = seeds.axis2(:,1);
epitaxy.FrameAxis2Y = seeds.axis2(:,2);
epitaxy.SelectedCandidateCode = seeds.selectedCode;
epitaxy.SelectedDirectionX = seeds.direction(:,1);
epitaxy.SelectedDirectionY = seeds.direction(:,2);
epitaxy.MisalignmentToNormal_deg(independent) = abs((1-turnFraction)*normalTurn_deg);
epitaxy.InitialDistance_um = seeds.startDistance;
epitaxy.CandidateAxisAngleToMother_deg = axisAngle_deg;
epitaxy.OffsetFromMotherAxis_um = axisOffset_um;
epitaxy.TouchesMother = touchesMother;
epitaxy.JoinsMother = joinsMother;
epitaxy.IsVBranch = joinsMother & orthogonalAxis;
epitaxy.FinalGrainID = epitaxy.GrainID;
epitaxy.FinalGrainID(joinsMother) = motherID(joinsMother);
assert(numel(unique(epitaxy.FinalGrainID)) == height(epitaxy), ...
    'Multiple starts continued the same trunk.');

epitaxy.GrowthArea_um2 = zeros(height(epitaxy),1);
epitaxy.MeanTransverseWidth_um = zeros(height(epitaxy),1);
for k = 1:height(epitaxy)
    cells = sources == k;
    assert(any(cells(:)), 'Second-pool start %d did not form a grain.', k);
    direction = seeds.direction(k,:);
    projected = c.grid.X(cells)*direction(1) + c.grid.Y(cells)*direction(2);
    length_um = max(projected) - min(projected) + c.grid.h*sum(abs(direction));
    epitaxy.GrowthArea_um2(k) = nnz(cells)*c.grid.h^2;
    epitaxy.MeanTransverseWidth_um(k) = epitaxy.GrowthArea_um2(k) / length_um;
end

grainLookup = [0; epitaxy.FinalGrainID];
pool2GrainID = grainLookup(sources + 1);
grainID = retained;
grainID(c.growth2.mask) = pool2GrainID(c.growth2.mask);
assert(isequal(grainID > 0, c.combinedGrainID > 0), ...
    'Grain reassignment changed the occupied melt-pool area.');
assert(isequal(grainID(retained > 0), retained(retained > 0)), ...
    'Grain reassignment changed the retained first-pool cells.');

ids = unique(grainID(grainID > 0));
area1 = accumarray(retained(retained > 0), 1, [max(ids), 1]) * c.grid.h^2;
area2 = accumarray(pool2GrainID(pool2GrainID > 0), 1, [max(ids), 1]) * c.grid.h^2;
grains = table(ids, area1(ids), area2(ids), area1(ids) + area2(ids), ...
    ismember(ids, motherID(epitaxy.IsVBranch)), 'VariableNames', ...
    {'GrainID', 'RetainedPool1Area_um2', 'Pool2Area_um2', 'TotalArea_um2', 'HasVBranch'});
fprintf('Pool 2: %d starts, %d grain IDs, %d V branches from %d mothers.\n', ...
    height(epitaxy), nnz(grains.Pool2Area_um2), nnz(epitaxy.IsVBranch), nnz(grains.HasVBranch));

if ~isfolder(outputFolder), mkdir(outputFolder); end
writetable(epitaxy, fullfile(outputFolder, 'Pool2_Epitaxy.csv'));
writetable(grains, fullfile(outputFolder, 'Grains.csv'));
grid = c.grid;
save(fullfile(outputFolder, 'V_Grain_Labels.mat'), 'grainID', 'pool2GrainID', ...
    'grid', 'grains', 'epitaxy', 'cfg', 'turnFraction');

fig = figure('Color','w', 'Name','Epitaxial V grains', 'Position',[100,100,1150,430]);
ax = axes(fig);
hue = mod(ids * 0.618033988749895, 1);
palette = ones(max(ids)+1, 3);
palette(ids+1,:) = hsv2rgb([hue, 0.38*ones(size(hue)), 0.92*ones(size(hue))]);
image(ax, grid.x, grid.y, reshape(palette(grainID(:)+1,:), [size(grainID),3]));
hold(ax, 'on');
h = grid.h / 2;
drawFaces(ax, grid.x + h, grid.y, grainID(:,1:end-1), grainID(:,2:end), 0, h);
drawFaces(ax, grid.x, grid.y + h, grainID(1:end-1,:), grainID(2:end,:), h, 0);
fusionLine = c.geometry2.arc;
outer1 = c.geometry1.arc;
outer1(meltpool_geometry('strictInside', c.geometry2, outer1),:) = nan;
plot(ax, outer1(:,1), outer1(:,2), 'k-', 'LineWidth',1.2);
plot(ax, [min(outer1(:,1)), max(fusionLine(:,1))], [0,0], 'k-', 'LineWidth',1.0);
plot(ax, fusionLine(:,1), fusionLine(:,2), 'k-', 'LineWidth',1.2);
axis(ax, 'equal');
set(ax, 'YDir','normal', 'FontSize',11, 'Layer','top');
ax.Toolbar.Visible = 'off';
xlim(ax, [grid.x(1), grid.x(end)]);
ylim(ax, [grid.y(1), grid.y(end)]);
box(ax, 'on');
xlabel(ax, 'X / \mum'); ylabel(ax, 'Y / \mum');
title(ax, sprintf('Conduction | overlap %.1f%% | %d starts per pool', 100*c.overlap, cfg.seedCount));
exportgraphics(fig, fullfile(outputFolder, 'V_Grain_Regions.png'), 'Resolution',180);
savefig(fig, fullfile(outputFolder, 'V_Grain_Regions.fig'));

function drawFaces(ax, x, y, left, right, dx, dy)
    [r, c] = find(left ~= right & left > 0 & right > 0);
    xs = reshape(x(c), 1, []);
    ys = reshape(y(r), 1, []);
    gap = nan(size(xs));
    plot(ax, reshape([xs-dx; xs+dx; gap], [], 1), ...
        reshape([ys-dy; ys+dy; gap], [], 1), 'Color',[.20,.20,.20], 'LineWidth',.35);
end
