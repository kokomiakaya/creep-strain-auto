% =========================================================================
%% 第一部分：数据导入与自动识别设置
% =========================================================================
clc, clear,close all

% 1. 选择文件 (纯代码式加载)
[fileName, pathName] = uigetfile({'*.ctf;*.ang;*.h5;*.osc', 'EBSD Files'}, '请选择您的 EBSD 数据文件');
if isequal(fileName,0)
    disp('用户取消了文件选择'); return;
end
fullFilePath = fullfile(pathName, fileName);
disp(['>>> 正在加载数据: ', fullFilePath]);

% 2. 加载 EBSD 数据并自动识别目标相
ebsd = EBSD.load(fullFilePath, 'convertSpatial2EulerReferenceFrame');
phaseList = ebsd.mineralList;
targetPhaseName = '';
for i = 1:length(phaseList)
    if ~strcmpi(phaseList{i}, 'notIndexed')
        targetPhaseName = phaseList{i}; break;
    end
end
if isempty(targetPhaseName), error('未在数据中找到有效的晶体相。'); end
disp(['>>> 当前分析相已自动识别为: ', targetPhaseName]);

% 3. 核心承上启下：定义后续脚本需要用到的老变量名
phaseName = targetPhaseName;
CS = ebsd(phaseName).CS;

% =========================================================================
%% 第二部分：提取原始已标定像素
% =========================================================================

ebsd_single = ebsd(phaseName); % 不对未标定区域赋值
scan_extent = ebsd.extent; % 绘图范围取完整扫描区域，而非仅取已标定点


% =========================================================================
%% 第三部分：逐像素计算 X 方向泰勒因子
% =========================================================================

% 1. 定义滑移系
sS = symmetrise(slipSystem.fcc(CS));

% 2. 定义 X 方向单轴拉伸的宏观应变张量
q_x = strainTensor(diag([1, -0.5, -0.5]));
% q_y = strainTensor(diag([-0.5, 1, -0.5]));

% 3. 每个像素使用自身取向，不使用晶粒平均取向
M_x_pixels = calcTaylor(inv(ebsd_single.orientations) * q_x, sS);
% M_y_pixels = calcTaylor(inv(ebsd_single.orientations) * q_y, sS);

% 4. 等步长扫描中，每个已标定像素等面积，取算术平均
mean_Mx = mean(M_x_pixels);
% mean_My = mean(M_y_pixels);

% 打印平均值结果到终端
fprintf('\n--------------------------------------\n');
fprintf('X方向平均泰勒因子: %.3f\n', mean_Mx);
% fprintf('Y方向平均泰勒因子: %.3f\n', mean_My);
fprintf('--------------------------------------\n');

% =========================================================================
%% 第四部分：独立绘图模块 (应用自定义 Aztec 5节点色带)
% =========================================================================
fprintf('\n--- 正在生成独立图窗，请在屏幕上检查排版 ---\n');

% 【安全修复】：使用 MTEX 官方参数全局关闭绘图时的比例尺
try setMTEXpref('showMicronBar', 'off'); catch, end
try setMTEXpref('showScalebar', 'off'); catch, end

% 【定制 Aztec 色带算法】: 5节点无青蓝绝对均匀线性插值
aztec_nodes = [
    0.0, 0.0, 1.0;  % 0. 纯正明亮蓝
    0.0, 1.0, 0.0;  % 1. 鲜艳荧光绿
    1.0, 1.0, 0.0;  % 2. 高亮纯黄
    1.0, 0.5, 0.0;  % 3. 鲜艳橙色
    1.0, 0.0, 0.0   % 4. 纯正鲜红
];
node_positions = [0.0, 0.25, 0.5, 0.75, 1.0];
aztec_custom_map = interp1(node_positions, aztec_nodes, linspace(0, 1, 256));

% ================= 1. 绘制 X 方向图 =================
fig_X_handle = figure('Name', 'X-Direction', 'Color', 'w', 'Position', [100, 100, 800, 600]);
plot(ebsd_single, M_x_pixels);
xlim(scan_extent(1:2)); ylim(scan_extent(3:4));
colormap(fig_X_handle, aztec_custom_map);
caxis([2.2 3.8]);

% ================= 2. 绘制 Y 方向图（暂不执行） =================
% fig_Y_handle = figure('Name', 'Y-Direction', 'Color', 'w', 'Position', [150, 150, 800, 600]);
% plot(ebsd_single, M_y_pixels);
% xlim(scan_extent(1:2)); ylim(scan_extent(3:4));
% colormap(fig_Y_handle, aztec_custom_map);
% caxis([2.2 3.8]);


% ================= 2. 绘制独立的纯竖向标尺图 (应用定制 Aztec 色带) =================
fig_CB_handle = figure('Name', 'Colorbar', 'Position', [100, 100, 200, 600], 'Color', 'w'); 
ax = axes('Position', [0.5, 0.1, 0.1, 0.8]); 
caxis([2.2 3.8]);
colormap(fig_CB_handle, aztec_custom_map);

% 生成标尺
cb = colorbar; 

% 强制 Y 轴刻度和数字显示在右侧 ('right')
cb.YAxisLocation = 'right'; 

% 维持苗条身材，固定位置
set(cb, 'Position', [0.3, 0.1, 0.08, 0.8]); 

cb.Ticks = [2.2, 3.8];
cb.FontSize = 24; 
axis(ax, 'off');


% =========================================================================
%% 第五部分：确认无误后导出模块 (文件名中集成泰勒因子平均值)
% =========================================================================
fprintf('\n--- 开始导出高清图片 (请确保图窗未被手动关闭) ---\n');

% 交互式输入文件前缀
fileName_save = input('请输入图片保存名称的前缀 (例如输入 HT100): ', 's');

if isempty(fileName_save)
    fileName_save = 'TaylorFactor'; 
    fprintf('未检测到输入，将使用默认前缀: %s\n', fileName_save);
end

% 格式化平均值字符串，保留 3 位小数
mean_Mx_str = num2str(mean_Mx, '%.3f');
% mean_My_str = num2str(mean_My, '%.3f');

% 导出 X 图 (命名：前缀_X_泰勒因子值.png)
if isvalid(fig_X_handle)
    saveName_X = [fileName_save, '_X_', mean_Mx_str, '.png'];
    exportgraphics(fig_X_handle, saveName_X, 'Resolution', 600);
    fprintf('✅ %s 保存成功！\n', saveName_X);
else
    fprintf('❌ 找不到 X 方向图窗，可能已被关闭。\n');
end

% 导出 Y 图 (命名：前缀_Y_泰勒因子值.png，暂不执行)
% if isvalid(fig_Y_handle)
%     saveName_Y = [fileName_save, '_Y_', mean_My_str, '.png'];
%     exportgraphics(fig_Y_handle, saveName_Y, 'Resolution', 600);
%     fprintf('✅ %s 保存成功！\n', saveName_Y);
% else
%     fprintf('❌ 找不到 Y 方向图窗，可能已被关闭。\n');
% end

% 导出标尺图
if isvalid(fig_CB_handle)
    saveName_CB = [fileName_save, '_Colorbar.png'];
    exportgraphics(fig_CB_handle, saveName_CB, 'Resolution', 600);
    fprintf('✅ %s 保存成功！\n', saveName_CB);
else
    fprintf('❌ 找不到标尺图窗，可能已被关闭。\n');
end

fprintf('--------------------------------------\n');
