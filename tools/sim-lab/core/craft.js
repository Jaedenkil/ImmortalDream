// 火 · 锻造 · 炼丹 · 烹饪
//
// 火不是参数，是实体：有阶、有五行、有性、有宿性。
// 三套手法共用一条底层逻辑，但主攻的层不同：
//   锻造 —— 主攻第 4 层四象（形），求「韧硬平衡」
//   炼丹 —— 主攻第 5 层五行（性），求「一性至极」
//   烹饪 —— 主攻第 7 层七情（应），求「五味调和」

import { K, WUXING, STATE_NAME, AFFIXES, TIERS, CONFIG, makeRng } from './rules.js';
import { deduce } from './engine.js';

// ── 九火 ─────────────────────────────────────────────
// 阶：凡1 灵2 真3 天4 道5。火阶不够，炼不动。
// scatter：散度倍数（好火不散气）
// passRate：宿性传入产物的概率
export const FIRES = {
  chai: { id: 'chai', name: '柴火', tier: 1, element: 0, nature: '温而不纯', suxing: null, scatter: 1.00, passRate: 0.00 },
  tan: { id: 'tan', name: '炭火', tier: 1, element: 1, nature: '燥而稳', suxing: null, scatter: 1.00, passRate: 0.00 },
  dihuo: { id: 'dihuo', name: '地火', tier: 2, element: 1, nature: '猛而浊', suxing: 'zhuo', scatter: 0.85, passRate: 0.20 },
  sanmei: { id: 'sanmei', name: '三昧真火', tier: 3, element: 1, nature: '纯阳温和', suxing: 'jing', scatter: 0.70, passRate: 0.45 },
  nanming: { id: 'nanming', name: '南明离火', tier: 3, element: 1, nature: '至阳至烈', suxing: 'fen', scatter: 0.70, passRate: 0.45 },
  youming: { id: 'youming', name: '九幽冥火', tier: 3, element: 4, nature: '至阴至寒', suxing: 'shi', scatter: 0.70, passRate: 0.45 },
  qinglian: { id: 'qinglian', name: '青莲地心火', tier: 4, element: 0, nature: '生生不息', suxing: 'shenghuo', scatter: 0.60, passRate: 0.70 },
  zixiao: { id: 'zixiao', name: '紫霄雷火', tier: 4, element: 1, nature: '暴烈无常', suxing: 'zhen', scatter: 0.60, passRate: 0.70 },
  hundun: { id: 'hundun', name: '混沌道火', tier: 5, element: -1, nature: '无色无形', suxing: 'hua', scatter: 0.40, passRate: 0.70 },
};

// ── 火候四档（节奏，不是温度）──
export const RHYTHMS = {
  none: { id: 'none', name: '不举火', desc: '冷制' },
  wen: { id: 'wen', name: '文火到底', desc: '慢炖，最省料，草木宜' },
  wu: { id: 'wu', name: '武火到底', desc: '猛炼，最快，金石宜' },
  wen_wu: { id: 'wen_wu', name: '先文后武', desc: '先化开，再猛收' },
  wu_wen: { id: 'wu_wen', name: '先武后文', desc: '先破形，再慢养' },
};

// ── 三套手法 ─────────────────────────────────────────
// fireTier：需火阶   rhythm：标准火候   pool：此法能出的词条池
// gain/lose：一句话说清「必得什么、必失什么」
export const CRAFT = {
  forge: {
    id: 'forge', name: '锻造', layer: 4, layerName: '四象', goal: '韧硬平衡',
    methods: {
      duanda: { id: 'duanda', name: '锻打', fireTier: 1, rhythm: 'wu', pool: ['pojia', 'yinixue'], shift: [0, 0, 0.02, 0.07, 0], mul: 1.00, gain: '密实、韧、延展', lose: '形变、耗元' },
      cuihuo: { id: 'cuihuo', name: '淬火', fireTier: 1, rhythm: 'wu_wen', pool: ['dongjie', 'ningzhi', 'gangqi'], shift: [0, 0, 0, 0.02, 0.10], mul: 1.12, gain: '硬、锋、寒', lose: '脆' },
      huihuo: { id: 'huihuo', name: '回火', fireTier: 1, rhythm: 'wen', pool: ['gongsheng', 'wujiu'], shift: [0, 0.03, 0.03, 0, 0], mul: 0.82, gain: '去脆、留硬', lose: '锋减' },
      zhedie: { id: 'zhedie', name: '折叠', fireTier: 1, rhythm: 'wu', pool: ['chuanto', 'liuxue'], shift: [0, 0, 0, 0.06, 0.02], mul: 1.15, gain: '层叠、韧、纹路', lose: '极耗时' },
      baogang: { id: 'baogang', name: '包钢', fireTier: 2, rhythm: 'wu', pool: ['fanshi', 'pojia'], shift: [0, 0, 0.06, 0.12, 0], mul: 0.95, gain: '外硬内韧', lose: '用料翻倍' },
    },
  },
  alchemy: {
    id: 'alchemy', name: '炼丹', layer: 5, layerName: '五行', goal: '一性至极',
    methods: {
      heyao: { id: 'heyao', name: '合药', fireTier: 0, rhythm: 'none', pool: ['wujiu', 'gongsheng'], shift: [0, 0, 0.02, 0, 0], mul: 1.00, gain: '药性并、配伍', lose: '不成丹' },
      miwan: { id: 'miwan', name: '蜜丸', fireTier: 0, rhythm: 'none', pool: ['yinixue', 'gongsheng'], shift: [0, 0, 0.08, 0, 0], mul: 0.85, gain: '缓释、稳、不伤身', lose: '药力弱' },
      shuifan: { id: 'shuifan', name: '水泛丸', fireTier: 0, rhythm: 'none', pool: ['shiling', 'qinghui'], shift: [0, 0, 0, 0, 0.06], mul: 0.90, gain: '均匀、起效快', lose: '不耐久' },
      huolian: { id: 'huolian', name: '火炼', fireTier: 1, rhythm: 'wu', pool: ['ranshao', 'zhuohun'], shift: [0, 0.12, 0, 0, 0], mul: 1.25, gain: '药力猛、纯度高', lose: '易炸' },
      fenglu: { id: 'fenglu', name: '封炉养丹', fireTier: 1, rhythm: 'wen', pool: ['gangqi', 'wujiu'], shift: [0, 0.03, 0.03, 0, 0], mul: 0.75, gain: '性稳、品阶高', lose: '极慢' },
    },
  },
  cook: {
    id: 'cook', name: '烹饪', layer: 7, layerName: '七情', goal: '五味调和',
    methods: {
      zhi: { id: 'zhi', name: '炙', fireTier: 1, rhythm: 'wu', shift: [0, 0.03, 0, 0.12, 0.02], mul: 1.00, gain: '香、外焦里嫩', lose: '易焦' },
      dun: { id: 'dun', name: '炖', fireTier: 1, rhythm: 'wen', shift: [0.02, 0, 0.14, 0, 0], mul: 1.00, gain: '入味、软烂', lose: '耗时、味散' },
      chao: { id: 'chao', name: '炒', fireTier: 1, rhythm: 'wu', shift: [0, 0.02, 0, 0.10, 0], mul: 1.00, gain: '爽脆、色鲜', lose: '极难掌握' },
      zheng: { id: 'zheng', name: '蒸', fireTier: 1, rhythm: 'wen', shift: [0.03, 0, 0.03, 0, 0], mul: 1.00, gain: '原味、清鲜', lose: '味淡' },
      yanzi: { id: 'yanzi', name: '腌渍', fireTier: 0, rhythm: 'none', shift: [0.10, 0, 0, 0, 0.12], mul: 1.00, gain: '入味、耐存', lose: '极慢' },
    },
  },
};

// ── 加档（赌博）：战火 / 泰坦 / 异象 / 天工 ──
// 道家「阴阳相合」：有阳必有阴，阴不可轻于阳，阳有总数上限，盛极必反。
//   概率只管「稀不稀」，阴阳管「封不封顶」。
//   所以每一档都配一条代价，且代价分量 ≥ 收益分量 × 0.6（独阳不长）。
// ★ 概念区分（很关键，别混）：
//   词条 / 特效 —— 这件东西能干什么（流血、破甲、锋、润、寒铁）。由主性、手法、五行关系、材料固有决定。
//   词缀       —— 这件东西被打得多好、运气多好（变爻、之卦、异象、天工）。挂在名字前面，是品质标签。
//   词缀会改变特效的数量与强度（异象多给一条），但它本身不是特效。

export const FORTUNE = {
  // 变爻：一爻动，其性微移 —— 本卦只改一画
  war: {
    id: 'war', name: '变爻', desc: '一爻动，其性微移', base: 0.060, cap: 0.180,
    yang: { tier: 1, val: 1.0 },
    yin: { tag: '烈', mech: '器性刚烈，耐久 −25%，修复之费倍之', val: 1.0, conflict: 0.06, durability: 0.75, repair: 2 },
  },
  // 之卦：动爻既变，全卦随之 —— 已不是原来那件东西
  titan: {
    id: 'titan', name: '之卦', desc: '卦象全易，脱胎换骨', base: 0.008, cap: 0.030,
    yang: { tier: 1, val: 1.0 },
    yin: { tag: '天妒', mech: '不可修复，且长招觊觎', val: 1.2, conflict: 0.10, durability: 0, repairable: false },
  },
  sign: {
    id: 'sign', name: '异象', desc: '多一条稀有词条', base: 0.025, cap: 0.060,
    yang: { affix: 1, val: 0.5 },
    yin: { tag: '驳', mech: '新性只得六成力，且冲弱原有一条', val: 0.5, conflict: 0.08, affixPower: 0.6, dimSelf: true },
  },
  heaven: {
    id: 'heaven', name: '天工', desc: '非人力可为，+2 阶', base: 0.0005, cap: 0.0005,
    yang: { tier: 2, val: 2.0 },
    yin: { tag: '夺造化', mech: '认主之后不可易主，主人气运渐损', val: 2.2, conflict: 0.15, ownerLuck: -3, bound: true },
  },
};

// 结构性封顶（不是概率封顶）
export const FORTUNE_LIMIT = {
  maxTiers: 2,      // 一炉最多触发两档
  maxYang: 2.5,     // 单件加档总阳值上限
  minYinRatio: 0.9, // 阴 / 阳 至少 0.9，否则「独阳不长」
  backlashPer: 0.15 // 每多一档，反噬率 +15%
};

export function fortuneRates(ctx = {}) {
  const tier = ctx.tier || 1;
  const low = (1 - tier / 5) * 0.040;
  const fire = (ctx.fireTier || 1) >= 4 ? 0.050 : (ctx.fireTier || 1) >= 3 ? 0.030 : 0;
  const home = (ctx.homeHits || 0) > 0 ? 0.020 : 0;
  const bal = (ctx.entropy || 0) > 0.70 ? 0.020 : 0;
  const bonus = low + fire + home + bal;
  return {
    war: Math.min(FORTUNE.war.cap, FORTUNE.war.base + bonus),
    titan: Math.min(FORTUNE.titan.cap, FORTUNE.titan.base + bonus * 0.15),
    sign: Math.min(FORTUNE.sign.cap, FORTUNE.sign.base + bonus * 0.50),
    heaven: FORTUNE.heaven.base,
  };
}

/** 掷加档：阳必配阴，且受三道上限约束 */
function bless(r, rng, priorFortune = 0) {
  if (!r || r.outcome === '炸炉' || r.outcome === '力有不逮') return r;
  const rates = fortuneRates({
    tier: r.tier || 1, fireTier: r.fireTier || 1,
    homeHits: r.homeHits || 0, entropy: r.entropy || 0,
  });
  const baseName = r.name;
  const hits = [];
  const yins = [];
  let tier = r.tier || 1;
  let yang = 0;
  let yin = 0;
  let conflictAdd = 0;
  let affixes = r.affixes.slice();

  // 阴落到数值上
  let durability = 1.0;      // 耐久系数
  let repair = 1;            // 修复费倍数
  let repairable = true;
  let ownerLuck = 0;
  let bound = false;
  let broken = false;

  const take = (key) => {
    if (hits.length >= FORTUNE_LIMIT.maxTiers) return false;
    const f = FORTUNE[key];
    if (yang + f.yang.val > FORTUNE_LIMIT.maxYang) return false;
    hits.push(f.name);
    yang += f.yang.val;
    yin += f.yin.val;
    conflictAdd += f.yin.conflict || 0;
    yins.push({ tag: f.yin.tag, mech: f.yin.mech });

    // ★ 阴兑现成数值
    if (f.yin.durability !== undefined) durability *= f.yin.durability;
    if (f.yin.repair) repair *= f.yin.repair;
    if (f.yin.repairable === false) repairable = false;
    if (f.yin.ownerLuck) ownerLuck += f.yin.ownerLuck;
    if (f.yin.bound) bound = true;

    if (f.yang.tier) tier = Math.min(5, tier + f.yang.tier);
    if (f.yang.affix) {
      const pool = AFFIXES.filter((a) => !affixes.some((x) => x.id === a.id));
      if (pool.length) {
        const picked = pool[Math.floor(rng() * pool.length)];
        // 「驳」：新性只出六成力，且冲弱原有一条
        affixes.push({ ...picked, sign: true, power: f.yin.affixPower || 1 });
        if (f.yin.dimSelf && affixes.length > 1) {
          const i = Math.floor(rng() * (affixes.length - 1));
          affixes[i] = { ...affixes[i], power: (affixes[i].power || 1) * 0.85, dimmed: true };
        }
      }
    }
    return true;
  };

  // 天工独掷，与其余互斥
  if (rng() < rates.heaven) {
    take('heaven');
  } else {
    if (rng() < rates.war) {
      take('war');
      if (hits.length && rng() < rates.titan) take('titan');
    }
    if (rng() < rates.sign) take('sign');
  }

  // 独阳不长：阴不足则自动补「反噬」
  if (yang > 0 && yin < yang * FORTUNE_LIMIT.minYinRatio) {
    yins.push({ tag: '失衡', mech: '阳盛阴弱，气机乖张，冲突自增' });
    conflictAdd += 0.10;
  }

  // 盛极必反：同一件东西加档越多，反噬越重（三档：折 / 损 / 破）
  let backlash = null;
  if (priorFortune > 0 && yang > 0 && rng() < priorFortune * FORTUNE_LIMIT.backlashPer) {
    conflictAdd += 0.12;
    const roll = rng();
    if (roll < 0.20) {
      backlash = '破';
      broken = true;
      durability = 0;
      repairable = false;
      yins.push({ tag: '反噬·破', mech: '屡得天之幸，天收其器：此物报废，只余残料' });
    } else if (roll < 0.50) {
      backlash = '损';
      durability *= 0.5;
      yins.push({ tag: '反噬·损', mech: '天收其半：耐久腰斩' });
    } else {
      backlash = '折';
      tier = Math.max(1, tier - 1);
      yins.push({ tag: '反噬·折', mech: '天收其一：品阶折一' });
    }
  }

  r.tier = tier;
  const td = TIERS.find((t) => t.tier === tier);
  r.tierName = td ? td.name : r.tierName;
  r.affixes = affixes;
  r.conflict = r4((r.conflict || 0) + conflictAdd);
  r.yang = r4(yang);
  r.yin = r4(yin);
  r.prefixes = hits.length ? hits : null;      // 词缀：打造得好/运气好而得的品质标签
  r.effects = r.affixes;                        // 词条：这件东西具体能干什么
  r.fortune = hits.length ? hits : null;        // 兼容旧字段
  r.fortuneYin = yins.length ? yins : null;
  // 阴的数值兑现
  r.durability = Math.round(100 * durability);
  r.repair = repair;
  r.repairable = repairable;
  r.ownerLuck = ownerLuck;
  r.bound = bound;
  r.broken = broken;
  r.backlash = backlash;
  if (hits.length) r.name = `${hits.join('·')}·${baseName}`;
  r.fortuneRates = { war: r4(rates.war), titan: r4(rates.titan), sign: r4(rates.sign), heaven: r4(rates.heaven) };
  return r;
}
// ── 形制：同一个主性，三个系统的产物完全不是一回事 ──
// 锻造出器，炼丹出剂（丸散膏丹汤），烹饪出食
export const FORMS = {
  forge: { 金: '刃', 木: '杖', 土: '甲', 火: '印', 水: '珠' },
  alchemy: { 金: '丹', 木: '丸', 土: '散', 火: '膏', 水: '汤' },
  cook: { 金: '炙', 木: '蔬', 土: '饭', 火: '炒', 水: '羹' },
};

// ── 各系统的开口：由简到繁 ───────────────────────
// 四个系统不该一样复杂：
//   烹饪最浅（放松用）、锻造居中、炼丹稍深、符箓门槛最低但天花板最高
export const OPEN_TIERS = {
  cook: [
    { tier: 1, need: ['parts', 'method'], say: '选料 + 选法，就出菜' },
    { tier: 2, need: ['parts', 'method', 'season'], say: '加调味，把五味调开' },
    { tier: 3, need: ['parts', 'method', 'season', 'age'], say: '看新鲜度，抢时间' },
  ],
  forge: [
    { tier: 1, need: ['parts', 'method'], say: '选料 + 选法，凡火自炼' },
    { tier: 2, need: ['parts', 'method', 'fire'], say: '换火：越阶的灵火能出宿性' },
    { tier: 3, need: ['parts', 'method', 'fire', 'pos'], say: '择位：本命宫加成' },
  ],
  alchemy: [
    { tier: 1, need: ['parts', 'method'], say: '选料 + 选法，成丹看运气' },
    { tier: 2, need: ['parts', 'method', 'fire'], say: '换火：真火散气少、品阶高' },
    { tier: 3, need: ['parts', 'method', 'fire', 'pos'], say: '择位 + 敕时' },
  ],
  talisman: [
    { tier: 1, need: ['main'], say: '黄纸挑一个字' },
    { tier: 2, need: ['main', 'mods'], say: '加地煞' },
    { tier: 3, need: ['main', 'mods', 'ink'], say: '换朱砂' },
    { tier: 4, need: ['main', 'mods', 'ink', 'gan'], say: '定敕令' },
  ],
};

// ── 本命词条（纯正，无任何副作用，必出）──
// 一件器物的"底子"：主性是什么，就带什么。这是玩家的日常快乐，
// 不能连这个都带代价，否则整局都在受罚。
export const ESSENCE = {
  金: { id: 'feng', name: '锋', pure: true, mech: '攻击 +12%，随品阶增' },
  木: { id: 'ren', name: '韧', pure: true, mech: '受到伤害 −8%，随品阶增' },
  水: { id: 'run', name: '润', pure: true, mech: '气血回复 +20%，随品阶增' },
  火: { id: 'lie', name: '烈', pure: true, mech: '暴击 +8%，随品阶增' },
  土: { id: 'jian', name: '坚', pure: true, mech: '护甲 +15%，随品阶增' },
};

export const WUWEI = ['酸', '苦', '甘', '辛', '咸'];   // 酸木 苦火 甘土 辛金 咸水
// 五味入五脏，五脏藏五志
export const ZHI_BY_WEI = ['怒', '喜', '思', '悲', '恐'];  // 酸→怒 苦→喜 甘→思 辛→悲 咸→恐

const sum = (a) => a.reduce((x, y) => x + y, 0);
const norm = (v) => { const s = sum(v); return s > 1e-9 ? v.map((x) => x / s) : v.slice(); };
const r4 = (x) => Math.round(x * 10000) / 10000;
const clamp01 = (x) => Math.max(0, Math.min(1, x));
const argmax = (v) => { let m = 0; for (let i = 1; i < v.length; i++) if (v[i] > v[m]) m = i; return m; };

/** 火与料的生克：火性冲料性则会坏事 */
export function fireClash(fire, wuxing) {
  if (fire.element < 0) return { value: 0, label: '无性之火，不与物争' };
  let ke = 0;
  let sheng = 0;
  for (let i = 0; i < 5; i++) {
    const w = wuxing[i];
    if (w < 1e-6) continue;
    if (K[fire.element][i] === -1) ke += w;
    if (K[fire.element][i] === 1) sheng += w;
  }
  return { value: ke, sheng, label: `火${fire.element >= 0 ? WUXING[fire.element] : '无'}${ke > sheng ? '克' : '生'}料` };
}

/**
 * 烹饪：五味调和，动七情
 * 与炼丹反着来：炼丹求偏，烹饪求和
 * ★ 双向封顶：再好的菜也有 0.01% 翻车；再烂的料也有 0.01% 出奇味
 */
export function cook(parts, opts = {}, rng = Math.random) {
  const method = CRAFT.cook.methods[opts.method] || CRAFT.cook.methods.dun;
  const fire = FIRES[opts.fire || 'chai'];
  const ages = opts.ages || parts.map(() => 0);
  const season = (opts.season || []).slice(0, 2).map((id) => SEASONING[id]).filter(Boolean);

  const overTier = fire.tier < method.fireTier;   // 火不够，不是禁止，是极难

  // 五味 = 五行 + 手法偏移 + 调味 + 陈旧
  const wsum = sum(parts.map((p) => p.yuan)) || 1;
  const raw = new Array(5).fill(0);
  parts.forEach((p, i) => {
    const af = ageShift(ages[i] ?? 0);
    for (let k = 0; k < 5; k++) raw[k] += (p.wuxing[k] + af[k]) * (p.yuan / wsum);
  });
  if (method.shift) for (let k = 0; k < 5; k++) raw[k] += method.shift[k];
  for (const s of season) for (let k = 0; k < 5; k++) raw[k] += s.shift[k];
  for (let k = 0; k < 5; k++) raw[k] = Math.max(0, raw[k]);
  const W = norm(raw);

  // 调和度：一味独大则不和
  const mx = Math.max(...W);
  const harmony = clamp01(1 - (mx - 0.2) / 0.8);

  // 耐煮匹配：叶菜拿去炖，一定烂
  const fit = TENDER_FIT[method.id] || [];
  const tenderMatch = parts.length ? parts.filter((p) => fit.includes(p.tender)).length / parts.length : 0;

  // 新鲜度
  const avgAge = ages.reduce((a, b) => a + b, 0) / Math.max(1, ages.length);
  const fresh = clamp01(1 - avgAge * 0.30);

  // 火：凡火够用；灵火做灵膳更香，但过阶的火会「过火」
  const fireMatch = overTier ? 0 : fire.tier >= 4 ? 0.9 : 1.0;

  // 本分
  let score = harmony * 0.45 + tenderMatch * 0.30 + fresh * 0.15 + fireMatch * 0.10;
  if (overTier) score = CONFIG.pFloor;

  // ★ 双向封顶
  const pNorm = Math.min(CONFIG.luckCap, Math.max(CONFIG.pFloor, score));
  const roll = rng();
  let miracle = false;
  let flop = false;

  if (roll > 1 - CONFIG.pFloor) {          // 0.01% 奇迹
    miracle = true;
  } else if (roll >= pNorm) {              // 没达到本分
    flop = true;
  }

  const base = gradeOf(score);
  let grade = base;
  if (miracle) grade = overTier ? '神品' : '上品';
  else if (flop) grade = downGrade(base);

  // 神来之笔：跟战火同一套逻辑，只是作用在品级上
  const fr = fortuneRates({ tier: 2, fireTier: fire.tier, homeHits: 0, entropy: harmony });
  const grace = rng() < fr.war;
  if (grace && !flop) grade = upGrade(grade);

  let outcome = grade === '不堪' || grade === '馊' ? '难吃' : '成菜';
  let note = '';
  if (grace) note = '神来之笔';
  else if (miracle) note = overTier ? '越阶成菜 —— 千万分之一的手气' : '超常发挥';
  else if (flop) note = '失手了，没到火候';
  if (avgAge >= 3 && !miracle) { outcome = '难吃'; note = '料已腐，吃坏了'; }

  const emo = {};
  for (let i = 0; i < 5; i++) emo[ZHI_BY_WEI[i]] = r4(W[i]);
  const emoMain = ZHI_BY_WEI[argmax(W)];
  const name = `${opts.name || parts.map((p) => p.name).join('')}·${method.name}`;

  return {
    system: 'cook', name, method: method.name, fire: fire.name,
    outcome, note, grade, score: r4(score), pNorm: r4(pNorm),
    miracle, flop,
    wuwei: W.map(r4), harmony: r4(harmony),
    tenderMatch: r4(tenderMatch), fresh: r4(fresh),
    emotion: emo, emoMain,
    flavorMain: WUWEI[argmax(W)],
    season: season.map((s) => s.name),
    ages: ages.slice(),
  };
}

const GRADE_LADDER = ['馊', '不堪', '下品', '中品', '上品', '神品'];
function gradeOf(q) {
  if (q > 0.75) return '上品';
  if (q > 0.50) return '中品';
  if (q > 0.30) return '下品';
  if (q > 0.10) return '不堪';
  return '馊';
}
function downGrade(g) {
  const i = GRADE_LADDER.indexOf(g);
  return i > 0 ? GRADE_LADDER[i - 1] : '馊';
}
function upGrade(g) {
  const i = GRADE_LADDER.indexOf(g);
  return i < GRADE_LADDER.length - 1 ? GRADE_LADDER[i + 1] : '神品';
}

// ── 每料的合候（不合候则药性受损）──
export const HEATS = {
  xuantie: ['wu'], chitong: ['wu'], qingqian: ['wu'],
  xueteng: ['wen_wu'], hanlan: ['wen'], huorongcao: ['wen'],
  yuehuasha: ['wen_wu'], disui: ['wen'], leijimu: ['wu_wen'],
  ronghuojing: ['wu_wen'], yuliuxingtie: ['wu'],
  lingmi: ['wen'], shanjun: ['wen'], qingshu: ['wen'],
  lingshourou: ['wen_wu'], zhuguo: ['wen'], shanjiao: ['wen'],
};

// ── 食材：耐煮性 × 手法 的匹配 ──
export const TENDER_FIT = {
  zhi: ['meat', 'fungus', 'spice'],
  dun: ['grain', 'meat', 'fungus'],
  chao: ['leaf', 'fungus', 'spice'],
  zheng: ['leaf', 'grain', 'fruit', 'fungus'],
  yanzi: ['leaf', 'fruit', 'spice', 'meat'],
};

// ── 调味料（最多两味，能把五味调开）──
export const SEASONING = {
  yan: { id: 'yan', name: '盐', shift: [0, 0, 0, 0, 0.18] },
  tang: { id: 'tang', name: '糖', shift: [0, 0, 0.18, 0, 0] },
  jiang: { id: 'jiang', name: '酱', shift: [0, 0, 0.10, 0, 0.12] },
  cu: { id: 'cu', name: '醋', shift: [0.18, 0, 0, 0, 0] },
  jiao: { id: 'jiao', name: '椒', shift: [0, 0, 0, 0.18, 0] },
};

// ── 新鲜度：食材有「旬」──
export const AGE_NAME = ['新鲜', '过旬', '陈', '腐'];
export function ageShift(age) {
  return [age * 0.10, age * 0.05, -age * 0.08, 0, age * 0.03];
}

export function heatsOf(part) {
  const id = String(part.mat || '').split(/[:|+>]/)[0];
  return HEATS[id] || ['wen', 'wu'];
}

// 手法 → 结算顺序（沿用原有的三个顺序算子）
const ORDER = {
  duanda: 'duan', cuihuo: 'cui', huihuo: 'ni', zhedie: 'duan', baogang: 'duan',
  heyao: 'ni', miwan: 'ni', shuifan: 'ni', huolian: 'duan', fenglu: 'cui',
  zhi: 'duan', dun: 'ni', chao: 'duan', zheng: 'cui', yanzi: 'ni',
};

/**
 * 锻造 / 炼丹：火 + 法 + 料 → 器 / 丹
 * 火有三重作用：阶门（不够就炼不动）、生克（火性冲料性）、传性（好火带宿性）
 */
export function craft(parts, opts = {}, rng = Math.random) {
  const sys = CRAFT[opts.system] || CRAFT.forge;
  const method = sys.methods[opts.method] || Object.values(sys.methods)[0];
  const fire = FIRES[opts.fire || 'chai'];

  if (fire.tier < method.fireTier) {
    // ★ 没有绝对不可能：越阶也有 0.01% 的奇迹；但不是白给
    if (rng() > CONFIG.pFloor) {
      return {
        system: sys.id, systemName: sys.name, craftMethod: method.name,
        name: `废料·${parts.map((p) => p.name).join('')}`,
        outcome: '力有不逮', tier: 0, tierName: '废',
        conflict: 0, yuan: 0, affixes: [], suxing: [],
        fire: fire.name, fireTier: fire.tier,
        note: `${fire.name}（${fire.tier} 阶）举不动「${method.name}」，需 ${method.fireTier} 阶`,
        gain: method.gain, lose: method.lose, goal: sys.goal,
        miracle: false,
      };
    }
  }
  if (sys.id === 'cook') return cook(parts, opts, rng);

  // 火性与料性的生克
  const wsum = sum(parts.map((p) => p.yuan)) || 1;
  const avgW = new Array(5).fill(0);
  for (const p of parts) for (let i = 0; i < 5; i++) avgW[i] += p.wuxing[i] * (p.yuan / wsum);
  const clash = fireClash(fire, norm(avgW));

  const r = deduce(parts, ORDER[method.id] || 'duan', opts.env || 'feng', {
    pos: opts.pos ?? 5,
    phase: opts.phase ?? 0,
    rng,
    affixPool: method.pool.length ? method.pool : null,
    fireScatter: fire.scatter * (1 + clash.value * 0.6),
    fireSuxing: fire.suxing,
    firePassRate: fire.passRate,
    wuxingShift: method.shift || null,
    conflictMul: method.mul ?? 1,
    formMap: FORMS[sys.id] || null,
  });

  return bless({
    ...r,
    system: sys.id, systemName: sys.name,
    craftMethod: method.name, fire: fire.name, fireTier: fire.tier,
    fireClash: clash.label, fireClashValue: r4(clash.value),
    gain: method.gain, lose: method.lose,
    goal: sys.goal,
    affixes: [
      ...(ESSENCE[r.dom] ? [{ ...ESSENCE[r.dom] }] : []),
      ...withSignature(r, method),
    ],
  }, rng, opts.priorFortune || 0);
}

// 法有「招牌」：只要没炸，这个法一定带出它那条性
function withSignature(r, method) {
  const list = r.affixes.slice();
  if (r.outcome === '炸炉' || !method.pool.length) return list;
  const sig = AFFIXES.find((a) => a.id === method.pool[0]);
  if (sig && !list.some((a) => a.id === sig.id)) {
    list.unshift({ id: sig.id, name: sig.name, mech: sig.mech, signature: true });
  }
  return list;
}
