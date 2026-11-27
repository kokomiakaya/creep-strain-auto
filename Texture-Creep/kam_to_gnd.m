function rhoGND = kam_to_gnd(meanKamDeg)
% 根据平均 KAM（度）计算 GND 密度（m^-2）。
% 输入 kam_to_gnd 可交互计算，或用 rho = kam_to_gnd(0.50) 获取结果。

stepSizeUm = 1;          % EBSD 扫描步长（μm）
burgersVectorNm = 0.25;  % Burgers 矢量的模（nm）

if nargin == 0
    meanKamDeg = str2double(input('请输入平均 KAM（度）：', 's'));
end
validateattributes(meanKamDeg, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'nonnegative'}, mfilename, 'meanKamDeg');

meanKamRad = double(meanKamDeg) * pi / 180;
stepSizeM = stepSizeUm * 1e-6;
burgersVectorM = burgersVectorNm * 1e-9;
gndDensity = 2 * meanKamRad / (stepSizeM * burgersVectorM);

if nargout == 0
    fprintf('GND 密度 = %.6e m^-2\n', gndDensity);
else
    rhoGND = gndDensity;
end
end
