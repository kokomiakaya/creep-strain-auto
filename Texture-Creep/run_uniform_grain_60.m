% 双熔池几何模型，两道各从 60 个等弧长起点生成晶粒。
workspace = fileparts(mfilename('fullpath'));
modelFolder = fullfile(workspace, '..', 'Texture', 'hatch-texture');
assert(isfile(fullfile(modelFolder, 'run_meltpool.m')), ...
    'Melt-pool model not found in %s.', modelFolder);
addpath(modelFolder);

cfg = meltpool_config();
cfg.shapes = meltpool_geometry('preset', 'conduction');
cfg.overlapList = 1/3;
cfg.seedCount = 60;
cfg.seedSpacing = 'arclength';
cfg.pool2UniformSeeds = true;
cfg.pool2SeparateGrains = true;
cfg.createGIF = false;
cfg.imageResolution = 180;
cfg.outputFolder = fullfile(workspace, 'results', 'uniform_grain_60');

trial = run_meltpool(cfg);
overlapCase = trial.shapes{1}.cases{1};
pool1GrainCount = nnz(overlapCase.pool1RemeltTable.OriginalArea_um2 > 0);
pool2GrainCount = nnz(overlapCase.pool2Table.Area_um2 > 0);
assert(pool1GrainCount == cfg.seedCount && pool2GrainCount == cfg.seedCount, ...
    'Expected %d grains per pool, got %d and %d.', ...
    cfg.seedCount, pool1GrainCount, pool2GrainCount);
