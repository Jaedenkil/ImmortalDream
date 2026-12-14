// 耕种玩法 · 验证版（JS）
// 一年 120 天 = 4 季 × 30 天 = 24 节气 × 5 天 = 12 旬
// 引擎按日走，玩家按旬看。

import { tickDay, makeEntity, capacityOf, conflictOf, toleranceOf, structureOf, stageOf, STAGES, WUXING, CONF } from './philosophy.js';
import { makeRng } from './rules.js';

export const YEAR_DAYS = 120;
export const SEASON_DAYS = 30;
export const JIEQI_DAYS = 5;

export const SEASONS = ['春', '夏', '秋', '冬'];

// 24 节气：每季 6 个，前 5 个属本季五行，末 1 个属土（四季土）
export const JIEQI = (() => {
  const names = [
    ['立春', '雨水', '惊蛰', '春分', '清明', '谷雨'],
    ['立夏', '小满', '芒种', '夏至', '小暑', '大暑'],
    ['立秋', '处暑', '白露', '秋分', '寒露', '霜降'],
    ['立冬', '小雪', '大雪', '冬至', '小寒', '大寒'],
  ];
  const seasonEl = [0, 1, 3, 4]; // 春木 0 / 夏火 1 / 秋金 3 / 冬水 4
  const out = [];
  for (let s = 0; s < 4; s++) {
    for (let k = 0; k < 6; k++) {
      out.push({
        name: names[s][k],
        season: s,
        seasonName: SEASONS[s],
        wx: k === 5 ? 2 : seasonEl[s], // 每季末节气属土
      });
    }
  }
  return out;
})();

/** 第 day 天（1..120）落在哪个节气 */
export function jieqiAt(day) {
  const idx = Math.min(23, Math.floor(((day - 1) % YEAR_DAYS) / JIEQI_DAYS));
  return JIEQI[idx];
}

// ── 作物（五行配比 = 它的"结构"，决定容量与风险）──────────
export const CROPS = [
  { id: 'lingyacai', name: '灵芽菜', wx: [1, 0, 0, 0, 0], drift: 4.2, days: 15, seed: 2, price: 9, note: '保底·教学' },
  { id: 'qingyamai', name: '青芽麦', wx: [1, 0, 0, 0, 0], drift: 1.60, days: 40, seed: 5, price: 26, note: '主粮' },
  { id: 'chenluhua', name: '晨露花', wx: [0.5, 0, 0, 0, 0.5], drift: 1.30, days: 60, seed: 8, price: 44, note: '花·相生(水生木)' },
  { id: 'yunwucha', name: '云雾茶', wx: [0.6, 0, 0, 0, 0.4], drift: 0.90, days: 90, seed: 12, price: 70, note: '茶·相生(水生木)' },
  { id: 'huanhuncao', name: '还魂草', wx: [0.55, 0.45, 0, 0, 0], drift: 0.90, days: 90, seed: 15, price: 80, note: '灵植·相生(木生火)' },
  { id: 'wuxingcao', name: '五行草', wx: [0.2, 0.2, 0.2, 0.2, 0.2], drift: 2.60, days: 100, seed: 30, price: 220, note: '五行俱全·高风险' },
];

export function cropById(id) {
  return CROPS.find((c) => c.id === id) || CROPS[0];
}

// ── 地块 ───────────────────────────────────────────────
export function makePlot(o = {}) {
  return { fertility: o.fertility ?? 1.0, daysUsed: 0, rested: 0 };
}

const FERT_DRAIN = 0.0022; // 每天消耗（× drift）
const FERT_REST = 0.008;   // 休耕每天恢复

/** 节气系数：节气五行 生 作物五行 → 加成；克 → 减成 */
export function seasonMul(jq, cropWx) {
  const ci = cropWx.indexOf(Math.max(...cropWx));
  const q = jq.wx;
  let mul = 1;
  const SHENG = [1, 2, 3, 4, 0]; // 生我者
  const KE = [2, 3, 4, 0, 1];    // 克我者
  if (SHENG[ci] === q) mul = 1.35;
  else if (ci === q) mul = 1.20;
  else if (KE[ci] === q) mul = 0.70;
  else mul = 1.00;
  return mul;
}

// ── 单株模拟 ───────────────────────────────────────────
/**
 * @returns {object} {alive, days, yuan, stage, dead, jiji, mohe, fertEnd, lost}
 */
export function simulateCrop(crop, opts = {}) {
  const rng = opts.rng || makeRng(1);
  const plot = opts.plot || makePlot();
  const startDay = opts.startDay ?? 1;
  const maxDays = opts.maxDays ?? crop.days;
  const e = makeEntity({ name: crop.name, wx: crop.wx, drift: crop.drift, yuan: 0 });

  let days = 0;
  for (let i = 0; i < maxDays; i++) {
    if (!e.alive) break;
    const day = ((startDay + i - 1) % YEAR_DAYS) + 1;
    const jq = jieqiAt(day);
    const sm = seasonMul(jq, e.wx);
    const r = tickDay(e, { fertility: plot.fertility, seasonMul: sm, rng, rash: !!opts.rash, jqEl: jq.wx });
    plot.fertility = Math.max(0.1, plot.fertility - FERT_DRAIN * crop.drift);
    days++;
    if (r.mature) break;
  }
  const st = stageOf(e);
  return {
    name: crop.name,
    alive: e.alive,
    dead: e.dead,
    days,
    yuan: Math.round(e.yuan * 100) / 100,
    cap: Math.round(capacityOf(crop.wx) * 100) / 100,
    stage: st.name,
    stageIdx: st.idx,
    ratio: Math.round(st.ratio * 1000) / 1000,
    jiji: e.jiji,
    mohe: Math.round(e.mohe * 1000) / 1000,
    clashes: e.clashes,
    lost: Math.round(e.lost * 100) / 100,
    fertEnd: Math.round(plot.fertility * 1000) / 1000,
    mature: e.alive && st.ratio >= 0.99,
  };
}

// ── 批量：崩坏率 / 成熟率 ──────────────────────────────
export function sampleCrop(crop, n = 1000, opts = {}) {
  let dead = 0, mature = 0, jiji = 0, daysSum = 0, yuanSum = 0, clashSum = 0;
  const t0 = Date.now();
  for (let i = 0; i < n; i++) {
    const r = simulateCrop(crop, { ...opts, rng: makeRng(i + 1), plot: makePlot(opts.plotOpt) });
    if (!r.alive) dead++;
    if (r.mature) mature++;
    if (r.jiji) jiji++;
    daysSum += r.days;
    yuanSum += r.yuan;
    clashSum += r.clashes;
  }
  return {
    crop: crop.name,
    n,
    deadRate: dead / n,
    matureRate: mature / n,
    jijiRate: jiji / n,
    avgDays: daysSum / n,
    avgYuan: yuanSum / n,
    avgClashes: clashSum / n,
    ms: Date.now() - t0,
  };
}

// ── 结构对照表（静态）─────────────────────────────────
export function structureTable(structs) {
  const rows = [];
  for (const [name, wx] of Object.entries(structs)) {
    const s = wx.reduce((a, b) => a + b, 0) || 1;
    const n = wx.map((v) => v / s);
    const st = structureOf(n);
    rows.push({
      name,
      sheng: st.sheng,
      ke: st.ke,
      cap: Math.round(capacityOf(n)),
      capMul: Math.round((capacityOf(n) / CONF.capBase) * 100) / 100,
      conflict: Math.round(conflictOf(n) * 1000) / 1000,
      tol0: Math.round(toleranceOf(n, 0) * 1000) / 1000,
      tol1: Math.round(toleranceOf(n, 1) * 1000) / 1000,
    });
  }
  return rows;
}

// ── 成长曲线 ───────────────────────────────────────────
export function growthCurve(wx, days = 60, drift = 1) {
  const e = makeEntity({ name: '曲线', wx, drift });
  const out = [];
  for (let i = 0; i < days; i++) {
    if (!e.alive) {
      out.push({ day: i + 1, yuan: 0, alive: false, jiji: false, stage: '死' });
      continue;
    }
    tickDay(e, { fertility: 1, seasonMul: 1, rng: makeRng(i + 7) });
    const st = stageOf(e);
    out.push({
      day: i + 1,
      yuan: Math.round(e.yuan * 10) / 10,
      alive: e.alive,
      jiji: e.jiji,
      mohe: Math.round(e.mohe * 100) / 100,
      stage: st.name,
    });
  }
  return out;
}

// ── 一年农事：能种几茬 ──────────────────────────────────
export function yearPlan(crop, opts = {}) {
  const plot = makePlot(opts.plotOpt);
  let day = 1, rounds = 0, revenue = 0, spent = 0, dead = 0, mature = 0;
  const log = [];
  while (day <= YEAR_DAYS) {
    const left = YEAR_DAYS - day + 1;
    if (left < crop.days * 0.6) break;
    const r = simulateCrop(crop, { startDay: day, plot, rng: makeRng(day * 13 + 1), maxDays: Math.min(crop.days, left) });
    spent += crop.seed;
    if (r.mature) { revenue += crop.price; mature++; }
    if (!r.alive) dead++;
    log.push({ start: day, end: day + r.days - 1, stage: r.stage, mature: r.mature, yuan: r.yuan, day: r.days });
    day += Math.max(1, r.days);
    rounds++;
    // 收完休耕
    const rest = Math.min(YEAR_DAYS - day + 1, 5);
    for (let k = 0; k < rest; k++) plot.fertility = Math.min(1, plot.fertility + FERT_REST);
    day += rest;
  }
  return { crop: crop.name, mature, rounds, revenue, spent, profit: revenue - spent, dead, fertEnd: Math.round(plot.fertility * 1000) / 1000, log };
}

export { WUXING, CONF, STAGES };
