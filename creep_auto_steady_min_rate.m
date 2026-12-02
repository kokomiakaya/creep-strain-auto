% 蠕变曲线处理、稳态区间自动识别与最低蠕变速率估计
% 修改下方配置后运行。MATLAB R2019a 或更新版本；不依赖额外工具箱。
% 稳态是按可调整的数值判据识别的候选区间，不是材料机制的自动证明。
% 自动最低速率只从平滑求导后的正值中选取；手选时点击速率图上的时间位置。
% 最终结果和自动候选分别见 MinimumRate、AutoMinimumRate。
clear; clc; close all;

%% 1. 用户配置
filename = 'HD70-815-130.xlsx';    % 输入数据文件，可填绝对路径
sheet_name = '';                   % 空值：读取第一个工作表
data_range = 'A:B';
output_dir = pwd;
[~,input_basename,~] = fileparts(filename);
sample_id = input_basename;
output_data_filename = [input_basename '_creep_data_auto_steady.xlsx'];

time_unit = 'h';                   % 'h'、'min' 或 's'
strain_unit = 'percent';           % 1 代表 1%：'percent'；0.01 代表 1%：'fraction'
poly_order = 3;
frame_len_ratio = 0.01;
N = 10;                           % 逐点应变率回归窗口半宽
enable_manual_review = true;       % 显示稳态范围和最低速率的复核按钮

minimum_rate_range_h = [-Inf Inf]; % 最低速率的输入时段（h）；可排除加载或断裂后的数据
minimum_rate_half_window = [];     % [] 复用 N；噪声较大时可仅调整最低速率的回归半宽

% 恢复第一版全段判据；不使用平台中位数和固定时间范围。
cfg.minPoints = 21;
cfg.maxRateCV = 0.15;              % 应变率时间加权标准差 / 均值 <= 15%
cfg.maxRelativeDrift = 0.20;       % 拟合应变率在区间内的相对变化 <= 20%
cfg.maxHalfSlopeDifference = 0.20; % 前后半段应变斜率差 / 全段斜率 <= 20%
cfg.minStrainR2 = 0.98;            % 第一版条件：原始应变对时间的加权线性拟合 R² >= 0.98
cfg.minPositiveFraction = 0.95;
cfg.maxLocalRateDeviation = 0.25;  % 局部速率相对区间均值的允许偏差 ±25%
cfg.minStableRateFraction = 0.95;
cfg.maxGapFraction = 0.10;
cfg.maxAnchors = 201;

%% 2. 读取、清理与统一单位
if isempty(sheet_name)
    data = readmatrix(filename, 'Range', data_range);
else
    data = readmatrix(filename, 'Sheet', sheet_name, 'Range', data_range);
end
assert(size(data,2) == 2, 'data_range 必须恰好包含时间和应变两列。');
valid = all(isfinite(data), 2);
fprintf('删除含缺失值或无穷值的行：%d\n', sum(~valid));
data = data(valid,:);
assert(size(data,1) >= cfg.minPoints, '有效数据点不足。');
data = sortrows(data,1);
[t,~,group] = unique(data(:,1));
s = accumarray(group, data(:,2), [], @mean);
if numel(t) < size(data,1)
    warning('重复时间点已合并，应变取平均；请确认它们不是不同的加载阶段。');
end
switch lower(time_unit)
    case 'h',   time_h = t;
    case 'min', time_h = t / 60;
    case 's',   time_h = t / 3600;
    otherwise, error('不支持的 time_unit。');
end
switch lower(strain_unit)
    case 'percent',  strain_raw = s / 100;
    case 'fraction', strain_raw = s;
    otherwise, error('不支持的 strain_unit。');
end
n = numel(time_h);
assert(n >= cfg.minPoints && time_h(end) > time_h(1), '数据数量或时间跨度不足。');
assert(N >= 1 && N == floor(N), 'N 必须是正整数。');
assert(poly_order >= 1 && poly_order == floor(poly_order), '多项式阶数必须是正整数。');
assert(frame_len_ratio > 0 && frame_len_ratio <= 1, '平滑窗口比例应在 (0,1] 内。');
assert(cfg.maxAnchors >= 3 && cfg.maxAnchors == floor(cfg.maxAnchors), '搜索边界数无效。');
assert(cfg.minPoints >= 4 && cfg.minPoints == floor(cfg.minPoints), '最少点数无效。');
duration_h = time_h(end) - time_h(1);

%% 3. 实际时间坐标上的局部多项式平滑与局部回归求导
% 等间隔时相当于 SG 型平滑；非等间隔时使用真实时间，避免按点号拟合。
frame_len = max(round(n * frame_len_ratio), poly_order + 2);
if mod(frame_len,2) == 0, frame_len = frame_len + 1; end
frame_len = min(frame_len, n - double(mod(n,2) == 0));
assert(frame_len > poly_order, '数据不足以支持当前平滑阶数。');
strain_smooth = smoothActualTime(time_h, strain_raw, poly_order, frame_len);
strain_rate = localSlope(time_h, strain_smooth, N) / 3600; % s^-1
% 保留负值；检出判据会检查正应变率的时间占比。

%% 3.1 独立估计最低蠕变速率
assert(isnumeric(minimum_rate_range_h) && isreal(minimum_rate_range_h) && ...
    numel(minimum_rate_range_h) == 2 && minimum_rate_range_h(1) < minimum_rate_range_h(2), ...
    'minimum_rate_range_h 必须是按升序给出的两个时间界限（h）。');
if isempty(minimum_rate_half_window), minimum_rate_half_window = N; end
validateattributes(minimum_rate_half_window, {'numeric'}, ...
    {'real','scalar','finite','integer','positive'}, mfilename, 'minimum_rate_half_window');
minimum_rate_curve = strain_rate;
minimum_rate_overlay = [];
if minimum_rate_half_window ~= N
    minimum_rate_curve = localSlope(time_h, strain_smooth, minimum_rate_half_window) / 3600;
end
[minimum_rate,minimum_rate_mask] = findMinimumCreepRate(time_h,minimum_rate_curve, ...
    frame_len,minimum_rate_half_window,minimum_rate_range_h);
if minimum_rate_half_window ~= N
    minimum_rate_overlay = minimum_rate_curve;
    minimum_rate_overlay(~minimum_rate_mask) = NaN;
end
fprintf('最低速率判断状态：%s\n',minimum_rate.Status{1});
if minimum_rate.ExcludedNonpositivePoints > 0
    fprintf('最低速率搜索中排除的非正速率点：%d\n',minimum_rate.ExcludedNonpositivePoints);
end
if isfinite(minimum_rate.MinCreepRate_s_1)
    fprintf('最低正蠕变速率：%.6e s^-1；时间：%.6g h\n', ...
        minimum_rate.MinCreepRate_s_1,minimum_rate.Time_h);
end
if ~minimum_rate.UsableForStressExponent
    fprintf('最低速率结果需要复核；请检查速率曲线、搜索时段与回归窗口。\n');
end

%% 4. 按第一版全段判据自动搜索连续候选区间
[candidates, best] = detectSteady(time_h, strain_raw, strain_rate, cfg);
[primary,primary_trend] = detectPrimaryEnd(time_h,strain_rate,best);
% 先排除初始减速段，再保留第一版全部全段判据通过的区间。
if isfinite(primary.CutoffIndex)
    candidates = candidates(candidates.StartIndex >= primary.CutoffIndex,:);
    % 拐点只给出可搜索的起点下界；开头的局部窗口仍需通过原有判据。
    entry_points = 2*N+1;
    starts = unique(candidates.StartIndex);
    stable_starts = starts(arrayfun(@(k) stableEntry(time_h,strain_raw,strain_rate,k,cfg,entry_points),starts));
    candidates = candidates(ismember(candidates.StartIndex,stable_starts) & ...
        candidates.EndIndex-candidates.StartIndex+1 >= 3*entry_points,:);
    % 从一阶段之后最早满足条件的位置开始，避免跳到更晚的较高速平台。
    candidates = sortrows(candidates,{'StartIndex','Duration_h','RateCV'}, ...
        {'ascend','descend','ascend'});
else
    candidates = candidates([],:);
end
if isempty(candidates), best = []; else, best = candidates(1,:); end
fprintf('第一阶段判断状态：%s\n',primary.Status{1});
if isfinite(primary.EndEstimate_h)
    fprintf('初期快速减速转缓点估计：%.6g h；最低速率趋势位置：%.6g h\n', ...
        primary.EndEstimate_h,primary.MinimumLocation_h);
end
found = ~isempty(best);
steady_mask = false(n,1);
if found
    i = best.StartIndex; j = best.EndIndex;
    steady_mask(i:j) = true;
    start_time = time_h(i); end_time = time_h(j);
    % 第二阶段结束点的数值估计；不能仅由此证明真实阶段转变。
    stage2_end_strain = strain_raw(j);
    stage2_end_strain_percent = stage2_end_strain * 100;
    rate_fit = best.StrainSlope_s_1; % 稳态率主结果：原始应变的时间加权拟合斜率
    rate_mean = best.MeanRate_s_1;   % 诊断结果：平滑求导后应变率的时间平均
    fprintf('检出稳态候选区间：%.6g 至 %.6g h，持续 %.6g h\n', ...
        start_time, end_time, best.Duration_h);
    fprintf('原始应变拟合稳态率：%.6e s^-1\n', rate_fit);
    fprintf('通过全部稳态条件的第二阶段候选起点：%.6g h\n',start_time);
    fprintf('第二阶段结束点估计：%.6g h；原始应变：%.6g%%（%.6e，无量纲）\n', ...
        end_time, stage2_end_strain_percent, stage2_end_strain);
    fprintf('区间平均应变率：%.6e s^-1；CV=%.3f；相对漂移=%.3f；R²=%.5f\n', ...
        rate_mean, best.RateCV, best.RelativeDrift, best.StrainR2);
    status = 'DETECTED';
    summary = best;
else
    start_time = NaN; end_time = NaN; rate_fit = NaN; rate_mean = NaN;
    stage2_end_strain = NaN; stage2_end_strain_percent = NaN;
    status = 'NOT_DETECTED';
    summary = array2table(NaN(1,width(candidates)), 'VariableNames', candidates.Properties.VariableNames);
    fprintf('未检出满足全部判据的稳态区间，稳态率输出为 NaN。\n');
    fprintf('第二阶段结束点无法确定，结束应变输出为 NaN。\n');
end
summary = addvars(summary, {status}, 'Before', 1, 'NewVariableNames', 'Status');
summary.Stage2EndStrain_fraction = stage2_end_strain;
summary.Stage2EndStrain_percent = stage2_end_strain_percent;
summary.Stage1EndEstimate_h = primary.EndEstimate_h;
summary.Stage2Start_h = start_time;
summary.Stage2End_h = end_time;
candidates.IsSelected = false(height(candidates),1);
if found, candidates.IsSelected(1) = true; end
summary.SelectionMode = {'AUTO'};
summary.PassesFullIntervalCriteria = found;
summary.RequestedStart_h = NaN;
summary.RequestedEnd_h = NaN;
auto_best = best; auto_summary = summary; auto_steady_mask = steady_mask;
candidates.IsAutoSelected = candidates.IsSelected;

%% 5. 图表：阴影与边界同时显示识别结果
fig = figure('Position',[100 50 1000 1000], 'Color','w');
ax1 = subplot(3,1,1);
plot(ax1,time_h,strain_raw*100,'.','Color',[0.75 0.75 0.75], ...
    'DisplayName','Raw data'); hold(ax1,'on');
plot(ax1,time_h,strain_smooth*100,'r-','LineWidth',1.5, ...
    'DisplayName','Local polynomial smoothing');
if found
    fit_line = best.StrainSlope_s_1 * 3600 * (time_h(i:j)-time_h(i));
    weights = trapezoidWeights(time_h(i:j));
    intercept = sum(weights.*(strain_raw(i:j)-fit_line))/sum(weights);
    plot(ax1,time_h(i:j),(fit_line+intercept)*100,'k--','LineWidth',2, ...
        'DisplayName','Selected interval: raw-strain fit');
    plot(ax1,end_time,stage2_end_strain_percent,'mo','MarkerFaceColor','m', ...
        'MarkerSize',7,'DisplayName',sprintf('Stage II end (estimated): %.6g h, %.6g%%', ...
        end_time,stage2_end_strain_percent));
end
xlabel(ax1,'Time (h)'); ylabel(ax1,'Strain (%)');
title(ax1,'Creep strain and automatically selected interval');
grid(ax1,'on'); box(ax1,'on');

ax2 = subplot(3,1,2);
% 使用线性纵轴保留零值与负值，避免对数坐标隐藏诊断信息。
plot(ax2,time_h,strain_rate,'b-','LineWidth',1.2,'DisplayName','Local creep rate');
hold(ax2,'on'); ax2.Tag = 'FullCreepRate';
plotMinimumRate(ax2,time_h,minimum_rate,minimum_rate_overlay);
if found
    yline(ax2,rate_fit,'k--','LineWidth',1.5, ...
        'DisplayName',sprintf('Steady rate (fit): %.3e s^{-1}',rate_fit));
    yline(ax2,rate_mean,':','Color',[0.2 0.5 0.2], ...
        'DisplayName','Time-averaged local rate');
end
xlabel(ax2,'Time (h)'); ylabel(ax2,'Creep strain rate (s^{-1})');
title(ax2,strrep(status,'_',' ')); grid(ax2,'on'); box(ax2,'on');
% 单独放大早期速率，避免末期的大速率把低速区压成水平线。
ax3 = subplot(3,1,3);
plot(ax3,time_h,strain_rate,'b-','LineWidth',1.2); hold(ax3,'on');
ax3.Tag = 'ZoomCreepRate';
plotMinimumRate(ax3,time_h,minimum_rate,minimum_rate_overlay);
if any(isfinite(primary_trend))
    plot(ax3,time_h,primary_trend,'Color',[0.45 0.2 0.65],'LineWidth',1.4);
    if isfinite(primary.EndEstimate_h)
        xline(ax3,primary.EndEstimate_h,':','Primary end estimate', ...
            'Color',[0.45 0.2 0.65],'HandleVisibility','off');
    end
end
if found
    % 仅放大识别区间附近，不参与判定，也不绘制任何平台进出阈值。
    left = 1; right = min(n,j+N); % 保留初期供核查排除效果
    xlim(ax3,[time_h(left) time_h(right)]);
    zoom_rates = strain_rate(left:right);
    low_y = min(zoom_rates); high_y = max(zoom_rates);
    padding = max((high_y-low_y)*0.1,max(abs(zoom_rates))*0.05);
    ylim(ax3,[low_y-padding high_y+padding]);
    yline(ax3,rate_fit,'k--');
else
    % 未检出时不将全程图重复称作局部放大图。
    text(ax3,0.5,0.9,'No interval passed all criteria','Units','normalized', ...
        'HorizontalAlignment','center');
end
xlabel(ax3,'Time (h)'); ylabel(ax3,'Creep rate (s^{-1})');
title(ax3,'Rate near selected interval (zoom)'); grid(ax3,'on'); box(ax3,'on');
if isfinite(primary.EndEstimate_h) && primary.EndEstimate_h > time_h(1)
    for ax = [ax1 ax2 ax3]
        yl = ylim(ax);
        p = patch(ax,[time_h(1) primary.EndEstimate_h primary.EndEstimate_h time_h(1)], ...
            [yl(1) yl(1) yl(2) yl(2)],[0.6 0.6 0.6], ...
            'FaceAlpha',0.15,'EdgeColor','none','HandleVisibility','off','HitTest','off');
        uistack(p,'bottom'); ylim(ax,yl);
    end
end
if found
    for ax = [ax1 ax2 ax3]
        yl = ylim(ax);
        p = patch(ax,[start_time end_time end_time start_time], ...
            [yl(1) yl(1) yl(2) yl(2)],[0.2 0.7 0.3], ...
            'FaceAlpha',0.12,'EdgeColor','none','HandleVisibility','off','HitTest','off');
        uistack(p,'bottom'); ylim(ax,yl);
        xline(ax,start_time,':','HandleVisibility','off');
        xline(ax,end_time,':','HandleVisibility','off');
    end
end
legend(ax1,'show','Location','best'); legend(ax2,'show','Location','best');
linkaxes([ax1 ax2],'x');
drawnow;

%% 5.1 查看自动结果，按需独立复核稳态区间和最低速率
auto_fig = fig;
auto_minimum_rate = minimum_rate;
manual_history = auto_summary([],:);
if enable_manual_review
    fprintf('可先缩放。用“修改稳态范围”或“手选最低速率”复核，再确认保存。\n');
    [best,summary,fig,manual_history,minimum_rate] = reviewResults(time_h,strain_raw, ...
        strain_smooth,strain_rate,best,summary,auto_best,cfg,N,fig, ...
        minimum_rate,minimum_rate_overlay,minimum_rate_curve,minimum_rate_mask);
end
found = ~isempty(best);
steady_mask = false(n,1);
if found
    steady_mask(best.StartIndex:best.EndIndex) = true;
end
candidates.IsSelected(:) = false;
if found
    candidates.IsSelected = candidates.StartIndex == best.StartIndex & ...
        candidates.EndIndex == best.EndIndex;
end
if ~isgraphics(fig)
    fig = plotReviewedInterval(time_h,strain_raw,strain_smooth,strain_rate, ...
        best,auto_best,summary,N,minimum_rate,minimum_rate_overlay);
end

%% 6. 输出：数据、结论、所有通过筛选的候选区间、参数
if ~exist(output_dir,'dir'), mkdir(output_dir); end
output_path = fullfile(output_dir,output_data_filename);
% 避免覆盖已有结果或残留上一次的工作表。
if exist(output_path,'file')
    [~,base,ext] = fileparts(output_path);
    suffix = datestr(now,'yyyymmdd_HHMMSS');
    output_path = fullfile(output_dir,[base '_' suffix ext]);
    serial = 1;
    while exist(output_path,'file')
        output_path = fullfile(output_dir,sprintf('%s_%s_%d%s',base,suffix,serial,ext));
        serial = serial + 1;
    end
end
image_path = [output_path(1:end-5) '.png'];
print(fig,image_path,'-dpng','-r300');
if strcmp(summary.SelectionMode{1},'MANUAL') || strcmp(minimum_rate.SelectionMode{1},'MANUAL')
    if ~isgraphics(auto_fig)
        auto_fig = plotReviewedInterval(time_h,strain_raw,strain_smooth,strain_rate, ...
            auto_best,auto_best,auto_summary,N,auto_minimum_rate,minimum_rate_overlay);
    end
    auto_image_path = [output_path(1:end-5) '_auto.png'];
    print(auto_fig,auto_image_path,'-dpng','-r300');
end
details = table(time_h,strain_raw,strain_smooth,strain_rate,steady_mask, ...
    'VariableNames',{'Time_h','RawStrain_fraction','SmoothedStrain_fraction', ...
    'StrainRate_s_1','InSteadyInterval'});
details.PrimaryTrendRate_s_1 = primary_trend;
details.InAutoSteadyInterval = auto_steady_mask;
details.InManualInterval = steady_mask & strcmp(summary.SelectionMode{1},'MANUAL');
details.ExcludedPrimary = false(n,1);
if isfinite(primary.CutoffIndex)
    details.ExcludedPrimary(1:primary.CutoffIndex-1) = true;
end
details.MinimumRateCurve_s_1 = minimum_rate_curve;
details.InMinimumRateSearch = minimum_rate_mask;
details.IsPositiveRateCandidate = minimum_rate_mask & minimum_rate_curve > 0;
writetable(details,output_path,'Sheet','ProcessedData');
writetable(minimum_rate,output_path,'Sheet','MinimumRate');
writetable(auto_minimum_rate,output_path,'Sheet','AutoMinimumRate');
writetable(summary,output_path,'Sheet','SteadySummary');
writetable(auto_summary,output_path,'Sheet','AutoSummary');
manual_history = addvars(manual_history,(1:height(manual_history))', ...
    'Before',1,'NewVariableNames','CorrectionNumber');
writetable(manual_history,output_path,'Sheet','ManualHistory');
writetable(primary,output_path,'Sheet','Stage1Detection');
writetable(candidates,output_path,'Sheet','AcceptedCandidates');
params = cfg;
params.polyOrder = poly_order; params.frameLengthRatio = frame_len_ratio;
params.actualFrameLength = frame_len; params.rateHalfWindow = N;
params.manualReviewEnabled = enable_manual_review;
writetable(struct2table(params),output_path,'Sheet','Parameters');
source = table({filename},{sheet_name},{data_range},{sample_id},{time_unit}, ...
    {strain_unit},'VariableNames',{'InputFile','InputSheet_BlankMeansFirst', ...
    'InputRange','SampleID','InputTimeUnit','InputStrainUnit'});
writetable(source,output_path,'Sheet','Source');
fprintf('数据文件：%s\n图片：%s\n',output_path,image_path);

%% 局部函数
function [best,summary,fig,history,minimum_rate] = reviewResults(t,s,sm,r,best,summary, ...
        auto_best,cfg,N,fig,minimum_rate,minimum_rate_overlay,minimum_rate_curve,minimum_rate_mask)
    history = summary([],:);
    original_fig = fig;
    auto_minimum_rate = minimum_rate;
    can_pick_minimum = isfinite(minimum_rate.SearchStart_h) && ...
        any(minimum_rate_mask & minimum_rate_curve > 0);
    default_notice = '可先缩放查看。关闭当前图窗会保存当前结果。';
    notice = default_notice;
    while isgraphics(fig)
        is_manual_minimum = strcmp(minimum_rate.SelectionMode{1},'MANUAL');
        [action,requested_time] = waitForReview(fig,can_pick_minimum,is_manual_minimum,notice);
        notice = default_notice;
        if strcmp(action,'FINISH'), break; end
        if strcmp(action,'PICK_MINIMUM') || strcmp(action,'RESET_MINIMUM')
            if strcmp(action,'PICK_MINIMUM')
                [picked,message] = manualMinimumRate(t,minimum_rate_curve,minimum_rate_mask, ...
                    auto_minimum_rate,requested_time);
                if ~isempty(message)
                    notice = message;
                    continue;
                end
                minimum_rate = picked;
                fprintf('手选最低速率：%.6e s^-1；实测时间：%.6g h（点选 %.6g h）。\n', ...
                    picked.MinCreepRate_s_1,picked.Time_h,picked.RequestedTime_h);
            else
                minimum_rate = auto_minimum_rate;
                fprintf('已恢复自动最低速率结果。\n');
            end
        else
            if isempty(best)
                defaults = {'',''};
            else
                defaults = {sprintf('%.15g',best.Start_h),sprintf('%.15g',best.End_h)};
            end
            prompts = {sprintf('修正起始时间（h），有效范围 %.12g 至 %.12g：',t(1),t(end)), ...
                '修正结束时间（h）；按范围内的实际采样点计算：'};
            answer = inputdlg(prompts,'修正区间并重新计算',[1 60],defaults);
            if isempty(answer), continue; end
            requested = [str2double(answer{1}),str2double(answer{2})];
            if any(~isfinite(requested)) || requested(1) >= requested(2)
                uiwait(errordlg('请输入两个有限数值，且起始时间必须小于结束时间。','区间无效'));
                continue;
            end
            time_tolerance = 32*eps(max(1,max(abs(t))));
            if requested(1) < t(1)-time_tolerance || requested(2) > t(end)+time_tolerance
                uiwait(errordlg(sprintf('区间必须位于 %.12g 至 %.12g h 的实测范围内。', ...
                    t(1),t(end)),'超出数据范围'));
                continue;
            end
            i = find(t >= requested(1)-time_tolerance,1);
            j = find(t <= requested(2)+time_tolerance,1,'last');
            if isempty(i) || isempty(j) || j-i+1 < 3
                uiwait(errordlg('选定范围内至少需要 3 个不同时间的实测点。','数据点不足'));
                continue;
            end
            [updated,passed] = manualIntervalMetrics(t,s,r,i,j,cfg);
            updated = addvars(updated,{'MANUAL_SELECTED'},'Before',1,'NewVariableNames','Status');
            updated.Stage2EndStrain_fraction = s(j);
            updated.Stage2EndStrain_percent = s(j)*100;
            updated.Stage1EndEstimate_h = summary.Stage1EndEstimate_h; % 保留自动一阶段估计供参考
            updated.Stage2Start_h = t(i); updated.Stage2End_h = t(j);
            updated.SelectionMode = {'MANUAL'};
            updated.PassesFullIntervalCriteria = passed;
            updated.RequestedStart_h = requested(1); updated.RequestedEnd_h = requested(2);
            summary = updated;
            names = {'StartIndex','EndIndex','Start_h','End_h','Duration_h', ...
                'StrainSlope_s_1','MeanRate_s_1','RateCV','RelativeDrift', ...
                'HalfSlopeDifference','StrainR2','PositiveTimeFraction','StableRateTimeFraction'};
            best = updated(:,names);
            history = [history;updated];
            fprintf('\n人工修正请求：%.12g 至 %.12g h\n',requested(1),requested(2));
            fprintf('实际计算区间：%.12g 至 %.12g h（%d 个实测点）\n',t(i),t(j),j-i+1);
            fprintf('重新拟合速率：%.6e s^-1；R²=%.5f；结束原始应变：%.6g%%\n', ...
                best.StrainSlope_s_1,best.StrainR2,s(j)*100);
            if passed
                fprintf('人工区间通过全部全段自动判据。\n');
            else
                fprintf('人工区间未通过全部全段自动判据；保留人工选择并标记，未自动改回原区间。\n');
            end
        end
        previous_fig = fig;
        fig = plotReviewedInterval(t,s,sm,r,best,auto_best,summary,N,minimum_rate,minimum_rate_overlay);
        if ~strcmp(action,'MODIFY')
            % 手选或恢复最低速率后保留速率图的放大范围，便于复核和再次选点。
            for tag = {'FullCreepRate','ZoomCreepRate'}
                old_ax = findobj(previous_fig,'Type','axes','Tag',tag{1});
                new_ax = findobj(fig,'Type','axes','Tag',tag{1});
                xlim(new_ax,xlim(old_ax)); ylim(new_ax,ylim(old_ax));
            end
        end
        if isgraphics(previous_fig) && ~isequal(previous_fig,original_fig)
            close(previous_fig); % 仅关闭本流程上一张人工复核图，自动图保留
        end
    end
end

function [action,picked_time] = waitForReview(fig,can_pick,can_reset,notice)
    action = 'FINISH';
    picked_time = NaN;
    old_click = fig.WindowButtonDownFcn;
    old_key = fig.WindowKeyPressFcn;
    old_pointer = fig.Pointer;

    message = uicontrol(fig,'Style','text','Units','normalized', ...
        'Position',[0.05 0.035 0.90 0.025],'String',notice,'BackgroundColor','w');
    labels = {'修改稳态范围','手选最低速率','恢复自动最低速率','确认并保存'};
    callbacks = {@(~,~) finish('MODIFY'),@startPick,@(~,~) finish('RESET_MINIMUM'), ...
        @(~,~) finish('FINISH')};
    controls = gobjects(4,1);
    for k = 1:numel(labels)
        controls(k) = uicontrol(fig,'Style','pushbutton','Units','normalized', ...
            'Position',[0.05+(k-1)*0.23 0.005 0.21 0.029],'String',labels{k}, ...
            'Callback',callbacks{k});
    end
    if ~can_pick, controls(2).Enable = 'off'; end
    if ~can_reset, controls(3).Enable = 'off'; end
    uiwait(fig);
    if isgraphics(fig)
        cancelPick();
        delete([message;controls]);
    end

    function startPick(~,~)
        zoom(fig,'off'); pan(fig,'off');
        fig.WindowButtonDownFcn = @selectPoint;
        fig.WindowKeyPressFcn = @handleKey;
        fig.Pointer = 'crosshair';
        message.String = '请在速率图上单击所选时间，按 Esc 取消。';
    end

    function selectPoint(~,~)
        if ~strcmp(fig.SelectionType,'normal') || isempty(fig.CurrentObject), return; end
        ax = ancestor(fig.CurrentObject,'axes');
        if isempty(ax) || ~any(strcmp(ax.Tag,{'FullCreepRate','ZoomCreepRate'})), return; end
        point = ax.CurrentPoint(1,1:2);
        if point(1) < ax.XLim(1) || point(1) > ax.XLim(2) || ...
                point(2) < ax.YLim(1) || point(2) > ax.YLim(2), return; end
        picked_time = point(1);
        finish('PICK_MINIMUM');
    end

    function handleKey(~,event)
        if strcmp(event.Key,'escape'), cancelPick(); end
    end

    function cancelPick()
        fig.WindowButtonDownFcn = old_click;
        fig.WindowKeyPressFcn = old_key;
        fig.Pointer = old_pointer;
        message.String = notice;
    end

    function finish(next_action)
        action = next_action;
        uiresume(fig);
    end
end

function [metrics,passed] = manualIntervalMetrics(t,s,r,i,j,cfg)
    tt = t(i:j); ss = s(i:j); rr = r(i:j); duration = tt(end)-tt(1);
    w = trapezoidWeights(tt); w = w/sum(w);
    x = (tt-tt(1))/duration;
    mx = sum(w.*x); ms = sum(w.*ss); mean_r = sum(w.*rr);
    cx = x-mx; cs = ss-ms; vx = sum(w.*cx.^2);
    slope = sum(w.*cx.*cs)/vx; % 对归一化时间的应变斜率
    var_s = sum(w.*cs.^2);
    r2 = NaN;
    if var_s > 0
        r2 = max(0,min(1,1-sum(w.*(cs-slope*cx).^2)/var_s));
    end
    cv = NaN; drift = NaN; stable_fraction = NaN;
    if mean_r > 0
        cv = sqrt(sum(w.*(rr-mean_r).^2))/mean_r;
        drift = abs(sum(w.*cx.*(rr-mean_r))/vx)/mean_r;
        stable_fraction = sum(w.*double(rr >= mean_r*(1-cfg.maxLocalRateDeviation) & ...
            rr <= mean_r*(1+cfg.maxLocalRateDeviation)));
    end
    positive_fraction = sum(w.*double(rr>0));
    [~,mid] = min(abs(tt-(tt(1)+tt(end))/2));
    first = NaN; last = NaN; half = NaN;
    if mid > 1 && mid < numel(tt) && slope ~= 0
        first = weightedRawSlope(tt(1:mid),ss(1:mid));
        last = weightedRawSlope(tt(mid:end),ss(mid:end));
        half = abs(last-first)/abs(slope/duration);
    end
    values = [i,j,t(i),t(j),duration,slope/duration/3600,mean_r,cv,drift,half, ...
        r2,positive_fraction,stable_fraction];
    names = {'StartIndex','EndIndex','Start_h','End_h','Duration_h', ...
        'StrainSlope_s_1','MeanRate_s_1','RateCV','RelativeDrift', ...
        'HalfSlopeDifference','StrainR2','PositiveTimeFraction','StableRateTimeFraction'};
    metrics = array2table(values,'VariableNames',names);
    passed = j-i+1 >= cfg.minPoints && max(diff(tt))/duration <= cfg.maxGapFraction+1e-12 && ...
        mean_r > 0 && slope > 0 && positive_fraction >= cfg.minPositiveFraction && ...
        cv <= cfg.maxRateCV && drift <= cfg.maxRelativeDrift && r2 >= cfg.minStrainR2 && ...
        stable_fraction >= cfg.minStableRateFraction && first > 0 && last > 0 && ...
        half <= cfg.maxHalfSlopeDifference;
end

function slope = weightedRawSlope(t,s)
    w = trapezoidWeights(t); w = w/sum(w);
    x = t-t(1); x = x-sum(w.*x); y = s-sum(w.*s);
    slope = sum(w.*x.*y)/sum(w.*x.^2);
end

function fig = plotReviewedInterval(t,s,sm,r,best,auto_best,summary,N,minimum_rate,minimum_rate_overlay)
    fig = figure('Position',[120 50 1000 1000],'Color','w');
    axes_list = gobjects(3,1);
    axes_list(1) = subplot(3,1,1);
    plot(t,s*100,'.','Color',[0.75 0.75 0.75],'DisplayName','Raw data'); hold on;
    plot(t,sm*100,'r-','DisplayName','Smoothed strain');
    ylabel('Strain (%)'); grid on; box on;
    title(sprintf('%s selection; full-interval criteria passed: %d', ...
        summary.SelectionMode{1},summary.PassesFullIntervalCriteria));
    axes_list(2) = subplot(3,1,2);
    plot(t,r,'b-','DisplayName','Local creep rate'); hold on;
    ylabel('Creep rate (s^{-1})'); grid on; box on;
    axes_list(3) = subplot(3,1,3);
    plot(t,r,'b-','DisplayName','Local creep rate'); hold on;
    ylabel('Creep rate (s^{-1})'); title('Rate near selected interval (zoom)'); grid on; box on;
    axes_list(2).Tag = 'FullCreepRate'; axes_list(3).Tag = 'ZoomCreepRate';
    for ax = axes_list(2:3)'
        plotMinimumRate(ax,t,minimum_rate,minimum_rate_overlay);
    end
    if ~isempty(best)
        i = best.StartIndex; j = best.EndIndex;
        fit_y = best.StrainSlope_s_1*3600*(t(i:j)-t(i));
        w = trapezoidWeights(t(i:j)); offset = sum(w.*(s(i:j)-fit_y))/sum(w);
        plot(axes_list(1),t(i:j),(fit_y+offset)*100,'k--','LineWidth',2, ...
            'DisplayName',sprintf('Refit: %.4e s^{-1}; R^2=%.5f',best.StrainSlope_s_1,best.StrainR2));
        plot(axes_list(1),t(j),s(j)*100,'mo','MarkerFaceColor','m', ...
            'DisplayName',sprintf('End: %.6g h, %.6g%%',t(j),s(j)*100));
        for ax = axes_list(2:3)'
            yline(ax,best.StrainSlope_s_1,'k--','HandleVisibility','off');
        end
        right = min(numel(t),j+N); low = min(r(1:right)); high = max(r(1:right));
        pad = max((high-low)*0.1,max(abs(r(1:right)))*0.05);
        if pad == 0, pad = eps; end
        xlim(axes_list(3),[t(1) t(right)]); ylim(axes_list(3),[low-pad high+pad]);
    end
    if ~isempty(auto_best)
        plot(axes_list(1),NaN,NaN,':','Color',[0.2 0.5 0.2], ...
            'DisplayName','Automatic interval bounds (green dotted)');
    end
    for ax = axes_list'
        xlabel(ax,'Time (h)');
        if ~isempty(auto_best)
            xline(ax,auto_best.Start_h,':','Color',[0.2 0.5 0.2],'HandleVisibility','off');
            xline(ax,auto_best.End_h,':','Color',[0.2 0.5 0.2],'HandleVisibility','off');
        end
        if ~isempty(best)
            yl = ylim(ax);
            color = [0.2 0.7 0.3];
            if strcmp(summary.SelectionMode{1},'MANUAL'), color = [1 0.55 0.1]; end
            p = patch(ax,[best.Start_h best.End_h best.End_h best.Start_h], ...
                [yl(1) yl(1) yl(2) yl(2)],color,'FaceAlpha',0.12, ...
                'EdgeColor','none','HandleVisibility','off','HitTest','off');
            uistack(p,'bottom'); ylim(ax,yl);
            xline(ax,best.Start_h,'--','HandleVisibility','off');
            xline(ax,best.End_h,'--','HandleVisibility','off');
        end
    end
    legend(axes_list(1),'show','Location','best');
    legend(axes_list(2),'show','Location','best');
    linkaxes(axes_list(1:2),'x'); drawnow;
end

function [result,mask] = findMinimumCreepRate(t,r,frame,half,time_range)
    result = table({'INSUFFICIENT_SUPPORT'},{'AUTO'},false,NaN,NaN,NaN,NaN, ...
        NaN,NaN,NaN,NaN,frame,2*half+1,0, ...
        'VariableNames',{'Status','SelectionMode','UsableForStressExponent','MinCreepRate_s_1', ...
        'CandidateRate_s_1','Time_h','RequestedTime_h','SearchStart_h','SearchEnd_h', ...
        'WindowStart_h','WindowEnd_h','SmoothingFramePoints','SlopeWindowPoints', ...
        'ExcludedNonpositivePoints'});
    mask = false(size(t));
    selected = find(t >= time_range(1) & t <= time_range(2));
    % 两级窗口依次相叠，要求参与平滑和回归的原始点全部位于指定时段内。
    guard = floor(frame/2)+half;
    if numel(selected)-2*guard < 3, return; end
    first = selected(1)+guard;
    last = selected(end)-guard;
    mask(first:last) = isfinite(r(first:last));
    eligible = find(mask);
    if numel(eligible) < 3, return; end
    result.SearchStart_h = t(eligible(1));
    result.SearchEnd_h = t(eligible(end));
    % 保留原速率曲线及搜索时段，仅在求最小值时排除零值和负值。
    positive_indices = eligible(r(eligible) > 0);
    result.ExcludedNonpositivePoints = numel(eligible)-numel(positive_indices);
    if isempty(positive_indices)
        result.Status = {'NO_POSITIVE_RATE'};
        return;
    end
    [observed,k] = min(r(positive_indices));
    index = positive_indices(k);
    result = recordRateCandidate(result,t,r,index);
    result.MinCreepRate_s_1 = observed;
    % 允许恒定正速率的浮点舍入差异。恒速时最低点时刻没有唯一物理意义。
    highest = max(r(eligible));
    if result.ExcludedNonpositivePoints == 0 && highest-observed <= 1e-10*highest
        result.Status = {'FLAT_RATE'};
    elseif index == eligible(1) || index == eligible(end)
        result.Status = {'BOUNDARY_MINIMUM'};
        return;
    else
        result.Status = {'INTERIOR_MINIMUM'};
    end
    result.UsableForStressExponent = true;
end

function [result,message] = manualMinimumRate(t,r,mask,automatic,requested_time)
    result = automatic;
    message = '';
    if ~isfinite(requested_time) || requested_time < automatic.SearchStart_h || ...
            requested_time > automatic.SearchEnd_h
        message = sprintf('请在 %.6g 至 %.6g h 的可搜索范围内重新点选。', ...
            automatic.SearchStart_h,automatic.SearchEnd_h);
        return;
    end
    [~,index] = min(abs(t-requested_time));
    if ~mask(index) || r(index) <= 0
        message = '该点没有有效正速率。请重新点选，或调整最低速率回归窗口。';
        return;
    end
    result = recordRateCandidate(result,t,r,index);
    result.Status = {'MANUAL_SELECTED'};
    result.SelectionMode = {'MANUAL'};
    result.MinCreepRate_s_1 = r(index);
    result.UsableForStressExponent = true;
    result.RequestedTime_h = requested_time;
end

function result = recordRateCandidate(result,t,r,index)
    guard = floor(result.SmoothingFramePoints/2)+floor(result.SlopeWindowPoints/2);
    result.CandidateRate_s_1 = r(index);
    result.Time_h = t(index);
    result.WindowStart_h = t(index-guard);
    result.WindowEnd_h = t(index+guard);
end

function plotMinimumRate(ax,t,minimum,overlay)
    orange = [0.85 0.40 0.05];
    if ~isempty(overlay)
        plot(ax,t,overlay,'Color',orange,'LineWidth',1.2,'DisplayName','Minimum-rate search curve');
    end
    if isfinite(minimum.CandidateRate_s_1)
        label = 'Auto minimum';
        if strcmp(minimum.SelectionMode{1},'MANUAL'), label = 'Manual rate'; end
        plot(ax,minimum.Time_h,minimum.CandidateRate_s_1,'o', ...
            'Color',orange,'MarkerFaceColor',orange,'MarkerSize',7, ...
            'DisplayName',sprintf('%s: %.3e s^{-1} at %.3g h (%s)', ...
            label,minimum.CandidateRate_s_1,minimum.Time_h,strrep(minimum.Status{1},'_',' ')));
    end
end

function smooth_y = smoothActualTime(t,y,order,frame)
    n = numel(t); half = floor(frame/2); smooth_y = zeros(n,1);
    for k = 1:n
        left = min(max(k-half,1),n-frame+1);
        idx = left:(left+frame-1);
        x = t(idx)-t(k); scale = max(abs(x));
        p = polyfit(x/scale,y(idx),order);
        smooth_y(k) = polyval(p,0);
    end
end

function rate = localSlope(t,y,half)
    n = numel(t); count = min(2*half+1,n); rate = zeros(n,1);
    for k = 1:n
        left = min(max(k-half,1),n-count+1);
        idx = left:(left+count-1);
        x = t(idx)-t(k); scale = max(abs(x));
        p = polyfit(x/scale,y(idx),1);
        rate(k) = p(1)/scale;
    end
end

function w = trapezoidWeights(t)
    d = diff(t);
    w = [d(1); d(1:end-1)+d(2:end); d(end)]/2;
end

function [result,trend] = detectPrimaryEnd(t,r,initial)
    result = table({'NO_INITIAL_CANDIDATE'},NaN,NaN,NaN,NaN,NaN,NaN, ...
        'VariableNames',{'Status','CutoffIndex','EndEstimate_h','SearchEnd_h', ...
        'InitialTrendRate_s_1','MinimumTrendRate_s_1','MinimumLocation_h'});
    trend = NaN(size(r));
    if isempty(initial), return; end
    last = initial.EndIndex;
    rr = r(1:last); scale = max(abs(rr));
    result.SearchEnd_h = t(last);
    if scale <= 0, result.Status = {'NONPOSITIVE_RATE'}; return; end
    y = rr/scale;
    w = trapezoidWeights(t(1:last)); w = w/sum(w);
    % 分别计算每个前缀的非增拟合误差、每个后缀的非减拟合误差。
    % 用总加权平方误差最小确定转折，不指定时间、平台水平或速率倍数。
    [~,left_cost] = monotoneRateFit(y,w,false);
    [~,reverse_cost] = monotoneRateFit(flipud(y),flipud(w),false);
    right_cost = flipud(reverse_cost);
    costs = [right_cost(1);left_cost(1:end-1)+right_cost(2:end);left_cost(end)];
    tolerance = 64*eps(max(1,max(costs)));
    split = find(costs <= min(costs)+tolerance,1)-1;
    fitted = zeros(size(y));
    if split > 0
        fitted(1:split) = monotoneRateFit(y(1:split),w(1:split),false);
    end
    if split < last
        fitted(split+1:end) = monotoneRateFit(y(split+1:end),w(split+1:end),true);
    end
    trend(1:last) = fitted*scale;
    minimum = min(fitted);
    cutoff = find(fitted <= minimum+64*eps(max(1,max(abs(fitted)))),1);
    result.MinimumLocation_h = t(cutoff);
    result.InitialTrendRate_s_1 = fitted(1)*scale;
    result.MinimumTrendRate_s_1 = minimum*scale;
    if minimum <= 0
        result.Status = {'NONPOSITIVE_MINIMUM'}; return;
    end
    if cutoff >= last
        result.Status = {'DECELERATION_NOT_FINISHED'}; return;
    end
    % 最低速率点可能晚于近稳态段开始。用下降趋势的几何拐点判断快速减速转缓。
    % 归一化时间和速率后，取曲线到首末弦线的最大偏离点；不设置幅度倍数或时间。
    if cutoff >= 3 && fitted(1) > fitted(cutoff)
        xx = (t(1:cutoff)-t(1))/(t(cutoff)-t(1));
        yy = (fitted(1:cutoff)-fitted(cutoff))/(fitted(1)-fitted(cutoff));
        deviation = 1-xx-yy;
        [distance,knee] = max(deviation);
        if distance > 64*eps
            cutoff = knee;
        end
    end
    result.CutoffIndex = cutoff;
    result.EndEstimate_h = t(cutoff);
    if cutoff == 1
        result.Status = {'NO_RESOLVED_INITIAL_DECAY'};
    else
        result.Status = {'PRIMARY_KNEE_EXCLUDED'};
    end
end

function stable = stableEntry(t,s,r,k,cfg,points)
    % 三个连续局部窗口复用第一版 R²、CV 和漂移条件；没有新的平台速率阈值。
    stable = false;
    if k+3*points-1 > numel(t), return; end
    for block = 0:2
        first = k+block*points; last = first+points-1;
        x = t(first:last)-t(first); x = x/x(end);
        ss = s(first:last); rr = r(first:last);
        xm = trapz(x,x); sm = trapz(x,ss); rm = trapz(x,rr);
        vx = trapz(x,x.^2)-xm^2; vs = trapz(x,ss.^2)-sm^2;
        if vx <= 0 || vs <= 0 || rm <= 0, return; end
        r2 = (trapz(x,x.*ss)-xm*sm)^2/(vx*vs);
        cv = sqrt(max(trapz(x,rr.^2)-rm^2,0))/rm;
        drift = abs((trapz(x,x.*rr)-xm*rm)/vx)/rm;
        if r2 < cfg.minStrainR2 || cv > cfg.maxRateCV || drift > cfg.maxRelativeDrift
            return;
        end
    end
    stable = true;
end

function [fitted,prefix_cost] = monotoneRateFit(y,w,increasing)
    % 加权相邻违序块合并（PAVA），不依赖工具箱。
    direction = 1;
    if ~increasing, direction = -1; end
    yy = y*direction; n = numel(y);
    means = zeros(n,1); weights = zeros(n,1); counts = zeros(n,1);
    prefix_cost = zeros(n,1); blocks = 0; cost = 0;
    for k = 1:n
        blocks = blocks+1;
        means(blocks) = yy(k); weights(blocks) = w(k); counts(blocks) = 1;
        while blocks > 1 && means(blocks-1) > means(blocks)
            a = weights(blocks-1); b = weights(blocks);
            ma = means(blocks-1); mb = means(blocks);
            cost = cost+a*b/(a+b)*(ma-mb)^2;
            means(blocks-1) = (a*ma+b*mb)/(a+b);
            weights(blocks-1) = a+b;
            counts(blocks-1) = counts(blocks-1)+counts(blocks);
            blocks = blocks-1;
        end
        prefix_cost(k) = cost;
    end
    fitted = zeros(n,1); first = 1;
    for block = 1:blocks
        last = first+counts(block)-1;
        fitted(first:last) = means(block)*direction;
        first = last+1;
    end
end

function [accepted,best] = detectSteady(t,s,r,cfg)
    n = numel(t); span = t(end)-t(1);
    x = (t-t(1))/span; % 归一化坐标，降低长时间序列的数值消减误差
    % 前缀梯形积分，实现候选区间的时间加权统计；非等间隔采样也适用。
    features = [x,x.^2,s,s.^2,x.*s,r,r.^2,x.*r,double(r>0)];
    P = cumtrapz(x,features);
    anchors = unique(round(interp1(x,(1:n)',linspace(0,1,min(n,cfg.maxAnchors))','nearest')));
    rows = zeros(numel(anchors)*(numel(anchors)-1)/2,13); count = 0;
    for a = 1:numel(anchors)-1
        i = anchors(a);
        gap_max = cummax(diff(x(i:end)));
        rate_min = cummin(r(i:end)); rate_max = cummax(r(i:end));
        for b = a+1:numel(anchors)
            j = anchors(b); width = x(j)-x(i);
            if j-i+1 < cfg.minPoints, continue; end
            if gap_max(j-i)/width > cfg.maxGapFraction+1e-12, continue; end
            v = (P(j,:)-P(i,:))/width;
            vx = max(v(2)-v(1)^2,0);
            if vx <= 0, continue; end
            slope_s = (v(5)-v(1)*v(3))/vx;
            mean_r = v(6);
            if mean_r <= 0 || slope_s <= 0 || v(9) < cfg.minPositiveFraction, continue; end
            cv = sqrt(max(v(7)-mean_r^2,0))/mean_r;
            drift = abs((v(8)-v(1)*mean_r)/vx)*width/mean_r;
            var_s = max(v(4)-v(3)^2,0);
            if var_s <= 0, continue; end
            r2 = min(1,max(0,(v(5)-v(1)*v(3))^2/(vx*var_s)));
            if cv > cfg.maxRateCV || drift > cfg.maxRelativeDrift || r2 < cfg.minStrainR2
                continue;
            end
            % 防止减速段和加速段的趋势相互抵消，或较短的不稳定段被均值掩盖。
            low = mean_r*(1-cfg.maxLocalRateDeviation);
            high = mean_r*(1+cfg.maxLocalRateDeviation);
            if rate_min(j-i+1) >= low && rate_max(j-i+1) <= high
                stable_fraction = 1;
            else
                stable = double(r(i:j) >= low & r(i:j) <= high);
                stable_fraction = trapz(x(i:j),stable)/width;
            end
            if stable_fraction < cfg.minStableRateFraction, continue; end
            % 用最接近时间中点的实测点分段，不按点数简单对半。
            mid = interp1(x(i:j),(i:j)',(x(i)+x(j))/2,'nearest');
            if mid-i < 2 || j-mid < 2, continue; end
            first = strainSlope(P,x,i,mid); last = strainSlope(P,x,mid,j);
            half_difference = abs(last-first)/slope_s;
            if first <= 0 || last <= 0 || half_difference > cfg.maxHalfSlopeDifference, continue; end
            count = count+1;
            rows(count,:) = [i,j,t(i),t(j),width*span,slope_s/span/3600, ...
                mean_r,cv,drift,half_difference,r2,v(9),stable_fraction];
        end
    end
    names = {'StartIndex','EndIndex','Start_h','End_h','Duration_h', ...
        'StrainSlope_s_1','MeanRate_s_1','RateCV','RelativeDrift', ...
        'HalfSlopeDifference','StrainR2','PositiveTimeFraction','StableRateTimeFraction'};
    accepted = array2table(rows(1:count,:),'VariableNames',names);
    if count == 0, best = []; return; end
    % 优先选择持续时间最长的区间，同等时长优先 CV 更小的区间。
    accepted = sortrows(accepted,{'Duration_h','RateCV'},{'descend','ascend'});
    best = accepted(1,:);
end

function slope = strainSlope(P,x,i,j)
    v = (P(j,:)-P(i,:))/(x(j)-x(i));
    vx = v(2)-v(1)^2;
    if vx <= 0, slope = NaN; else, slope = (v(5)-v(1)*v(3))/vx; end
end
