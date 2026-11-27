function sigmaDisMPa = hx_dislocation_strengthening(rhoGND, taylorFactor, temperatureC)
% 根据 Taylor 公式估算 Hastelloy X 的 GND 强化贡献，结果单位为 MPa。
% 直接运行 hx_dislocation_strengthening，在命令窗口按提示输入。
% rhoGND 单位为 m^-2，taylorFactor 无量纲。
% 计算温度可取 20 至 900 ℃，默认 815 ℃。
% rhoGND 和 taylorFactor 可为标量或向量。向量按样品顺序配对，结果为列向量。
% 示例：sigma = hx_dislocation_strengthening(1e14, 3.06, 815)

interactiveMode = nargin == 0;
if ~interactiveMode
    narginchk(2, 3);
end
if nargin < 3
    temperatureC = 815;
end
if interactiveMode
    temperatureInput = strtrim(input('请输入计算温度（20–900 ℃，直接回车默认 815 ℃）：', 's'));
    if ~isempty(temperatureInput)
        temperatureC = str2double(temperatureInput);
    end
end
validateattributes(temperatureC, {'numeric'}, ...
    {'scalar', 'real', 'finite', '>=', 20, '<=', 900}, mfilename, 'temperatureC');

if interactiveMode
    rhoGND = str2double(input('请输入 GND 位错密度（m^-2，例如 1e14）：', 's'));
    taylorFactor = str2double(input('请输入 Taylor 因子 M（例如 3.06）：', 's'));
end

validateattributes(rhoGND, {'numeric'}, ...
    {'vector', 'nonempty', 'real', 'finite', 'nonnegative'}, mfilename, 'rhoGND');
validateattributes(taylorFactor, {'numeric'}, ...
    {'vector', 'nonempty', 'real', 'finite', 'positive'}, mfilename, 'taylorFactor');
if ~isscalar(rhoGND) && ~isscalar(taylorFactor) && numel(rhoGND) ~= numel(taylorFactor)
    error('hx_dislocation_strengthening:SampleCountMismatch', ...
        'rhoGND 和 taylorFactor 均为向量时，元素个数必须相同。');
end

% 使用 Haynes HASTELLOY X 数据表的公制动态杨氏模量和室温泊松比。
temperatureTableC = [20, 100, 200, 300, 400, 500, 600, 700, 800, 900];
youngModulusTableGPa = [205, 202, 198, 192, 187, 180, 173, 165, 157, 148];
poissonRatio = 0.32;
shearModulusTableGPa = youngModulusTableGPa / (2 * (1 + poissonRatio));
shearModulusTableGPa(1) = 77.6;  % Elgiloy 给出的 20 ℃ 剪切模量。
shearModulusGPa = round(interp1(temperatureTableC, shearModulusTableGPa, ...
    double(temperatureC), 'linear'), 1);

alpha = 0.20;
burgersVectorM = 0.250e-9;
shearModulusPa = shearModulusGPa * 1e9;

rhoGND = double(rhoGND(:));
taylorFactor = double(taylorFactor(:));
sigmaDisPa = alpha * shearModulusPa * burgersVectorM .* taylorFactor .* sqrt(rhoGND);
sigmaMPa = sigmaDisPa / 1e6;
if interactiveMode && nargout == 0
    fprintf('%g ℃ 下的 GND 位错强化贡献 = %.2f MPa（G = %.1f GPa）\n', ...
        temperatureC, sigmaMPa, shearModulusGPa);
else
    sigmaDisMPa = sigmaMPa;
end
end
