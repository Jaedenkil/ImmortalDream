// 象数推演 · 规则表 v2
// 全部可调参数集中在这里。将来原样导出 JSON 喂给 Godot 的 data/。

// ── 五行 ──────────────────────────────────────────────
// 索引固定：0木 1火 2土 3金 4水
export const WUXING = ['木', '火', '土', '金', '水'];
export const SHENG_PAIRS = [[0, 1], [1, 2], [2, 3], [3, 4], [4, 0]];
export const KE_PAIRS = [[0, 2], [1, 3], [2, 4], [3, 0], [4, 1]];
export const K = Array.from({ length: 5 }, () => new Array(5).fill(0));
for (const [a, b] of SHENG_PAIRS) K[a][b] = 1;
for (const [a, b] of KE_PAIRS) K[a][b] = -1;
export const relLabel = (i, j) => (K[i][j] > 0 ? `${WUXING[i]}生${WUXING[j]}` : `${WUXING[i]}克${WUXING[j]}`);

// ── 八卦气质（第二套关系系统）────────────────────────
// 八气成四对「错卦」：刚↔柔、动↔静、寒↔热、钝↔锐
// 这一段对应第 8 层「八卦」的 8 个槽，与五行正交：
//   五行管「能不能合」，气质管「合出来什么手感」
export const QIZHI = ['刚', '柔', '动', '静', '寒', '热', '钝', '锐'];
export const QIZHI_PAIRS = [[0, 1], [2, 3], [4, 5], [6, 7]];

// ── 九宫（世界位置）──────────────────────────────────
// 洛书九宫配五行：坎一水、坤二土、震三木、巽四木、中五土、乾六金、兑七金、艮八土、离九火
export const POSITIONS = [
  { gong: 1, name: '坎一', element: 4 },
  { gong: 2, name: '坤二', element: 2 },
  { gong: 3, name: '震三', element: 0 },
  { gong: 4, name: '巽四', element: 0 },
  { gong: 5, name: '中五', element: 2 },
  { gong: 6, name: '乾六', element: 3 },
  { gong: 7, name: '兑七', element: 3 },
  { gong: 8, name: '艮八', element: 2 },
  { gong: 9, name: '离九', element: 1 },
];

// 飞星：时辰推移让九宫的地气轮转，同一个地方不同时辰地气不同
export function positionElement(gong, phase = 0) {
  const idx = ((gong - 1 + phase) % 9 + 9) % 9;
  return POSITIONS[idx].element;
}

// ── 六气（环境/气候）────────────────────────────────
export const ENVIRONMENTS = {
  feng: { id: 'feng', name: '风（厥阴风木）', element: 0, bias: [0.10, 0, 0, 0, 0], conflictScale: 1.00 },
  junhuo: { id: 'junhuo', name: '君火（少阴君火）', element: 1, bias: [0, 0.12, 0, 0, 0], conflictScale: 1.10 },
  shi: { id: 'shi', name: '湿（太阴湿土）', element: 2, bias: [0, 0, 0.12, 0, 0], conflictScale: 0.95 },
  xianghuo: { id: 'xianghuo', name: '相火（少阳相火）', element: 1, bias: [0, 0.16, 0, 0, 0], conflictScale: 1.20 },
  zao: { id: 'zao', name: '燥（阳明燥金）', element: 3, bias: [0, 0, 0, 0.12, 0], conflictScale: 1.05 },
  han: { id: 'han', name: '寒（太阳寒水）', element: 4, bias: [0, 0, 0, 0, 0.12], conflictScale: 0.90 },
};

// ── 全局系数 ─────────────────────────────────────────
export const CONFIG = {
  blend: 0.5,
  shengGain: 0.30,
  keSuppress: 0.40,
  relationStrength: 1.0,
  pairTraceMin: 0.02,
  pairKeep: 5,
  pairRatio: 0.50,

  // 气质（八卦）这一套
  qizhiClash: 0.35,     // 四对错卦对冲，加多少冲突
  qizhiPure: 0.22,      // 同气叠加，提升纯化度
  qizhiWeight: 1.0,

  // 世界位置
  posWeight: 0.45,      // 地气参与关系的权重
  envWeight: 0.55,      // 天气参与关系的权重

  // 随机：不确定度不来自「运气」，来自「离边界多近」
  // 越靠炸炉线，越飘；离得越远，越稳。
  luckCap: 0.9999,      // ★ 上限：哪怕天时地利人和，也只有 99.99%
  pFloor: 0.0001,       // ★ 下限：哪怕根本不可能，也留 0.01% 的奇迹
  uneaseAmp: 0.95,      // 正好踩在边界上时的最大不确定度
  uneaseSigma: 0.07,    // 边界影响范围
  uneaseWeird: 0.06,    // 每味「异」品额外的不可控

  mutateThreshold: 0.95,
  failThreshold: 1.30,
};

// ── 手法：结算顺序 + 关系权重 ────────────────────────
function sortBy(parts, score, desc = true) {
  return parts.map((p, i) => ({ i, s: score(p) })).sort((a, b) => (desc ? b.s - a.s : a.s - b.s)).map((x) => x.i);
}
function alternate(parts) {
  const idx = parts.map((_, i) => i);
  const out = [];
  let lo = 0, hi = idx.length - 1, takeHead = true;
  while (lo <= hi) { out.push(takeHead ? idx[lo++] : idx[hi--]); takeHead = !takeHead; }
  return out;
}

export const METHODS = {
  cui: {
    id: 'cui', name: '淬', desc: '水法：先寒后热，水势更响、火气被压',
    order: (p) => sortBy(p, (x) => x.wuxing[4]),
    weight: (i, j) => (i === 4 || j === 4 ? 1.35 : 1) * (i === 1 || j === 1 ? 0.65 : 1),
  },
  duan: {
    id: 'duan', name: '锻', desc: '火法：先热后寒，火势更响、水气被压',
    order: (p) => sortBy(p, (x) => x.wuxing[1]),
    weight: (i, j) => (i === 1 || j === 1 ? 1.35 : 1) * (i === 4 || j === 4 ? 0.65 : 1),
  },
  ni: {
    id: 'ni', name: '逆炼', desc: '阴阳交替：首尾对撞，诸气皆烈',
    order: (p) => alternate(p),
    weight: () => 1.2,
  },
};

// ── 品阶 ─────────────────────────────────────────────
export const TIERS = [
  { tier: 1, name: '粗', min: 0.00 },
  { tier: 2, name: '常', min: 0.38 },
  { tier: 3, name: '良', min: 0.52 },
  { tier: 4, name: '珍', min: 0.66 },
  { tier: 5, name: '绝', min: 0.78 },
];

// ── 关系词条（从「生克关系」解码）────────────────────
export const AFFIXES = [
  { id: 'liuxue', name: '流血', mech: '命中已流血目标时，流血层数 +1', test: (f) => f.sheng.has('金生水') },
  { id: 'ranshao', name: '燃烧', mech: '每层燃烧使目标受到的火伤 +8%', test: (f) => f.sheng.has('木生火') },
  { id: 'ningzhi', name: '凝滞', mech: '被减速的目标，闪避降低', test: (f) => f.dom === '水' && f.ke.has('水克火') },
  { id: 'chuanto', name: '穿透', mech: '无视目标 30% 的护甲', test: (f) => f.dom === '金' && f.ke.has('金克木') },
  { id: 'pojia', name: '破甲', mech: '每次命中削减目标护甲，可叠', test: (f) => f.sheng.has('土生金') },
  { id: 'gandian', name: '感电', mech: '命中时向邻近敌人跳跃一次', test: (f) => f.sheng.has('木生火') && f.ke.has('金克木') },
  { id: 'dongjie', name: '冻结', mech: '叠满 4 层定身 1 息', test: (f) => f.dom === '水' && f.entropy < 0.55 },
  { id: 'yinixue', name: '饮血', mech: '造成伤害的 15% 转为自身气血', test: (f) => f.sheng.has('水生木') },
  { id: 'gongsheng', name: '共生', mech: '友方每人增伤，自身减伤', test: (f) => f.entropy > 0.78 },
  { id: 'fanshi', name: '反噬', mech: '受击时反弹三成伤害，自身也受一成', test: (f) => f.outcome === '变异' && f.conflict >= f.mutateT },
  { id: 'shiling', name: '噬灵', mech: '击杀时回复气力，溢出转为护盾', test: (f) => f.sheng.has('火生土') && f.yuan >= 0.62 },
  { id: 'bengjie', name: '崩解', mech: '报废时炸开，波及周围', test: (f) => f.outcome === '变异' && f.conflict >= f.failT - 0.10 },
  { id: 'zhuohun', name: '灼魂', mech: '命中时按目标已损气血追加火伤', test: (f) => f.dom === '火' && f.entropy > 0.50 },
  { id: 'chenyuan', name: '沉渊', mech: '受伤后下一次攻击无视闪避', test: (f) => f.dom === '土' && f.yuan >= 0.62 },
  { id: 'liekong', name: '裂空', mech: '连击第三段附带溅射', test: (f) => f.dom === '金' && f.conflict < 0.40 },
  { id: 'huasheng', name: '化生', mech: '战斗中缓慢恢复周围友方气血', test: (f) => f.dom === '木' && f.entropy > 0.60 },
  { id: 'cuidu', name: '淬毒', mech: '命中中毒目标时，毒性转移给邻近敌人', test: (f) => f.ke.has('水克火') && f.sheng.has('水生木') },
  { id: 'gangqi', name: '罡气', mech: '受到首次伤害时减伤一半', test: (f) => f.entropy < 0.45 && f.yuan >= 0.62 },
  { id: 'yinlei', name: '引雷', mech: '雨天伤害提升，晴天自伤', test: (f) => f.sheng.has('水生木') && f.ke.has('金克木') },
  { id: 'wujiu', name: '无咎', mech: '没有任何额外效果，但自身属性 +20%', test: (f) => f.conflict < 0.28 && f.entropy >= 0.55 && f.entropy <= 0.75 },
];

// ── 固有词条（材料的「宿性」）────────────────────────
// ★ 每个材料独有一条，只有用到它才可能出 —— 这是让每种材料不可替代的关键
export const SUXING = {
  hantie: { id: 'hantie', name: '寒铁', mech: '受击时使攻击者减速', mat: 'xuantie' },
  daore: { id: 'daore', name: '导热', mech: '连续命中同一目标时伤害递增', mat: 'chitong' },
  chenya: { id: 'chenya', name: '沉压', mech: '命中时有机会打断施法', mat: 'qingqian' },
  shengji: { id: 'shengji', name: '生机', mech: '脱战后缓慢恢复气血', mat: 'xueteng' },
  jiedu: { id: 'jiedu', name: '解毒', mech: '免疫中毒，并把毒性转为回血', mat: 'hanlan' },
  yinran: { id: 'yinran', name: '引燃', mech: '火伤会向周围蔓延', mat: 'huorongcao' },
  qinghui: { id: 'qinghui', name: '清辉', mech: '夜间造成的伤害提升', mat: 'yuehuasha' },
  houde: { id: 'houde', name: '厚德', mech: '每战一次，受到致命伤时保留 1 点气血', mat: 'disui' },
  leiji: { id: 'leiji', name: '雷殛', mech: '命中时有几率使目标麻痹一息', mat: 'leijimu' },
  xinghen: { id: 'xinghen', name: '星痕', mech: '留下星力刻痕，遇同源之物共鸣', mat: 'yuliuxingtie' },
  yanxin: { id: 'yanxin', name: '炎心', mech: '熄灭后仍可复燃，灼伤不散', mat: 'ronghuojing' },
  // ── 九火之宿性（火也是实体，会把自己的性传进产物）──
  zhuo: { id: 'zhuo', name: '浊', mech: '地火浊气，命中削弱敌方闪避', mat: '_fire' },
  jing: { id: 'jing', name: '净', mech: '三昧焚尽杂质，炼成之物冲突自减', mat: '_fire' },
  fen: { id: 'fen', name: '焚', mech: '离火附灼，火伤不再熄灭', mat: '_fire' },
  shi: { id: 'shi', name: '蚀', mech: '冥火蚀骨，命中削减目标护甲', mat: '_fire' },
  shenghuo: { id: 'shenghuo', name: '生生', mech: '青莲火意，缓慢回复气血', mat: '_fire' },
  zhen: { id: 'zhen', name: '震', mech: '雷火震魂，几率使其定身', mat: '_fire' },
  hua: { id: 'hua', name: '化', mech: '道火化形，随机得一条他性', mat: '_fire' },
  // ── 食材之宿性 ──
  linggu: { id: 'linggu', name: '灵谷', mech: '食后气力缓复，可代一餐', mat: 'lingmi' },
  xianxiang: { id: 'xianxiang', name: '鲜香', mech: '提味，同席之人皆增一档', mat: 'shanjun' },
  qingxin: { id: 'qingxin', name: '清心', mech: '解郁缓怒，吃后心气平', mat: 'qingshu' },
  xueqi: { id: 'xueqi', name: '血气', mech: '补元气，食后气血充盈', mat: 'lingshourou' },
  tianjin: { id: 'tianjin', name: '天津', mech: '生津解渴，缓「恐」', mat: 'zhuguo' },
  mawei: { id: 'mawei', name: '麻味', mech: '麻舌警醒，缓「思」', mat: 'shanjiao' },
};

export const FORM_BY_DOM = { 木: '杖', 火: '印', 土: '鼎', 金: '刃', 水: '珠' };

// ── 十层的本体论范畴（万物皆有，不是「某些东西才有」）──
//
// 1 太极   存在量        多少
// 2 两仪   阴阳          阴几分、阳几分
// 3 三才   来源          天给的、地给的、人给的
// 4 四象   体内外用      下爻为体、上爻为用
// 5 五行   运动趋势      木火土金水
// 6 六气   气之六态      风寒暑湿燥火（物自身也有，不只是天气）
// 7 七情   应感          受激时的七种响应（对人是情绪，对物是物性）
// 8 八卦   三才分阴阳    2³，由第三层推导
// 9 九宫   位            方位/结构位
// 10 天干  时            周期

export const LIUQI = ['风', '君火', '湿', '相火', '燥', '寒'];
export const QIQING = ['喜', '怒', '忧', '思', '悲', '恐', '惊'];
export const BAGUA = ['乾', '兑', '离', '震', '巽', '坎', '艮', '坤'];
// 八卦错卦对：乾↔坤、兑↔艮、离↔坎、震↔巽（六爻全反）
export const BAGUA_PAIRS = [[0, 7], [1, 6], [2, 5], [3, 4]];
export const SIXIANG = ['太阳', '少阴', '少阳', '太阴'];
export const LAYERS = ['', '太极', '两仪', '三才', '四象', '五行', '六气', '七情', '八卦', '九宫', '天干'];

// 形态 → 「用」的阳度。形越散、越动 → 越阳
//   晶（极有序极静）< 固 < 粉（散而无序，半阳）< 液 < 气（极散极动）
export const STATE_YANG = { crystal: 0.00, solid: 0.15, powder: 0.45, liquid: 0.85, gas: 1.00 };
export const STATE_NAME = { crystal: '晶', solid: '固', powder: '粉', liquid: '液', gas: '气' };
export const STATE_ORDER = ['crystal', 'solid', 'powder', 'liquid', 'gas'];

// 形态对「能不能合」的影响 —— 这是炮制真正的价值
//   粉最易合（接触面大），液易合（可流动），固难，晶最难（太纯太整），气几乎抓不住
export const FORM_REACT = { crystal: 0.70, solid: 0.85, powder: 1.20, liquid: 1.15, gas: 0.60 };

// ── 炮制手法（参照《雷公炮炙论》与外丹术的「伏火」一路）──
// from: 可接受的输入形态   to: 输出形态（same = 不改形）
export const PREP = {
  yan: {
    id: 'yan', name: '研', desc: '研磨成粉，颗粒均匀，最易与他物相合',
    from: ['solid', 'crystal'], to: 'powder',
    yuanMul: 0.97, sharpen: 1.15, liuqiMul: 0.90, shift: null, subdue: 0,
  },
  shuifei: {
    id: 'shuifei', name: '水飞', desc: '水磨取细，去其杂质，古法用于朱砂雄黄',
    from: ['solid', 'crystal'], to: 'powder',
    yuanMul: 0.90, sharpen: 1.35, liuqiMul: 0.55, shift: [0, 0, 0, 0, 0.10], subdue: 0,
  },
  duan: {
    id: 'duan', name: '煅', desc: '烈火煅烧，去其有机之质，其性趋火土',
    from: ['solid', 'powder'], to: 'powder',
    yuanMul: 0.92, sharpen: 1.20, liuqiMul: 0.70, shift: [0, 0.10, 0.10, 0, -0.06], subdue: 0,
  },
  rong: {
    id: 'rong', name: '熔', desc: '熔炼成液，诸气混一，可与他料交融',
    from: ['solid', 'powder'], to: 'liquid',
    yuanMul: 0.95, sharpen: 0.95, liuqiMul: 0.90, shift: [0, 0.06, 0, 0, 0], subdue: 0,
  },
  ning: {
    id: 'ning', name: '凝', desc: '凝结成晶，至纯至整，然极难再与他物相合',
    from: ['liquid'], to: 'crystal',
    yuanMul: 0.90, sharpen: 1.50, liuqiMul: 0.40, shift: null, subdue: 0,
  },
  sheng: {
    id: 'sheng', name: '升', desc: '升华取气，轻清者上，元气十去其四，然能出奇',
    from: ['solid', 'liquid'], to: 'gas',
    yuanMul: 0.55, sharpen: 1.10, liuqiMul: 1.20, shift: [0.08, 0.10, -0.06, -0.04, 0], subdue: 0,
  },
  fu: {
    id: 'fu', name: '伏', desc: '伏火定气，压其烈性，不与诸气争——最能消冲突',
    from: ['solid', 'powder', 'liquid', 'crystal', 'gas'], to: 'same',
    yuanMul: 0.92, sharpen: 1.00, liuqiMul: 0.80, shift: null, subdue: 0.35,
  },
  zhi: {
    id: 'zhi', name: '炙', desc: '以辅料同炙，借其性入物',
    from: ['solid', 'powder'], to: 'same',
    yuanMul: 0.95, sharpen: 1.05, liuqiMul: 0.95, shift: null, subdue: 0, aux: true,
  },
};

// 炙的辅料（酒炙升火、醋炙入木、蜜炙补土、盐炙引水）
export const AUX = {
  jiu: { id: 'jiu', name: '酒', element: 1, amt: 0.14 },
  cu: { id: 'cu', name: '醋', element: 0, amt: 0.14 },
  mi: { id: 'mi', name: '蜜', element: 2, amt: 0.14 },
  yan: { id: 'yan', name: '盐', element: 4, amt: 0.12 },
};

// 天干：按五行配阴阳。[阳干, 阴干]，索引同 WUXING
export const GAN = [['甲', '乙'], ['丙', '丁'], ['戊', '己'], ['庚', '辛'], ['壬', '癸']];

// 九宫：按五行配阴阳。[阳宫, 阴宫]
export const GONG_BY = [[3, 4], [9, 9], [5, 2], [6, 7], [1, 1]];

// ── 可复现随机数 ─────────────────────────────────────
// 分析时用固定种子（可复现），游戏里用 Math.random（真随机）
export function makeRng(seed) {
  if (seed === undefined || seed === null) return Math.random;
  let s = seed >>> 0;
  return function rng() {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
