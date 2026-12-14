// 符箓 · 篆字符文系统
//
// 108 = 36 天罡（主字 / 动词） + 72 地煞（辅字 / 状语）
//   天罡 = 九门 × 四象     （九宫之数 × 四象之数）
//   地煞 = 六气 × 十二辰   （三阴三阳 × 地支）
//
// 一张符 = 一句阴阳相合的话：有动词、有状语。
// 只说动词不说状语 = 话说得不清楚 = 哑符。
//
// 判符四种：灵符 / 哑符 / 断符 / 反符

import { K, WUXING, GAN } from './rules.js';

const r4 = (x) => Math.round(x * 10000) / 10000;
const clamp01 = (x) => Math.max(0, Math.min(1, x));

// ── 九门（做什么）──────────────────────────────────
// wuxing 是这一门的五行倾向，base 是基础强度
export const GATES = [
  { id: 'zhu', name: '诛', wuxing: 3, desc: '攻伐', base: 1.20 },
  { id: 'zhen', name: '镇', wuxing: 2, desc: '镇压', base: 1.05 },
  { id: 'yu', name: '御', wuxing: 2, desc: '护守', base: 1.05 },
  { id: 'fu', name: '缚', wuxing: 0, desc: '束缚', base: 0.95 },
  { id: 'zhi', name: '治', wuxing: 0, desc: '疗愈', base: 0.95 },
  { id: 'zhao', name: '召', wuxing: 1, desc: '召请', base: 1.10 },
  { id: 'xing', name: '行', wuxing: 4, desc: '移行', base: 0.85 },
  { id: 'bian', name: '变', wuxing: 1, desc: '变化', base: 1.00 },
  { id: 'cha', name: '察', wuxing: 4, desc: '观照', base: 0.75 },
];

// ── 四象（以什么势）────────────────────────────────
export const SHI = [
  { id: 'meng', name: '猛', xiang: '太阳', mul: 1.50, dur: 0, cost: 1, desc: '全力一击，一次到底' },
  { id: 'xu', name: '续', xiang: '少阴', mul: 0.80, dur: 3, cost: 1, desc: '绵延不绝' },
  { id: 'chu', name: '蓄', xiang: '少阳', mul: 0.60, dur: 2, cost: 1, desc: '越久越强' },
  { id: 'yin', name: '隐', xiang: '太阴', mul: 0.90, dur: 1, cost: 1, desc: '藏而不发' },
];

// 36 主字的字形
const MAIN_CHARS = {
  zhu: ['斩', '蚀', '锋', '殛'],
  zhen: ['镇', '压', '埋', '封'],
  yu: ['障', '护', '养', '卸'],
  fu: ['缚', '缠', '困', '印'],
  zhi: ['愈', '绵', '滋', '藏'],
  zhao: ['敕', '役', '遣', '附'],
  xing: ['遁', '疾', '游', '潜'],
  bian: ['化', '易', '转', '幻'],
  cha: ['照', '窥', '观', '鉴'],
};

/** 36 天罡：九门 × 四象 */
export const MAIN_GLYPHS = (() => {
  const out = {};
  for (const g of GATES) {
    SHI.forEach((s, si) => {
      const ch = MAIN_CHARS[g.id][si];
      const id = `${g.id}_${s.id}`;
      out[id] = {
        id, char: ch, name: `${g.name}·${s.name}`, gate: g.id, gateName: g.name,
        shi: s.id, shiName: s.name, xiang: s.xiang,
        wuxing: g.wuxing, kind: 'main',
        cost: s.cost,
        power: r4(g.base * s.mul),
        dur: s.dur,
        text: `${g.desc}·${s.desc}`,
      };
    });
  }
  return out;
})();

// ── 地支与六气 ─────────────────────────────────────
export const ZHI12 = [
  { id: 'zi', name: '子', wuxing: 4 }, { id: 'chou', name: '丑', wuxing: 2 },
  { id: 'yin', name: '寅', wuxing: 0 }, { id: 'mao', name: '卯', wuxing: 0 },
  { id: 'chen', name: '辰', wuxing: 2 }, { id: 'si', name: '巳', wuxing: 1 },
  { id: 'wu', name: '午', wuxing: 1 }, { id: 'wei', name: '未', wuxing: 2 },
  { id: 'shen', name: '申', wuxing: 3 }, { id: 'you', name: '酉', wuxing: 3 },
  { id: 'xu', name: '戌', wuxing: 2 }, { id: 'hai', name: '亥', wuxing: 4 },
];

const QI6 = [
  { id: 'feng', name: '风', wuxing: 0 },
  { id: 'junhuo', name: '君火', wuxing: 1 },
  { id: 'shi', name: '湿', wuxing: 2 },
  { id: 'xianghuo', name: '相火', wuxing: 1 },
  { id: 'zao', name: '燥', wuxing: 3 },
  { id: 'han', name: '寒', wuxing: 4 },
];

/** 72 地煞：六气 × 十二辰 */
export const SUB_GLYPHS = (() => {
  const out = {};
  for (const q of QI6) {
    for (const z of ZHI12) {
      const id = `${q.id}_${z.id}`;
      out[id] = {
        id, char: `${q.name}${z.name}`, kind: 'sub',
        qi: q.id, qiName: q.name, zhi: z.id, zhiName: z.name,
        wuxing: q.wuxing,          // 以气为主，辰为辅
        zhiWuxing: z.wuxing,
        cost: 1,
        text: `以${q.name}之气，落于${z.name}位`,
      };
    }
  }
  return out;
})();

export const TOTAL_GLYPHS = Object.keys(MAIN_GLYPHS).length + Object.keys(SUB_GLYPHS).length;

// ── 符纸（容量）────────────────────────────────────
export const PAPERS = [
  { id: 'huang', name: '黄纸', cap: 1, mult: 1.00, note: '最常见，遇水即烂' },
  { id: 'taomu', name: '桃木纸', cap: 2, mult: 1.10, note: '辟邪，耐久好' },
  { id: 'shoupi', name: '灵兽皮', cap: 3, mult: 1.25, note: '可存较重之符' },
  { id: 'yunmu', name: '云母笺', cap: 4, mult: 1.45, note: '不惧水火，极贵' },
  { id: 'yujian', name: '玉简', cap: 5, mult: 1.70, note: '可反复改刻，一次只存一道' },
];

// ── 朱砂（五行）────────────────────────────────────
export const INKS = [
  { id: 'zhusha', name: '朱砂', wuxing: 1, mult: 1.15, note: '至阳，镇邪' },
  { id: 'mo', name: '墨', wuxing: 4, mult: 1.00, note: '最常，平和' },
  { id: 'jinfen', name: '金粉', wuxing: 3, mult: 1.25, note: '锋锐，贵' },
  { id: 'qingdai', name: '青黛', wuxing: 0, mult: 1.05, note: '清透' },
  { id: 'xionghuang', name: '雄黄', wuxing: 2, mult: 1.10, note: '厚实，辟虫' },
];

// ── 判符 ───────────────────────────────────────────
/**
 * @param {object} o { paper, ink, main, mods:[], hour, gan, nowGan }
 */
export function inscribe(o = {}, rng = Math.random) {
  const paper = PAPERS.find((p) => p.id === (o.paper || 'huang'));
  const ink = INKS.find((i) => i.id === (o.ink || 'mo'));
  const main = MAIN_GLYPHS[o.main];
  const mods = (o.mods || []).map((id) => SUB_GLYPHS[id]).filter(Boolean);

  const base = { paper: paper.name, ink: ink.name, mods: mods.map((m) => m.char) };

  // ① 无主字
  if (!main) {
    return { ...base, outcome: '断符', reason: '只有状语没有动词，天道不知你要它做什么', power: 0, gauge: 0 };
  }

  // ② 容量
  const cost = main.cost + mods.reduce((s, m) => s + m.cost, 0);
  if (cost > paper.cap) {
    return {
      ...base, outcome: '断符', main: main.char, cost, cap: paper.cap,
      reason: `${paper.name}只容 ${paper.cap} 字，此符需 ${cost} 字，写不下`, power: 0, gauge: 0,
    };
  }

  // ③ 敕令与值日不合 → 反符
  if (o.gan && o.nowGan && o.gan !== o.nowGan) {
    return {
      ...base, outcome: '反符', main: main.char, cost, cap: paper.cap,
      reason: `敕令写的是${o.gan}日值事，今日却轮到${o.nowGan} —— 名不对，符反噬其主`,
      power: 0, gauge: 0, backlash: true,
    };
  }

  // ④ 朱砂克主字 → 哑符
  if (K[ink.wuxing]?.[main.wuxing] === -1) {
    const why = `${ink.name}属${WUXING[ink.wuxing]}，克主字${WUXING[main.wuxing]}`;
    return {
      ...base, outcome: '哑符', main: main.char, cost, cap: paper.cap,
      reason: `${why} —— 画得出，但不灵`, power: 0, gauge: 0,
    };
  }

  // ⑤ 辅字反克主字 → 哑符（自相矛盾）
  const badMod = mods.find((m) => K[m.wuxing]?.[main.wuxing] === -1);
  if (badMod) {
    return {
      ...base, outcome: '哑符', main: main.char, cost, cap: paper.cap,
      reason: `「${badMod.char}」属${WUXING[badMod.wuxing]}，反克主字 —— 指令自相矛盾`,
      power: 0, gauge: 0,
    };
  }

  // ⑥ 只有「有地方却没写」才叫语焉不详
  //    黄纸只容一字，写满就是写清楚了 —— 入门不该一上来就四成哑符
  const slack = paper.cap - cost;
  let vague = 0;
  if (mods.length === 0 && slack >= 1) vague = 0.35;
  else if (slack >= 2) vague = 0.12;

  // ⑦ 位置对不上：所有地煞的辰都与发符之时不合，才算错时
  const hourMiss = o.hour && mods.length > 0 && mods.every((m) => m.zhi !== o.hour) ? 0.15 : 0;
  // 强度
  const inkBonus = K[ink.wuxing]?.[main.wuxing] === 1 ? 0.15 : 0;   // 朱砂生主字
  const power = main.power * (1 + 0.12 * mods.length) * (ink.mult + inkBonus) * paper.mult;

  // 灵验度：越清楚越准
  let gauge = clamp01(0.92 - vague - hourMiss);
  // 主字反过来克朱砂：符能成，但气不顺
  if (K[main.wuxing]?.[ink.wuxing] === -1) gauge = clamp01(gauge - 0.15);
  const p = Math.min(0.9999, Math.max(0.0001, gauge));
  const roll = rng();

  let outcome = '灵符';
  let reason = '';
  if (roll > p) {
    outcome = '哑符';
    reason = mods.length === 0
      ? '只写了动词，没写对谁、何时、何地 —— 语焉不详'
      : hourMiss > 0 ? '地煞所落之辰与发符之时不合'
        : '气机有滞，画得出却不灵';
  }

  return {
    ...base,
    outcome, reason,
    main: main.char, cost, cap: paper.cap,
    modsDetail: mods.map((m) => m.char),
    power: r4(power),
    gauge: r4(gauge),
    dur: main.dur,
    xiang: main.xiang,
    text: main.text,
    // 时效：写在哪个干的值日，只能管那一旬
    valid: o.gan ? `${o.gan}日一旬` : '当旬',
  };
}

// ── 敕令：十天干各配值事之神 ─────────────────────
// 符上写的干必须与当日值事之干相合，否则反符
export const LING = {
  jia: { gan: '甲', shen: '青龙', wuxing: 0 },
  yi: { gan: '乙', shen: '勾陈', wuxing: 0 },
  bing: { gan: '丙', shen: '朱雀', wuxing: 1 },
  ding: { gan: '丁', shen: '腾蛇', wuxing: 1 },
  wu: { gan: '戊', shen: '天乙', wuxing: 2 },
  ji: { gan: '己', shen: '太常', wuxing: 2 },
  geng: { gan: '庚', shen: '白虎', wuxing: 3 },
  xin: { gan: '辛', shen: '太阴', wuxing: 3 },
  ren: { gan: '壬', shen: '玄武', wuxing: 4 },
  gui: { gan: '癸', shen: '天后', wuxing: 4 },
};

// ── 在持上限与符冲 ───────────────────────────────
export const MAX_HOLD = 3;

/**
 * 一组符之间的相互干扰。
 * 同主字 = 同一条命令反复下，天道只应一次 → 互冲
 * 同一旬之外 = 已过时效 → 不计
 */
export function clashOf(list) {
  const seen = {};
  const rows = [];
  let total = 0;
  for (const t of list) {
    if (!t || t.outcome !== '灵符') continue;
    if (seen[t.main]) {
      total += 0.25;
      rows.push(`「${t.main}」重复，二符相冲，各减两成半`);
    }
    seen[t.main] = 1;
  }
  if (list.length > MAX_HOLD) {
    total += 0.3 * (list.length - MAX_HOLD);
    rows.push(`在持 ${list.length} 张，超灵台之限（${MAX_HOLD}），余者皆滞`);
  }
  return { clash: r4(total), rows, hold: list.length, max: MAX_HOLD };
}

/**
 * 符的加档：作用在「算子强度」上，不是品阶。
 * 符无阶可升，所以天工之赏只能落在「力」上。
 */
export const TALISMAN_FORTUNE = {
  bian: { name: '变爻', base: 0.05, mul: 1.35, note: '笔画自生一画，力增三成半' },
  zhi: { name: '之象', base: 0.006, mul: 1.80, note: '符象自易，力近乎倍' },
  tian: { name: '天工', base: 0.0004, mul: 2.50, note: '非人力所书，力增一倍半' },
};

export function blessTalisman(r, rng = Math.random) {
  if (!r || r.outcome !== '灵符') return r;
  const hits = [];
  let mul = 1;
  if (rng() < TALISMAN_FORTUNE.tian.base) {
    hits.push('天工'); mul *= TALISMAN_FORTUNE.tian.mul;
  } else {
    if (rng() < TALISMAN_FORTUNE.bian.base) { hits.push('变爻'); mul *= TALISMAN_FORTUNE.bian.mul; }
    if (rng() < TALISMAN_FORTUNE.zhi.base) { hits.push('之象'); mul *= TALISMAN_FORTUNE.zhi.mul; }
  }
  if (hits.length) {
    r.prefixes = hits;
    r.power = r4(r.power * mul);
    r.name = `${hits.join('·')}·${r.main}符`;
  }
  return r;
}

// ── 开口：由符纸容量自然控制复杂度 ─────────────────
// 符箓是「门槛最低、天花板最高」的系统：入门一个字，精通一句话。
export const OPEN_TIERS = [
  { tier: 1, name: '入门', paper: 'huang', need: ['main'], say: '抽一张黄纸，挑一个字 —— 就一个选择' },
  { tier: 2, name: '进阶', paper: 'taomu', need: ['main', 'mods'], say: '字 + 一个地煞（对谁、何时）' },
  { tier: 3, name: '熟练', paper: 'shoupi', need: ['main', 'mods', 'ink'], say: '字 + 两煞 + 选朱砂（换五行）' },
  { tier: 4, name: '精通', paper: 'yunmu', need: ['main', 'mods', 'ink', 'gan', 'hour'], say: '全句：字 + 三煞 + 朱砂 + 敕令 + 时辰' },
  { tier: 5, name: '宗师', paper: 'yujian', need: ['main', 'mods', 'ink', 'gan', 'hour'], say: '五字玉简，一字不差' },
];

/** 最简入口：只给一个字。其余全部走默认。 */
export function quick(mainId, rng = Math.random) {
  return inscribe({ main: mainId }, rng);
}

// ── 帮玩家查的统计 ─────────────────────────────────
export function glyphStats() {
  return {
    main: Object.keys(MAIN_GLYPHS).length,
    sub: Object.keys(SUB_GLYPHS).length,
    total: TOTAL_GLYPHS,
  };
}
