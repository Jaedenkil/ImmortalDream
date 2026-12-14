// 精炼 · 融合 · 递归
//
// 核心修正：材料不是常量表，是【实体】。
// 自然材料、精炼过的锭、融合出来的合金、乃至炼出来的成品 —— 都是同一种东西：
// 一副十层 + 一份宿性。所以任何一个都能当成材料继续用。
//
// 三类算子：
//   refine(e)          精炼：一元，去杂显性（材料 → 材料）
//   fuse([a,b])        融合：二元，两料合一（材料 → 新材料）
//   deduce([...])      炼制：多元，出成品（材料 → 成品）   ← 在 engine.js
//
// 递归的硬约束：代数上限 + 每代损耗。否则就是数值无限叠，退化成堆料。

import { K, WUXING, LIUQI, QIQING, BAGUA, SIXIANG, STATE_NAME, STATE_YANG, FORM_REACT, PREP, AUX, GAN, GONG_BY } from './rules.js';
import { MATERIALS, GRADES, materialVector, deriveLayers } from './materials.js';

const sum = (a) => a.reduce((x, y) => x + y, 0);
const norm = (v) => { const s = sum(v); return s > 1e-9 ? v.map((x) => x / s) : v.slice(); };
const clamp01 = (x) => Math.max(0, Math.min(1, x));
const argmax = (v) => { let m = 0; for (let i = 1; i < v.length; i++) if (v[i] > v[m]) m = i; return m; };
const r4 = (x) => Math.round(x * 10000) / 10000;

export const MAX_GEN = 4;          // 最多几代（超过就退化）
export const REFINE_LOSS = 0.93;   // 每道精炼的元气损耗
export const FUSE_LOSS = 0.95;     // 每次融合的元气损耗
export const REFINE_SHARPEN = 0.35;

/** 自然材料 → 实体 */
export function makeEntity(matId, grade = 'fan', rng = Math.random) {
  const p = materialVector({ mat: matId, grade }, rng);
  const state = MATERIALS[matId].state;
  return {
    id: `${matId}:${grade}`,
    name: p.name,
    base: p.name,
    tag: GRADES[grade].name,        // 凡/精/异
    gen: 0,
    state,
    react: FORM_REACT[state],
    subdue: 0,
    kind: MATERIALS[matId].kind || 'mineral',
    tender: MATERIALS[matId].tender || null,
    yuan: p.yuan,
    wuxing: p.wuxing.slice(),
    liuqi: p.liuqi.slice(),
    qiqing: p.qiqing.slice(),
    cai: p.cai.slice(),
    yangP: p.yangP.slice(),
    suxing: [p.suxing],
    weird: p.weird,
    origin: 'natural',
    history: [],
  };
}

const SUFFIX = { crystal: '晶', solid: '块', powder: '末', liquid: '液', gas: '气' };

/**
 * 炮制：改「形」以改「用」，从而改四象
 * 同一样东西，研成粉、熔成液、凝成晶、升成气 —— 参与炼制时是四种不同的东西
 */
export function prepare(e, methodId, opts = {}, rng = Math.random) {
  const m = PREP[methodId];
  if (!m) throw new Error(`未知炮制手法: ${methodId}`);
  if (!m.from.includes(e.state)) {
    throw new Error(`「${m.name}」不收${STATE_NAME[e.state]}态，需先成${m.from.map((s) => STATE_NAME[s]).join('/')}态`);
  }
  const aux = m.aux ? AUX[opts.aux || 'jiu'] : null;
  const to = m.to === 'same' ? e.state : m.to;

  // 五行：锐化 → 手法偏移 → 辅料引入
  let w = norm(e.wuxing.map((x) => Math.pow(x + 1e-9, m.sharpen)));
  if (m.shift) w = w.map((x, i) => Math.max(0, x + m.shift[i]));
  if (aux) w = w.map((x, i) => (i === aux.element ? x + aux.amt : x));
  w = norm(w);

  // 六气：有些手法会散掉杂气，升则会带起清气
  let lq = norm(e.liuqi.map((x) => Math.pow(x + 1e-9, m.liuqiMul === 1 ? 1 : 1) * m.liuqiMul));

  // 元气：炮制必有损耗，升法最狠
  const yuan = clamp01(e.yuan * m.yuanMul);

  // 「伏」不改形，但压烈性 —— 这是消冲突最有效的一步
  const subdue = Math.min(0.80, (e.subdue || 0) + (m.subdue || 0));

  return {
    ...e,
    id: `${e.id}|${methodId}${aux ? ':' + aux.id : ''}`,
    name: to === e.state
      ? `${e.name}·${m.name}`
      : `${e.base}${SUFFIX[to]}`,
    tag: m.name,
    state: to,
    react: FORM_REACT[to],
    subdue,
    yuan,
    wuxing: w,
    liuqi: lq,
    history: [...e.history, `${m.name}${aux ? '(' + aux.name + ')' : ''}`],
    lastPrep: m.name + (aux ? '·' + aux.name : ''),
  };
}

/** 实体 → 推演用的 part（补齐 layers） */
export function asPart(e) {
  const layers = deriveLayers(e.wuxing, e.state, e.cai, e.yangP);
  return {
    mat: e.id, name: e.name, gradeName: e.tag || '',
    yuan: e.yuan, wuxing: e.wuxing, liuqi: e.liuqi, qiqing: e.qiqing,
    cai: e.cai, yangP: e.yangP, layers,
    suxing: e.suxing[0],
    suxingList: e.suxing,
    weird: e.weird, gen: e.gen,
    qizhi: Object.values(layers.bagua), home: layers.gong,
    state: e.state,
    react: e.react ?? FORM_REACT[e.state] ?? 1,
    subdue: e.subdue || 0,
    base: e.base || e.name,
    formName: STATE_NAME[e.state],
    kind: e.kind || 'mineral',
    tender: e.tender || null,
  };
}

/**
 * 精炼：去杂、显性
 *  - 五行往主性锐化（去掉杂气）
 *  - 六气减半（杂气散了）
 *  - 元气有小损耗，但浓度上升
 *  - 代数 +1，超过上限则退化
 */
export function refine(e, rng = Math.random) {
  if (e.gen >= MAX_GEN) throw new Error(`已到第 ${MAX_GEN} 代，再炼只会散气`);
  const sharpen = 1 + REFINE_SHARPEN;
  const w = norm(e.wuxing.map((x) => Math.pow(x + 1e-9, sharpen)));
  const lq = norm(e.liuqi.map((x) => Math.pow(x + 1e-9, sharpen)));

  // 太杂的料精炼会失败：主性不到三成，说明杂质压不住
  const dom = argmax(w);
  const failed = w[dom] < 0.30 && rng() < 0.5;

  const yuan = clamp01(e.yuan * REFINE_LOSS);
  const out = {
    id: `${e.id}>refine${e.gen + 1}`,
    name: failed ? `废·${e.name}` : `${e.name}锭`,
    base: failed ? e.name : `${e.base}锭`,
    tag: failed ? '废' : '精',
    gen: e.gen + 1,
    state: e.state,
    react: (e.react ?? 1) * 0.95,
    subdue: e.subdue || 0,
    yuan: failed ? yuan * 0.3 : yuan,
    wuxing: failed ? norm(e.wuxing.map(() => 1)) : w,
    liuqi: failed ? norm(e.liuqi.map(() => 1)) : lq,
    qiqing: e.qiqing.slice(),
    cai: [e.cai[0] * 0.9, e.cai[1] * 0.9, e.cai[2] + 0.2 * e.cai[2] + 0.1],
    yangP: [e.yangP[0], e.yangP[1], clamp01(e.yangP[2] + 0.12)],  // 人功加了一分
    suxing: failed ? [] : e.suxing.slice(),
    weird: 0,
    origin: 'refined',
    failed,
    history: [...e.history, `精炼 ${e.name}`],
  };
  out.cai = norm(out.cai);
  return out;
}

/**
 * 融合：两料合一
 *  - 五行按元气加权
 *  - 两者相生 → 稳；相克 → 有失败风险，失败则分层
 *  - 宿性合并（这是"新材料"的价值：可能同时带两条宿性）
 *  - 物态：有一方是液体且火气够，则为液体
 */
export function fuse(a, b, rng = Math.random) {
  const gen = Math.max(a.gen, b.gen) + 1;
  if (gen > MAX_GEN) throw new Error(`已到第 ${MAX_GEN} 代，再合只会散气`);

  const wa = a.yuan / (a.yuan + b.yuan);
  const wuxing = norm(a.wuxing.map((x, i) => x * wa + b.wuxing[i] * (1 - wa)));
  const liuqi = norm(a.liuqi.map((x, i) => x * wa + b.liuqi[i] * (1 - wa)));
  const qiqing = norm(a.qiqing.map((x, i) => x * wa + b.qiqing[i] * (1 - wa)));
  const cai = norm(a.cai.map((x, i) => x * wa + b.cai[i] * (1 - wa)));
  const yangP = a.yangP.map((x, i) => x * wa + b.yangP[i] * (1 - wa));

  // 两者的生克：看各自主性
  const da = argmax(a.wuxing);
  const db = argmax(b.wuxing);
  const rel = K[da][db]; // +1 生 / -1 克 / 0 无关
  const relName = rel > 0 ? `${WUXING[da]}生${WUXING[db]}` : rel < 0 ? `${WUXING[da]}克${WUXING[db]}` : '无生克';

  // ★ 融合的规矩必须可学，不能靠随机砸失败：
  //   相生 → 双宿性俱全，元气不受损
  //   无关 → 双宿性俱全，元气略损
  //   相克 → 只留主导那一方的宿性，元气大损，成「驳」
  const penalty = rel > 0 ? 1.0 : rel < 0 ? 0.70 : 0.92;
  const keptSuxing = rel < 0
    ? (a.yuan >= b.yuan ? a.suxing.slice(0, 1) : b.suxing.slice(0, 1))
    : [...new Set([...a.suxing, ...b.suxing])];

  // 物态：有一方是液体且火气足 → 仍为液
  const fireHot = wuxing[1] >= 0.25;
  const state = (a.state === 'liquid' || b.state === 'liquid') && fireHot ? 'liquid' : 'solid';

  const prefix = (s) => [...s][0] || '';
  const suffix = rel < 0 ? '驳' : '';

  return {
    id: `${a.id}+${b.id}`,
    name: `${prefix(a.name)}${prefix(b.name)}${suffix}${STATE_NAME[state]}`,
    base: `${prefix(a.base || a.name)}${prefix(b.base || b.name)}${suffix}`,
    tag: rel < 0 ? '驳' : '合',
    gen,
    state,
    react: FORM_REACT[state],
    subdue: Math.min(0.8, Math.max(a.subdue || 0, b.subdue || 0)),
    yuan: clamp01((a.yuan + b.yuan) / 2 * FUSE_LOSS * penalty * (0.95 + rng() * 0.1)),
    wuxing,
    liuqi, qiqing, cai, yangP,
    suxing: keptSuxing,
    weird: Math.max(a.weird, b.weird),
    origin: 'fused',
    relation: relName,
    history: [...a.history, ...b.history, `融合 ${a.name}+${b.name}`],
  };
}

/** 实体的十层快照 */
export function snapshot(e) {
  const P = asPart(e);
  const L = P.layers;
  return {
    name: e.name,
    元: r4(e.yuan),
    阴阳: [r4(L.yinyang[0]), r4(L.yinyang[1])],
    三才: e.cai.map(r4),
    四象: L.sixiangMain,
    五行: WUXING.map((w, i) => `${w}${r4(L.wuxing[i])}`).join(' '),
    六气: LIUQI.map((w, i) => `${w}${r4(e.liuqi[i])}`).join(' '),
    七情: QIQING.map((w, i) => `${w}${r4(e.qiqing[i])}`).join(' '),
    八卦: L.baguaMain,
    九宫: L.gong,
    天干: L.gan,
    宿性: e.suxing,
    代数: e.gen,
    物态: STATE_NAME[e.state],
  };
}
