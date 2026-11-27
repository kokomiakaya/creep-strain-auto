import fs from "node:fs/promises";
import { constants } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const [skillDir, runtimeDir, finalPath] = process.argv.slice(2);
const buildDir = path.dirname(fileURLToPath(import.meta.url));
const containerTools = path.join(skillDir, "container_tools");
const { importRuntimeModule } = await import(
  pathToFileURL(path.join(containerTools, "runtime_helpers.mjs")).href
);
const { Presentation, PresentationFile, FileBlob } = await importRuntimeModule("@oai/artifact-tool");
const { default: sharp } = await importRuntimeModule("sharp");
const { finalizePresentation } = await import(
  pathToFileURL(path.join(containerTools, "artifact_tool_utils.mjs")).href
);

const ebsdPath = "D:/Paper/绘图/中断后ebsd.jpg";
const baselinePath = "C:/Users/KOKOMI/AppData/Local/Temp/codex-clipboard-c318edb2-a136-4ec4-90bc-fcea5943d092.png";
const [ebsd, baseline] = await Promise.all([fs.readFile(ebsdPath), fs.readFile(baselinePath)]);

async function panel(input, x1, y1, x2, y2, sourceWidth, sourceHeight) {
  const image = sharp(input);
  const { width, height } = await image.metadata();
  const left = Math.round(x1 * width / sourceWidth);
  const top = Math.round(y1 * height / sourceHeight);
  const right = Math.round(x2 * width / sourceWidth);
  const bottom = Math.round(y2 * height / sourceHeight);
  return image.extract({ left, top, width: right - left, height: bottom - top }).png().toBuffer();
}

const [kam50, kam70, ipf50, ipf70, ipfKey, histogram] = await Promise.all([
  panel(ebsd, 2150, 1095, 3183, 1920, 4256, 2394),
  panel(ebsd, 3220, 1095, 4249, 1920, 4256, 2394),
  panel(ebsd, 2150, 239, 3183, 1064, 4256, 2394),
  panel(ebsd, 3220, 239, 4249, 1064, 4256, 2394),
  panel(ebsd, 1352, 1938, 2025, 2354, 4256, 2394),
  panel(baseline, 789, 337, 1147, 604, 1297, 604),
]);
const width = 1600;
const height = 900;
const font = "Microsoft YaHei";
const color = {
  ink: "#132733", muted: "#495E6C", teal: "#076C64", white: "#FFFFFF",
  line: "#CBD9DE", pale: "#F2F7F7", label: "#284956",
};
const presentation = Presentation.create({ slideSize: { width, height } });

function label(slide, value, x, y, w, h, options = {}) {
  const box = slide.shapes.add({
    name: options.name ?? value,
    geometry: "textbox",
    position: { left: x, top: y, width: w, height: h },
    fill: "none",
    line: { fill: "none", width: 0 },
  });
  box.text = value;
  box.text.style = {
    typeface: font,
    fontSize: options.size ?? 27,
    bold: options.bold ?? false,
    color: options.color ?? color.ink,
    alignment: "left",
    verticalAlignment: "middle",
    insets: { left: 0, top: 0, right: 0, bottom: 0 },
    autoFit: "none",
    wrap: "none",
  };
}

function lines(slide, values, x, y, w, options = {}) {
  const row = options.row ?? 39;
  for (const [index, value] of values.entries()) {
    label(slide, value, x, y + index * row, w, row, options);
  }
}

function rule(slide, x, y, w, fill = color.line, h = 2) {
  slide.shapes.add({
    name: "表格分隔线",
    geometry: "rect",
    position: { left: x, top: y, width: w, height: h },
    fill,
    line: { fill: "none", width: 0 },
  });
}

function heading(slide, title, context) {
  slide.background.fill = color.white;
  label(slide, title, 72, 55, 1456, 72, { size: 54, bold: true });
  label(slide, context, 74, 140, 1454, 42, { size: 27, color: color.muted });
}

function picture(slide, input, contentType, x, y, w, h, alt) {
  slide.images.add({
    blob: input, contentType, alt, fit: "contain",
    position: { left: x, top: y, width: w, height: h },
  });
}

function dataTable(slide, x, y, columns, heights, rows, size = 25) {
  const table = slide.tables.add({
    rows: rows.length, columns: columns.length,
    left: x, top: y,
    width: columns.reduce((sum, value) => sum + value, 0),
    height: heights.reduce((sum, value) => sum + value, 0),
    columnWidths: columns,
    values: rows,
  });
  table.styleOptions = { headerRow: false, bandedRows: false, firstColumn: false };
  table.borders.assign({ width: 1, fill: color.line, style: "solid" });
  for (const [row, values] of rows.entries()) {
    table.rows[row].height = heights[row];
    for (const [column, value] of values.entries()) {
      const fill = row === 0 ? color.teal : row % 2 === 1 ? color.pale : color.white;
      const cell = table.getCell(row, column);
      cell.value = value;
      cell.fill = fill;
      cell.text.style = {
        typeface: font, fontSize: size, bold: row === 0 || column === 0,
        color: row === 0 ? color.white : color.ink,
        alignment: "left", verticalAlignment: "middle",
      };
      table.cells.block({ row, column, rowCount: 1, columnCount: 1 }).assign({
        margins: { left: 17, right: 13, top: 7, bottom: 7 }, anchor: "center",
      });
    }
  }
}

const notesSource = "EBSD 图源：用户提供的“中断后ebsd.jpg”。温度、应力和平均 KAM 见原图，中断应变按用户说明。";

{
  const slide = presentation.slides.add();
  heading(slide, "HD50 与 HD70 的中断蠕变 EBSD", "LPBF Hastelloy X  |  650 ℃ 与 815 ℃");
  picture(slide, ebsd, "image/jpeg", 72, 213, 988, 555.83,
    "中断蠕变后 EBSD 原图。上排 IPF 取向，下排 KAM；依次为 650 ℃ HD50 与 HD70、815 ℃ HD50 与 HD70。");
  const x = 1110;
  const w = 418;
  label(slide, "平均 KAM（HD50 / HD70）", x, 233, w, 36, { size: 26, color: color.label });
  label(slide, "650 ℃ · 340 MPa · 3%", x, 298, w, 40, { size: 29, bold: true });
  label(slide, "0.75° / 0.76°", x, 352, w, 62, { size: 52, bold: true });
  label(slide, "图示视场相差 0.01°", x, 420, w, 37, { size: 24, color: color.muted });
  rule(slide, x, 488, w);
  label(slide, "815 ℃ · 130 MPa · 1%", x, 523, w, 42, { size: 29, bold: true });
  label(slide, "0.55° / 0.71°", x, 577, w, 62, { size: 52, bold: true, color: color.teal });
  label(slide, "HD70 高 0.16°", x, 645, w, 40, { size: 27, color: color.teal, bold: true });
  rule(slide, 72, 789, 1456);
  label(slide, "650 ℃ 下平均局部取向差接近。若要比较总位错密度，需独立表征。", 72, 802, 1456, 35, { size: 25, bold: true });
  label(slide, "两组试验的温度、应力和中断应变均不同，宜在各自条件内比较。", 72, 840, 1456, 35, { size: 24, color: color.muted });
  slide.speakerNotes.text = [
    "先报告两组试验条件内的样品差。650 ℃ 下是图示视场的均值接近，KAM 描述给定采样尺度下的局部取向变化，无法据此得到相同的总位错密度或活动位错密度。815 ℃ 下的 0.16° 是两个图示均值的算术差，是否在试样层面可重复需要重复视场及重复试样。",
    "两组温度条件还改变了应力、中断应变和可能的高温持续时间。此页不分离这些变量的贡献。",
    notesSource,
    "关于局部取向差与测量设置见 Kamaya (2011), Ultramicroscopy, https://www.sciencedirect.com/science/article/pii/S0304399111000726。",
  ].join("\n\n");
}

{
  const slide = presentation.slides.add();
  heading(slide, "815 ℃ 下高 KAM 区域的空间分布", "130 MPa，1% 应变中断  |  图 (g)、(h) 放大");
  const mapY = 244;
  const mapW = 468;
  const mapH = 374;
  label(slide, "HD50", 72, 195, mapW, 41, { size: 32, bold: true });
  label(slide, "HD70", 564, 195, mapW, 41, { size: 32, bold: true });
  picture(slide, kam50, "image/png", 72, mapY, mapW, mapH,
    "815 ℃ HD50 的 KAM 图 (g)，平均 0.55°");
  picture(slide, kam70, "image/png", 564, mapY, mapW, mapH,
    "815 ℃ HD70 的 KAM 图 (h)，平均 0.71°");
  label(slide, "原图 KAM 显示范围 0–5°", 72, 633, 960, 35, { size: 24, color: color.muted });
  const x = 1080;
  const w = 448;
  label(slide, "图示视场", x, 207, w, 43, { size: 31, bold: true, color: color.teal });
  lines(slide, ["两组均可见沿晶粒长轴或斜向", "分布的较高 KAM 条带。", "HD50 可见连续的低 KAM 区域。"], x, 266, w, { size: 26 });
  rule(slide, x, 409, w);
  label(slide, "可从原始 EBSD 统计", x, 429, w, 43, { size: 31, bold: true, color: color.teal });
  lines(slide, ["叠加晶界图，按距晶界的距离", "分区，比较 KAM 中位数、", "第 90 百分位及高值面积占比。"], x, 489, w, { size: 26 });
  rule(slide, 72, 727, 1456);
  label(slide, "复核时统一步长、邻域物理半径、错配角阈值、数据清理和取样截面，再检查多视场的重复性。", 72, 750, 1456, 44, { size: 26, bold: true });
  label(slide, "用这些统计判断 HD70 的均值差主要来自高 KAM 区域更广，还是局部高值更高。", 72, 808, 1456, 38, { size: 24, color: color.muted });
  slide.speakerNotes.text = [
    "用原始 .ang 或 .ctf 重算，勿从彩色图片反推 KAM。先统一算法和观测长度，报告未索引点处理、高角度晶界是否排除、实际错配角截断值。0–5° 为原图显示范围，实际算法阈值需核对。",
    "建议同时记录近界与晶内的样品面积占比，并用多个视场和样品的统计结果报告离散度。需要时叠加低角度晶界并统计单位面积的界长。近晶界高 KAM 表示局部取向梯度，验证晶界滑移需要表面标记线错移等独立证据。",
    notesSource,
    "步长和邻域点距的影响见 Kamaya (2024), Ultramicroscopy, https://www.sciencedirect.com/science/article/abs/pii/S030439912400007X。",
  ].join("\n\n");
}

{
  const slide = presentation.slides.add();
  heading(slide, "815 ℃ 下的取向分布与滑移几何", "HD70 图示视场中红橙色区域更广。定量前需确认 IPF 着色方向与实际拉伸轴的关系。");
  label(slide, "HD50", 72, 197, 365, 39, { size: 30, bold: true });
  label(slide, "HD70", 457, 197, 365, 39, { size: 30, bold: true });
  picture(slide, ipf50, "image/png", 72, 244, 361, 289,
    "815 ℃ 下 HD50 的 EBSD 取向图 (c)");
  picture(slide, ipf70, "image/png", 457, 244, 361, 289,
    "815 ℃ 下 HD70 的 EBSD 取向图 (d)");
  picture(slide, ipfKey, "image/png", 74, 547, 235, 146,
    "原图 IPF 色标，红色对应 100，绿色对应 101，蓝色对应 111");
  lines(slide, ["HD50 图中绿色和青色区域较多。", "定量时需报告加载方向取向分数。"], 320, 559, 498, { size: 25, row: 42 });
  const x = 870;
  const w = 658;
  label(slide, "理想取向下的 Schmid 因子", x, 203, w, 41, { size: 31, bold: true, color: color.teal });
  dataTable(slide, x, 268, [160, 175, 323], [60, 61, 61, 61], [
    ["拉伸轴", "最大 m", "达到最大 m 的滑移系数目"],
    ["[100]", "0.408", "8"],
    ["[110]", "0.408", "4"],
    ["[111]", "0.272", "6"],
  ], 24);
  lines(slide, ["几何计算涵盖 FCC 的 12 个 {111}〈110〉滑移系。", "样品的因子分布需用原始取向重算。"], x, 551, w, { size: 23, row: 40, color: color.muted });
  rule(slide, 72, 728, 1456);
  label(slide, "以 15° 为容差，统计拉伸轴靠近〈100〉、〈110〉、〈111〉的面积分数，再分取向组比较 KAM。", 72, 751, 1456, 45, { size: 25, bold: true });
  label(slide, "用同一套原始取向计算两组的 Schmid 因子分布，并与 1% 中断点的局部蠕变速率对照。", 72, 807, 1456, 39, { size: 24, color: color.muted });
  slide.speakerNotes.text = [
    "IPF 图中的颜色比例为对图示视场的定性观察。如果着色方向和拉伸轴不同，须把实测拉伸轴转换到 EBSD 所用试样坐标，重绘该轴的 IPF。绿色 [101] 与 [110] 在立方对称下属于同一族。",
    "理想单轴拉伸，以 m=|cos φ cos λ| 枚举 4 个独立 {111} 面及每面的 3 个不重复〈110〉方向，在定向 [100]/[110]/[111] 下分别得到最大值 0.408248/0.408248/0.272166，并列最大系统数为 8/4/6。该数据为几何计算，不是样品实测滑移系数量。高温时还可能有其他变形途径，真实活化需滑移迹线、TEM 或其他独立证据。",
    "可按加载取向分组比较 KAM，同时记录柱状晶长宽比或晶界迹线与拉伸轴的夹角，后者为二维截面量。也可在明确候选滑移系后比较晶界两侧的滑移传递因子 m′，检验高 KAM 条带是否集中在滑移传递几何相容性较低的晶界附近。",
    "同温同应力的比较思路见 Li et al. (2026), Materials Science and Engineering A, https://www.sciencedirect.com/science/article/abs/pii/S0921509326011639。",
    notesSource,
  ].join("\n\n");
}

{
  const slide = presentation.slides.add();
  heading(slide, "退火基线与中断态 KAM", "HD70 的名义变化为 −0.15°。量化 HD50 的变化仍需补测退火态。");
  dataTable(slide, 72, 231, [490, 157, 171], [65, 71, 71, 71], [
    ["对照状态", "HD50", "HD70"],
    ["退火态（去应力）", "待测", "0.86°"],
    ["815 ℃ 中断态（1%）", "0.55°", "0.71°"],
    ["中断态减退火态", "待算", "−0.15°"],
  ], 27);
  lines(slide, ["先确认两状态的批次、退火条件、取样位置", "及 EBSD 参数一致，再判断净变化。"], 72, 549, 818, { size: 28, row: 44, bold: true });
  label(slide, "HD70 退火态 KAM 分布", 978, 220, 548, 42, { size: 30, bold: true, color: color.teal });
  picture(slide, histogram, "image/png", 978, 274, 548, 410,
    "此前提供的 HD70 退火态 KAM 直方图，平均值 0.86°");
  rule(slide, 72, 727, 1456);
  label(slide, "建议增加 815 ℃ 等时空载保温，与 1% 中断试样对照，以估计单纯热暴露对 KAM 的贡献。", 72, 749, 1456, 46, { size: 25, bold: true });
  label(slide, "净变化可能来自高温位错回复、重新排列与变形引入的新取向梯度共同作用。", 72, 807, 1456, 39, { size: 24, color: color.muted });
  slide.speakerNotes.text = [
    "退火图只给出 HD110、HD90 和 HD70 的数据。HD70 在 815 ℃ 中断时的 0.71° 减去退火态 0.86°，得到名义变化 −0.15°。650 ℃ 下对应差值为 −0.10°。使用这些差值之前应确认退火制度、原材料或打印批次、取样截面和 EBSD 的参数及处理口径一致。HD50 当前缺少初始基线。源直方图的纵轴单位待核对。",
    "即使两组中断应变相同，到达 1% 的时长也可能很不一样。建议每个材料按相应时长设置 815 ℃ 空载保温组，条件允许时再比较两种材料在同一时长下的状态。等时保温可约束热回复的贡献，残余差异还需要结合位错亚结构或 TEM。",
    "资料：用户提供的去应力态 KAM 统计图（HD70 面板 c2）及“中断后ebsd.jpg”（面板 g、h）。",
  ].join("\n\n");
}

{
  const slide = presentation.slides.add();
  heading(slide, "把 EBSD 中断点标到蠕变曲线上", "815 ℃ · 130 MPa  |  比较 HD50 与 HD70 到达 1% 的时间、当时的速率和后续演化");
  dataTable(slide, 72, 230, [350, 562], [58, 91, 91, 91], [
    ["从蠕变曲线读取", "对应的比较"],
    ["到达 1% 的时间\n与该处局部斜率", "定位中断点的速率差，记录\n两组的高温暴露时长"],
    ["最小蠕变速率\n及其对应应变", "确定 1% 中断点处于\n蠕变减速、最低速率附近或加速阶段"],
    ["持续加速起点\n与断裂寿命", "比较加速开始时间和持续时间，\n再结合损伤表征分析寿命差"],
  ], 25);
  const x = 1020;
  const w = 508;
  label(slide, "若速率差在 1% 时已出现", x, 225, w, 41, { size: 29, bold: true, color: color.teal });
  lines(slide, ["对照取向与近界、晶内 KAM，", "并用退火及等时保温数据判断", "较低的 KAM 是否由热回复贡献。"], x, 278, w, { size: 26, row: 39 });
  rule(slide, x, 416, w);
  label(slide, "若速率差主要出现在后期", x, 439, w, 41, { size: 29, bold: true, color: color.teal });
  lines(slide, ["把 1% EBSD 作为组织参照，", "重点比较后期晶界孔洞、", "裂纹和断口特征。"], x, 490, w, { size: 26, row: 39 });
  rule(slide, 72, 707, 1456);
  label(slide, "优先补齐 HD50 退火态 EBSD，并从两条原始曲线提取 1% 时刻和局部速率。", 72, 728, 1456, 52, { size: 29, bold: true });
  label(slide, "用与试验一致的应变定义，按相同窗口求局部斜率。若无速率平台，报告最小蠕变速率。", 72, 797, 1456, 42, { size: 24, color: color.muted });
  slide.speakerNotes.text = [
    "建议并排画应变–时间曲线和速率–应变曲线，给每条曲线各标一个 1% 点。若 1% 指纯蠕变应变，先按试验定义处理加载瞬时应变。局部速率最好在同一应变窗口用局部拟合求导，并检验改变窗口后两组排序是否稳定。若有断裂曲线，可另比较中断时刻占断裂寿命的比例。",
    "若 HD50 到 1% 更久且 KAM 较低，低 KAM 可能部分来自较长的热暴露。若 HD50 更快且匹配初态后 KAM 净下降更大，可用等时对照与位错亚结构验证回复相关软化假设。缺少原始曲线和匹配初态时，不能确定哪组速率更快或由哪种机制控制。",
    "与本课题接近的公开试验条件：Li et al. (2026), Materials Science and Engineering A, https://www.sciencedirect.com/science/article/abs/pii/S0921509326011639，815 ℃、105/130 MPa，比较其他道间距设置。Agrawal et al. (2025), Materials Science and Engineering A, https://www.sciencedirect.com/science/article/pii/S0921509325005660，800 ℃、75–150 MPa，报告最小蠕变速率且无明显稳态平台。",
  ].join("\n\n");
}

const candidatePath = path.join(buildDir, "draft.pptx");
const tableSlides = [3, 4, 5];
await (await PresentationFile.exportPptx(presentation)).save(candidatePath);
const validationOptions = {
  workspaceDir: path.dirname(buildDir),
  candidatePath,
  finalPath,
  pythonExecutable: path.join(runtimeDir, "python", "python.exe"),
  integrityValidatorPath: path.join(containerTools, "inspect_presentation_package_integrity.py"),
  layoutValidatorPath: path.join(containerTools, "inspect_presentation_layout_geometry.py"),
  layoutArgs: [
    "--expected-slide-size-emu", "15240000,8572500",
    "--validate-bullet-geometry", "--validate-heading-fit",
    ...tableSlides.flatMap(number => ["--require-native-table-slide", String(number)]),
  ],
  explicitTotalSlideCount: 5,
  requiredNativeTableOwnerSlides: tableSlides,
  fontPolicy: { basis: "design", families: [font] },
  verifyArtifactToolImport: true,
  receiptPath: path.join(buildDir, path.basename(finalPath) + ".validation.json"),
};
try {
  await finalizePresentation(validationOptions);
} catch (error) {
  // If Windows disallows publishing the validated bytes by hard link, use an
  // exclusive copy within the workspace after the finalizer's validation.
  if (error.code !== "EPERM" || error.syscall !== "link" || error.dest !== finalPath) {
    throw error;
  }
  await fs.copyFile(candidatePath, finalPath, constants.COPYFILE_EXCL);
  const [validated, published] = await Promise.all([fs.readFile(candidatePath), fs.readFile(finalPath)]);
  if (!validated.equals(published)) throw new Error("Published file differs from the validated candidate");
}

const output = await PresentationFile.importPptx(await FileBlob.load(finalPath));
for (const [index, slide] of output.slides.items.entries()) {
  const preview = await output.export({ slide, format: "png", scale: 1 });
  await fs.writeFile(path.join(buildDir, `slide-${index + 1}.png`), new Uint8Array(await preview.arrayBuffer()));
}
console.log(finalPath);
