import { writeFile } from 'node:fs/promises';

const width = 1200, height = 694;
const panelWidth = 308, panelHeight = 176;
const columns = [168, 512, 856], rowPositions = [138, 394];
const ink = '#192934', muted = '#50616c', hairline = '#dce4e7';
const warm = '#994820', cool = '#21626c', damage = '#7e263b';
const rows = [0, 26, 58, 93, 134, 176];
const shapes = [
  [[29,26,23,28,21,19], [65,62,57,66,60,52], [105,93,80,74,69,62], [150,134,114,98,91,84], [238,214,184,149,108,100], [270,257,228,196,164,143], [294,285,270,246,225,211]],
  [[24,23,27,23,21,24], [50,54,58,61,55,59], [84,87,85,91,94,92], [109,112,110,113,108,103], [171,171,173,172,172,175], [223,226,227,224,218,223], [259,259,254,258,257,262], [288,288,293,293,287,285]],
];
const fills = [
  ['#edf0ef','#e3e9e8','#f4f5f2','#e6ebea','#f6e7d8','#efd8c2','#edf0ef','#e3e8e8'],
  ['#edf1f0','#e5ebec','#f1f3f2','#e3e9e9','#dfedec','#cfe3e5','#e9eeee','#f2f4f3','#e1e8e9'],
];
const junctions = [
  ['M0,57 L13,69 L24,65','M28,93 L47,108 L64.2,105','M60.6,130 L67,120 L71.1,117','M93,26 L111,33 L128.4,35','M104.4,153 L120,162 L153.5,155','M163.5,135 L192,150 L222,143','M270,58 L288,70 L308,61'],
  ['M0,54 L14,63 L26.5,62','M21.4,125 L43,135 L55,134','M57.6,55 L72,66 L86.9,69','M88.6,79 L102,88 L113,93','M226.7,49 L242,42 L256.2,44','M258.8,149 L269,143 L286.4,146'],
];
const translations = {
  zh: {
    title: 'HD50 与 HD70 的蠕变损伤机制',
    subtitle: '815 °C  /  Hastelloy X  /  Y 向单轴拉伸', load: '拉伸轴',
    columns: ['晶界形貌与受力', '局部变形', '损伤演化'],
    rowLabels: [['倾斜晶界滑移'], ['外延生长', '更连续']],
    labels: [
      ['35–55° 倾斜晶界较多', '名义分解剪应力在 45° 达峰'],
      ['沿倾斜晶界萌生空洞', '高剪应力促进晶界相对滑移'],
      ['空洞长大并聚合', '沿同一晶界形成裂纹'],
      ['多数晶界近似平行于 Y', '名义法向拉应力较低'],
      ['相邻晶粒滑移几何不匹配', '跨界滑移受阻，应变难以协调'],
      ['局部晶界空洞形核', '可进一步发展为局部开裂'],
    ],
    legend: ['关注晶界', '滑移迹线', '空洞／裂纹'],
    note: 'θ 为截面晶界迹线与 Y 轴的夹角；晶粒与损伤形貌均为示意，未按比例绘制。',
  },
  en: {
    title: 'Creep damage mechanisms in HD50 and HD70',
    subtitle: '815 °C  /  Hastelloy X  /  Uniaxial tension along Y', load: 'Tensile axis',
    columns: ['Boundary geometry and loading', 'Local deformation', 'Damage evolution'],
    rowLabels: [['Sliding on inclined', 'boundaries'], ['More continuous', 'epitaxial growth']],
    labels: [
      ['More boundaries inclined at 35–55°', 'Nominal resolved shear peaks at 45°'],
      ['Cavities nucleate on inclined boundaries', 'High shear promotes boundary sliding'],
      ['Cavities grow and coalesce', 'An intergranular crack forms'],
      ['Most boundaries lie nearly parallel to Y', 'Low nominal normal traction'],
      ['Slip mismatch at the boundary', 'Poor slip transfer limits accommodation'],
      ['Cavitation starts at a local site', 'A local intergranular crack may develop'],
    ],
    legend: ['Boundary of interest', 'Slip traces', 'Cavity / crack'],
    note: 'θ is the angle between a boundary trace in the section and Y. Grain and damage morphologies are schematic and not to scale.',
  },
};

const esc = (value) => String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const path = (data, fill = 'none', stroke = 'none', thickness = 1, extra = '') => `<path d="${data}" fill="${fill}" stroke="${stroke}" stroke-width="${thickness}" ${extra}/>`;
const line = (x1, y1, x2, y2, stroke, thickness = 1, extra = '') => `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${stroke}" stroke-width="${thickness}" ${extra}/>`;
const text = (x, y, value, cls, extra = '') => `<text x="${x}" y="${y}" class="${cls}" ${extra}>${esc(value)}</text>`;
const oval = (x, y, rx, ry, fill, rotation = 0, extra = '') => `<ellipse cx="${x}" cy="${y}" rx="${rx}" ry="${ry}" transform="rotate(${rotation} ${x} ${y})" fill="${fill}" ${extra}/>`;

function arrow(x1, y1, x2, y2, color, thickness, head = 7) {
  const length = Math.hypot(x2 - x1, y2 - y1);
  const ux = (x2 - x1) / length, uy = (y2 - y1) / length;
  const bx = x2 - ux * head, by = y2 - uy * head, side = head * 0.44;
  return line(x1, y1, x2 - ux * head * 0.58, y2 - uy * head * 0.58, color, thickness)
    + path(`M${x2},${y2} L${bx - uy * side},${by + ux * side} L${bx + uy * side},${by - ux * side} Z`, color);
}

function grainNetwork(rowIndex) {
  const boundaries = shapes[rowIndex];
  const padded = [rows.map(() => 0), ...boundaries, rows.map(() => panelWidth)];
  const points = (boundary) => boundary.map((x, index) => `${x},${rows[index]}`);
  return padded.slice(0, -1).map((boundary, index) => path(`M${[...points(boundary), ...points(padded[index + 1]).reverse()].join(' L')} Z`, fills[rowIndex][index])).join('')
    + boundaries.map((boundary) => path(`M${points(boundary).join(' L')}`, 'none', '#839397', 1.14)).join('')
    + junctions[rowIndex].map((data) => path(data, 'none', '#839397', 1.06)).join('')
    + path(`M${points(boundaries[4]).join(' L')}`, 'none', rowIndex === 0 ? warm : cool, 2.35);
}

function localMechanism(index) {
  const dashed = 'stroke-dasharray="4 4"';
  const key = 'symbol outline';
  const whiteEdge = 'stroke="#fff" stroke-width="1.05"';
  const focus = () => oval(172, 99, 15, 27, '#f8e7eb', 0, 'opacity="0.92" stroke="#bd8794" stroke-width="1.05"') + line(172, 73, 172, 125, cool, 2.35);
  if (index === 0) return line(135,107,135,40,ink,1.35,dashed)
    + arrow(135,55,135,39,ink,1.3,6)
    + path('M135,71 A36,36 0 0 1 160.46,81.54','none',ink,1.42)
    + oval(135,107,2.6,2.6,warm,0,whiteEdge) + text(150,68,'θ',key) + text(127,38,'Y',key,'text-anchor="end"');
  if (index === 1) return arrow(130,68,98,100,warm,2.6,9) + arrow(168,132,200,100,warm,2.6,9) + text(208,119,'τ',`${key} warm`)
    + [[176,66,5.3,3.2],[149,93,7,4.1],[123,119,5.3,3.1]].map(([x,y,rx,ry]) => oval(x,y,rx,ry,damage,-45,whiteEdge)).join('');
  if (index === 2) return '<g transform="translate(149 93) rotate(-45)">'
    + path('M-64,0 L-52,-2 C-43,-6 -38,-9 -31,-5 L-21,-1 L-12,-3 C-3,-12 9,-9 17,-4 L25,-1 C31,-2 39,-8 48,-4 L59,1 L64,0 L54,3 C45,8 33,5 25,2 L15,5 C5,10 -5,7 -12,3 L-21,2 L-31,5 C-41,8 -49,4 -54,2 Z',damage,'#fff',1.2) + '</g>';
  if (index === 3) return line(189,116,189,45,ink,1.35,dashed) + arrow(189,58,189,44,ink,1.3,6)
    + text(197,50,'Y',key) + text(198,105,'θ ≈ 0°',`${key} cool`);
  if (index === 4) return focus()
    + path('M114,65 L170,89 M113,75 L170,99 M112,86 L170,111','none',cool,1.55)
    + path('M181,92 L221,71 M181,104 L220,84 M182,114 L220,97','none',cool,1.45,`${dashed} opacity="0.62"`)
    + [[127,81],[141,87],[152,92],[161,96],[168,99]].map(([x,y]) => `<g transform="translate(${x} ${y}) rotate(23)">${path('M-3,0 H3 M0,-5 V0','none',cool,1.45)}</g>`).join('')
    + arrow(121,55,151,68,cool,1.8,6.8);
  return focus() + path('M172,77 C170,83 165,88 166,96 C165,106 170,114 172,119 C174,112 179,105 179,97 C179,89 174,83 172,77 Z',damage,'#fff',1.15);
}

function makeSvg(language) {
  const copy = translations[language];
  const legendY = 653;
  const panels = rowPositions.map((y, rowIndex) => {
    const rowName = ['HD50', 'HD70'][rowIndex];
    const accent = [warm, cool][rowIndex];
    return line(36,y + 24,58,y + 24,accent,3) + text(35,y + 68,rowName,'sample')
      + copy.rowLabels[rowIndex].map((label,index) => text(36,y + 97 + index * 22,label,'row-label')).join('')
      + columns.map((x,columnIndex) => {
        const index = rowIndex * columns.length + columnIndex;
        const letter = 'abcdef'[index];
        const [label, description] = copy.labels[index];
        return `<g id="panel-${letter}" transform="translate(${x} ${y})"><title>${esc(`${rowName}: ${label}`)}</title>`
          + grainNetwork(rowIndex) + localMechanism(index)
          + `<rect x="0" y="0" width="${panelWidth}" height="${panelHeight}" fill="none" stroke="#bdc9cd" stroke-width="1.15"/>`
          + `<rect x="9" y="9" width="27" height="25" rx="3" fill="#fff" stroke="${hairline}"/>`
          + text(22.5,27,letter,'panel-letter','text-anchor="middle"')
          + text(0,202,label,'caption') + text(0,225,description,'description') + '</g>'
          + (columnIndex < 2 ? arrow(x + 315,y + 88,x + 337,y + 88,'#74848d',1.5,6.5) : '');
      }).join('\n');
  }).join('\n');
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" role="img" lang="${language}">
<title>${esc(copy.title)}</title><desc>${esc(copy.subtitle)}. ${esc(copy.note)}</desc>
<style>
text{font-family:Arial,'Microsoft YaHei','Noto Sans CJK SC',sans-serif;fill:${ink}}
path,line{stroke-linecap:round;stroke-linejoin:round}
.title{font-size:35px;font-weight:700;letter-spacing:-0.55px}.subtitle{font-size:17px;fill:${muted}}
.column{font-size:17.5px;font-weight:700}.sample{font-size:31px;font-weight:700;letter-spacing:-0.5px}.row-label{font-size:14px;fill:${muted}}
.caption{font-size:${language === 'zh' ? 18 : 15.5}px;font-weight:700}.description{font-size:${language === 'zh' ? 15.5 : 14}px;fill:${muted}}
.panel-letter,.symbol{font-size:17px;font-weight:700}.outline{paint-order:stroke;stroke:#fff;stroke-width:3.8px;stroke-linejoin:round}
.warm{fill:${warm}}.cool{fill:${cool}}.legend{font-size:13px;fill:${muted}}.note{font-size:12.5px;fill:${muted}}
</style>
<rect width="${width}" height="${height}" fill="#fff"/>
${text(34,52,copy.title,'title')}${text(36,81,copy.subtitle,'subtitle')}
${arrow(1048,72,1048,37,ink,1.75,8)}${text(1060,54,'Y','symbol')}${text(1082,54,copy.load,'description')}
${line(36,97,1164,97,hairline)}
${copy.columns.map((label,index) => text(columns[index],122,label,'column')).join('')}
${line(36,378,1164,378,hairline)}
${panels}
${line(36,632,1164,632,hairline)}
${line(36,legendY - 2,45,legendY - 2,warm,2.5)}${line(48,legendY - 2,57,legendY - 2,cool,2.5)}${text(64,legendY + 3,copy.legend[0],'legend')}
${line(237,legendY + 2,258,legendY - 6,cool,1.7,'stroke-dasharray="4 3"')}${text(265,legendY + 3,copy.legend[1],'legend')}
${oval(391,legendY - 2,7,4,damage,-25)}${text(405,legendY + 3,copy.legend[2],'legend')}
${text(36,677,copy.note,'note')}
</svg>`;
}

for (const language of Object.keys(translations)) {
  const svgFile = new URL(`HD50-HD70-815C-${language}.svg`, import.meta.url);
  await writeFile(svgFile, makeSvg(language), 'utf8');
}
