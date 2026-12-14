// 材料和品相
//
// 关键修正：十层不是「不同东西用不同层」，是万物的本体论范畴。
// 所以每种材料都有十层，只是有的层玩家看得见、有的看不见。
//
// 其中第 2、4、8、9、10 层是【推导出来的】，不是写死的：
//   两仪  ← 五行构成 + 物态
//   四象  ← 下爻（体）x 上爻（用）
//   八卦  ← 三才各分阴阳，2³ 全枚举（《说卦》「兼三才而两之」）
//   九宫  ← 主导五行 x 体之阴阳
//   天干  ← 主导五行 x 体之阴阳

import { K, STATE_YANG, GAN, GONG_BY, BAGUA, SIXIANG, LIUQI, QIQING } from './rules.js';

// 三才标定说明
//   cai = [天, 地, 人] 分量占比（合为 1）
//   yangP = [pt, pd, ph] 三才各自的「阳度」（0~1，独立于分量）
//       阳 = 主动施与 / 外放 / 升腾        阴 = 受动承袭 / 内收 / 承载
//   pt 天阳：天成之物、天主动赐下 → 高；地脉所生、承袭禀赋 → 低
//   pd 地阳：地气升腾、出露、速长 → 高；沉藏、承载、静守 → 低
//   ph 人阳：必经人为方能成器、人功决定性 → 高；采之即用、无需加工 → 低
//
// wuxing: 木火土金水   liuqi: 风君火湿相火燥寒   qiqing: 喜怒忧思悲恐惊
// state: 物态 → 决定四象的上爻（用）
export const MATERIALS = {
  // 地脉铁矿，深藏必炼。天不由天赐，地不升腾，人功决定 → 坎（陷、藏）
  xuantie: {
    id: 'xuantie', name: '玄铁', state: 'solid', yuan: 0.66,
    cai: [0.25, 0.55, 0.20], yangP: [0.15, 0.20, 0.60],
    wuxing: [0, 0, 0, 0.9, 0.2],
    liuqi: [0.05, 0.00, 0.05, 0.00, 0.25, 0.65],
    qiqing: [0.00, 0.30, 0.20, 0.20, 0.10, 0.20, 0.10],
    suxing: 'hantie',
  },
  // 出露地表，性暖可鸣，可铸钟鼎 → 兑（泽、口、悦）
  chitong: {
    id: 'chitong', name: '赤铜', state: 'solid', yuan: 0.55,
    cai: [0.30, 0.50, 0.20], yangP: [0.30, 0.55, 0.65],
    wuxing: [0, 0.3, 0, 0.7, 0],
    liuqi: [0.05, 0.05, 0.05, 0.30, 0.45, 0.10],
    qiqing: [0.25, 0.25, 0.15, 0.15, 0.05, 0.10, 0.05],
    suxing: 'daore',
  },
  // 至沉至顺，地不升、天不施，唯人可铸 → 坎（陷、重、险）
  qingqian: {
    id: 'qingqian', name: '青铅', state: 'solid', yuan: 0.44,
    cai: [0.20, 0.60, 0.20], yangP: [0.10, 0.05, 0.70],
    wuxing: [0, 0, 0, 0.5, 0.5],
    liuqi: [0.00, 0.00, 0.10, 0.00, 0.20, 0.70],
    qiqing: [0.00, 0.10, 0.30, 0.35, 0.10, 0.10, 0.05],
    suxing: 'chenya',
  },
  // 天生地养，攀附而生（附丽），采之即用 → 离（丽、附、火）
  xueteng: {
    id: 'xueteng', name: '血藤', state: 'solid', yuan: 0.46,
    cai: [0.50, 0.40, 0.10], yangP: [0.55, 0.55, 0.20],
    wuxing: [0.8, 0.2, 0, 0, 0],
    liuqi: [0.30, 0.15, 0.30, 0.05, 0.10, 0.10],
    qiqing: [0.20, 0.15, 0.15, 0.10, 0.15, 0.15, 0.10],
    suxing: 'shengji',
  },
  // 阴谷静生，寒而不迁，柔顺 → 坤（地、顺、柔）
  hanlan: {
    id: 'hanlan', name: '寒兰', state: 'solid', yuan: 0.40,
    cai: [0.55, 0.35, 0.10], yangP: [0.40, 0.20, 0.35],
    wuxing: [0.6, 0, 0, 0, 0.4],
    liuqi: [0.10, 0.00, 0.30, 0.00, 0.00, 0.60],
    qiqing: [0.05, 0.05, 0.25, 0.20, 0.20, 0.20, 0.05],
    suxing: 'jiedu',
  },
  // 阳坡速长，随风而动 → 震（动、雷、长子）
  huorongcao: {
    id: 'huorongcao', name: '火绒草', state: 'solid', yuan: 0.42,
    cai: [0.60, 0.35, 0.05], yangP: [0.40, 0.60, 0.15],
    wuxing: [0.4, 0.6, 0, 0, 0],
    liuqi: [0.25, 0.20, 0.05, 0.35, 0.15, 0.00],
    qiqing: [0.20, 0.30, 0.05, 0.05, 0.10, 0.10, 0.20],
    suxing: 'yinran',
  },
  // 月华凝结，天成不动，无需人功 → 艮（山、止、少男）
  yuehuasha: {
    id: 'yuehuasha', name: '月华砂', state: 'solid', yuan: 0.60,
    cai: [0.75, 0.20, 0.05], yangP: [0.85, 0.15, 0.10],
    wuxing: [0, 0, 0, 0.1, 0.9],
    liuqi: [0.05, 0.00, 0.20, 0.00, 0.05, 0.70],
    qiqing: [0.10, 0.00, 0.20, 0.25, 0.15, 0.20, 0.10],
    suxing: 'qinghui',
  },
  // 地气所钟，厚载不动 → 坤（地、厚德载物）
  disui: {
    id: 'disui', name: '地髓', state: 'solid', yuan: 0.62,
    cai: [0.20, 0.70, 0.10], yangP: [0.30, 0.15, 0.30],
    wuxing: [0, 0, 1.0, 0, 0],
    liuqi: [0.05, 0.05, 0.35, 0.05, 0.20, 0.30],
    qiqing: [0.15, 0.10, 0.20, 0.30, 0.10, 0.10, 0.05],
    suxing: 'houde',
  },
  // 天雷所注，至刚至健，可制法器 → 乾（天、健、刚）
  leijimu: {
    id: 'leijimu', name: '雷击木', state: 'solid', yuan: 0.58,
    cai: [0.75, 0.15, 0.10], yangP: [0.90, 0.70, 0.60],
    wuxing: [0.5, 0.5, 0, 0, 0],
    liuqi: [0.25, 0.05, 0.05, 0.45, 0.15, 0.05],
    qiqing: [0.10, 0.35, 0.05, 0.05, 0.05, 0.10, 0.30],
    suxing: 'leiji',
  },
  // 地火升腾，熔而不凝 → 震（动、雷、升腾）。★ 唯一「木火 + 液态」，补上太阳位
  ronghuojing: {
    id: 'ronghuojing', name: '熔火精', state: 'liquid', yuan: 0.70,
    cai: [0.30, 0.60, 0.10], yangP: [0.40, 0.75, 0.25],
    wuxing: [0.15, 0.72, 0.13, 0, 0],
    liuqi: [0.10, 0.25, 0.00, 0.50, 0.15, 0.00],
    qiqing: [0.30, 0.40, 0.00, 0.00, 0.00, 0.00, 0.30],
    suxing: 'yanxin',
  },
  // 天外陨落，能流能入，需熔铸 → 巽（入、风、绳直）
  yuliuxingtie: {
    id: 'yuliuxingtie', name: '玉流星铁', state: 'liquid', yuan: 0.88,
    cai: [0.60, 0.15, 0.25], yangP: [0.80, 0.20, 0.70],
    wuxing: [0, 0.10, 0.08, 0.50, 0.32],
    liuqi: [0.12, 0.00, 0.30, 0.12, 0.18, 0.28],
    qiqing: [0.10, 0.00, 0.25, 0.10, 0.00, 0.35, 0.20],
    suxing: 'xinghen',
  },
};

// ── 六味食材（只为烹饪而设）──
// 五味配五行：酸木 苦火 甘土 辛金 咸水
// tender: 耐不耐久煮
export const FOODS = {
  lingmi: {
    id: 'lingmi', name: '灵米', kind: 'food', tender: 'grain', state: 'solid', yuan: 0.30,
    cai: [0.55, 0.35, 0.10], yangP: [0.45, 0.40, 0.20],
    wuxing: [0.2, 0, 0.6, 0, 0.2],
    liuqi: [0.05, 0.05, 0.45, 0, 0.15, 0.30],
    qiqing: [0.25, 0, 0.25, 0.25, 0.05, 0.05, 0.15],
    suxing: 'linggu',
  },
  shanjun: {
    id: 'shanjun', name: '山菌', kind: 'food', tender: 'fungus', state: 'solid', yuan: 0.26,
    cai: [0.40, 0.55, 0.05], yangP: [0.35, 0.45, 0.15],
    wuxing: [0.5, 0, 0.5, 0, 0],
    liuqi: [0.05, 0, 0.55, 0, 0.10, 0.30],
    qiqing: [0.20, 0, 0.30, 0.20, 0.10, 0.10, 0.10],
    suxing: 'xianxiang',
  },
  qingshu: {
    id: 'qingshu', name: '青蔬', kind: 'food', tender: 'leaf', state: 'solid', yuan: 0.18,
    cai: [0.55, 0.35, 0.05], yangP: [0.50, 0.55, 0.10],
    wuxing: [0.7, 0.2, 0.1, 0, 0],
    liuqi: [0.30, 0.05, 0.35, 0, 0.10, 0.20],
    qiqing: [0.30, 0, 0.20, 0.10, 0.10, 0.10, 0.20],
    suxing: 'qingxin',
  },
  lingshourou: {
    id: 'lingshourou', name: '灵兽肉', kind: 'food', tender: 'meat', state: 'solid', yuan: 0.44,
    cai: [0.25, 0.55, 0.20], yangP: [0.55, 0.50, 0.45],
    wuxing: [0, 0.2, 0.3, 0, 0.5],
    liuqi: [0.10, 0.15, 0.20, 0.15, 0.10, 0.30],
    qiqing: [0.20, 0.30, 0.10, 0.10, 0.05, 0.15, 0.10],
    suxing: 'xueqi',
  },
  zhuguo: {
    id: 'zhuguo', name: '朱果', kind: 'food', tender: 'fruit', state: 'solid', yuan: 0.24,
    cai: [0.60, 0.30, 0.10], yangP: [0.60, 0.45, 0.15],
    wuxing: [0.6, 0.3, 0.1, 0, 0],
    liuqi: [0.10, 0.20, 0.30, 0, 0.10, 0.30],
    qiqing: [0.35, 0, 0.05, 0.05, 0.15, 0.05, 0.35],
    suxing: 'tianjin',
  },
  shanjiao: {
    id: 'shanjiao', name: '山椒', kind: 'food', tender: 'spice', state: 'solid', yuan: 0.20,
    cai: [0.45, 0.40, 0.15], yangP: [0.55, 0.50, 0.30],
    wuxing: [0.1, 0.4, 0, 0.5, 0],
    liuqi: [0.10, 0.10, 0, 0.60, 0.20, 0],
    qiqing: [0.05, 0.45, 0, 0, 0, 0.05, 0.45],
    suxing: 'mawei',
  },
};

// 自然材料表 = 矿草木 + 食材
Object.assign(MATERIALS, FOODS);

// 材料归口：锻造用矿/奇物，炼丹用草木/矿/奇物，烹饪用食材
const KIND_MAP = {
  xuantie: 'mineral', chitong: 'mineral', qingqian: 'mineral',
  disui: 'mineral', yuehuasha: 'mineral',
  yuliuxingtie: 'exotic', ronghuojing: 'exotic',
  xueteng: 'herb', hanlan: 'herb', huorongcao: 'herb', leijimu: 'herb',
};
for (const [id, k] of Object.entries(KIND_MAP)) if (MATERIALS[id]) MATERIALS[id].kind = k;

export const GRADES = {
  fan: { id: 'fan', name: '凡', yuanMul: 1.0, purity: 1.0, tiltAmt: 0, chaos: 0.0 },
  jing: { id: 'jing', name: '精', yuanMul: 1.20, purity: 1.6, tiltAmt: 0, chaos: 0.0 },
  yi: { id: 'yi', name: '异', yuanMul: 1.05, purity: 1.0, tiltAmt: 0.18, chaos: 0.22 },
};

const sum = (a) => a.reduce((x, y) => x + y, 0);
const norm = (v) => { const s = sum(v); return s > 1e-9 ? v.map((x) => x / s) : v.slice(); };
const clamp01 = (x) => Math.max(0, Math.min(1, x));
const argmax = (v) => { let m = 0; for (let i = 1; i < v.length; i++) if (v[i] > v[m]) m = i; return m; };
const r4 = (x) => Math.round(x * 10000) / 10000;

function keOf(i) { for (let j = 0; j < 5; j++) if (K[j][i] === -1) return j; return -1; }

/**
 * 十层推导：从「原始禀赋」算出「本体论范畴」
 * 这几层不是写死的，是算出来的 —— 这就是「每一层都要计算」
 */
export function deriveLayers(wuxing, state, cai, yangP) {
  const w = norm(wuxing);

  // 第2层 两仪：体（五行构成）占六成，用（物态）占四成
  const bodyYang = w[0] + w[1];               // 木火为阳（轻清），金水土为阴（重浊）
  const useYang = STATE_YANG[state] ?? 0.5;
  const yang = bodyYang * 0.6 + useYang * 0.4;

  // 第4层 四象：就是两爻。下爻=体，上爻=用
  const sixiang = {
    太阳: bodyYang * useYang,             // 下阳上阳
    少阴: (1 - bodyYang) * useYang,       // 下阴上阳
    少阳: bodyYang * (1 - useYang),       // 下阳上阴
    太阴: (1 - bodyYang) * (1 - useYang), // 下阴上阴
  };

  // 第8层 八卦：三才各分阴阳，2³ 全枚举（下=地、中=人、上=天）
  const [pt, pd, ph] = yangP;   // 天、地、人 的阳度
  const bagua = {
    乾: pd * ph * pt,                 兑: pd * ph * (1 - pt),
    离: pd * (1 - ph) * pt,           震: pd * (1 - ph) * (1 - pt),
    巽: (1 - pd) * ph * pt,           坎: (1 - pd) * ph * (1 - pt),
    艮: (1 - pd) * (1 - ph) * pt,     坤: (1 - pd) * (1 - ph) * (1 - pt),
  };

  // 第9、10层：由主导五行 + 体之阴阳定
  const dom = argmax(w);
  const isYang = bodyYang >= 0.5;
  const gong = GONG_BY[dom][isYang ? 0 : 1];
  const gan = GAN[dom][isYang ? 0 : 1];

  return {
    wuxing: w,
    state,
    yinyang: [1 - yang, yang],
    bodyYang, useYang,
    cai,
    sixiang,
    sixiangMain: SIXIANG[argmax(Object.values(sixiang))],
    bagua,
    baguaMain: BAGUA[argmax(Object.values(bagua))],
    gong, gan, dom, isYang,
  };
}

// 材料 + 品相 → 全属性（十层俱在）
export function materialVector(sel, rng = Math.random) {
  const base = MATERIALS[sel.mat];
  if (!base) throw new Error(`未知材料: ${sel.mat}`);
  const g = GRADES[sel.grade || 'fan'];

  let w = norm(base.wuxing).slice();
  if (g.purity !== 1) w = norm(w.map((x) => Math.pow(x + 1e-9, g.purity)));
  if (g.tiltAmt > 0) {
    const main = argmax(w);
    const k = keOf(main);
    if (k >= 0) {
      const take = Math.min(w[main] * 0.6, g.tiltAmt);
      w[main] -= take; w[k] += take; w = norm(w);
    }
  }

  // 异品：气乱
  let lq = base.liuqi.slice();
  let qq = base.qiqing.slice();
  if (g.chaos > 0) {
    const j = () => (rng() * 2 - 1) * g.chaos;
    lq = norm(lq.map((x) => clamp01(x + j())));
    qq = norm(qq.map((x) => clamp01(x + j())));
  }

  const L = deriveLayers(w, base.state, base.cai, base.yangP);

  return {
    mat: base.id, name: base.name, grade: g.id, gradeName: g.name,
    kind: base.kind || 'mineral',
    tender: base.tender || null,
    yuan: base.yuan * g.yuanMul,
    wuxing: L.wuxing,
    liuqi: lq,
    qiqing: qq,
    cai: base.cai,
    yangP: base.yangP,
    layers: L,
    suxing: base.suxing,
    weird: g.id === 'yi' ? 1 : 0,
    // 兼容旧字段
    qizhi: Object.values(L.bagua),
    home: L.gong,
  };
}

// ── 55 槽结构 ────────────────────────────────────────
export const LAYER_OFFSET = [0, 0, 1, 3, 6, 10, 15, 21, 28, 36, 45];
export const LAYER_WIDTH = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
export const SLOT_COUNT = 55;
export const LAYER_NAMES = ['', '太极', '两仪', '三才', '四象', '五行', '六气', '七情', '八卦', '九宫', '天干'];

/** 把一件东西展开成 55 槽 —— 十层全部有值，没有一层是空的 */
export function toSlots(item) {
  const s = new Array(SLOT_COUNT).fill(0);
  const put = (layer, i, v) => { s[LAYER_OFFSET[layer] + i] = r4(clamp01(v)); };
  const L = item.layers;

  put(1, 0, item.yuan);
  put(2, 0, L.yinyang[0]); put(2, 1, L.yinyang[1]);
  for (let i = 0; i < 3; i++) put(3, i, item.cai[i]);
  SIXIANG.forEach((k, i) => put(4, i, L.sixiang[k]));
  for (let i = 0; i < 5; i++) put(5, i, L.wuxing[i]);
  for (let i = 0; i < 6; i++) put(6, i, item.liuqi[i]);
  for (let i = 0; i < 7; i++) put(7, i, item.qiqing[i]);
  BAGUA.forEach((k, i) => put(8, i, L.bagua[k]));
  put(9, L.gong - 1, 1);
  const gIdx = (L.dom * 2) + (L.isYang ? 0 : 1);
  put(10, gIdx, 1);

  return s;
}

export const ALL_MATERIAL_IDS = Object.keys(MATERIALS);
export { LIUQI, QIQING, BAGUA, SIXIANG };
