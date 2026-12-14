// 底层哲学引擎 · 验证版（JS）
//
// 设计来自《象数推演引擎-设计总纲》第十七章：
//   元 = 体量兼血条；容量由五行结构算出；相生 = 纠偏 + 增殖；
//   相克 = 高容量 + 窄容错；既济 = 磨合到位；未济 = 概率且由行为驱动。
//
// ★ 本文件里所有数字都是【待标定参数】，不是设计结论。
//   验证的是"环存不存在"，不是"数准不准"。

import { WUXING, SHENG_PAIRS, KE_PAIRS } from './rules.js';

// ── 待标定参数（集中在这里，方便一次改全）──────────────
export const CONF = {
  capBase: 60,       // 容量基数：一个"纯单行"作物的天花板
  shengCap: 0.18,    // 每条相生边带来的容量加成
  keCap: 0.45,       // 每条相克边带来的容量加成（更高）
  tolBase: 0.22,     // 基础容错
  tolKePenalty: 0.55,// 每多一条相克边，容错打折
  tolMoheGain: 1.8,  // 磨合到满时容错放大倍数
  flowRate: 0.05,    // 相生传导速率
  growGain: 0.9,     // 传导一次带来的元增殖
  bufferCost: 2.2,   // 失衡时每单位超额扣多少元
  moheStep: 0.008,   // 每稳一天累积多少磨合
  moheFlow: 0.5,     // 传导量折算成磨合的倍率（互生 → 既济）
  weijiP: 0.0025,    // 既济后每天"未济"的基础概率
  weijiRash: 0.02,   // 乱搞（催长）额外增加的未济概率
  jieqiInject: 0.016,// 节气每天向本季五行注入多少（扰动源）
};

// ── 结构：从五行配比读出"有几条相生边、相克边" ──────────
export function structureOf(wx) {
  const eps = 1e-9;
  let sheng = 0, ke = 0;
  for (const [i, j] of SHENG_PAIRS) if (wx[i] > eps && wx[j] > eps) sheng++;
  for (const [i, j] of KE_PAIRS) if (wx[i] > eps && wx[j] > eps) ke++;
  return { sheng, ke };
}

/** 容量：单行 = capBase；相生扩容；相克扩容更多 */
export function capacityOf(wx) {
  const { sheng, ke } = structureOf(wx);
  return CONF.capBase * (1 + CONF.shengCap * sheng + CONF.keCap * ke);
}

/**
 * 冲突量：只算「相克对」里**偏离均衡**的部分。
 * 均衡时（五行俱全各 0.2）冲突为 0；一行独大才冲突。
 * 单行、纯相生都不产生冲突。
 */
export function conflictOf(wx) {
  let c = 0;
  for (const [i, j] of KE_PAIRS) {
    const s = wx[i] + wx[j];
    if (s <= 1e-9) continue;
    c += (Math.abs(wx[i] - wx[j]) / s) * Math.min(wx[i], wx[j]) * 2;
  }
  return c;
}

/** 容错：相克边越多 → 越窄；磨合越满 → 越宽 */
export function toleranceOf(wx, mohe = 0) {
  const { ke } = structureOf(wx);
  const narrow = 1 / (1 + ke * CONF.tolKePenalty);
  return CONF.tolBase * narrow * (1 + CONF.tolMoheGain * mohe);
}

// ── 实体 ───────────────────────────────────────────────
export function makeEntity(o = {}) {
  const wx = (o.wx || [0.2, 0.2, 0.2, 0.2, 0.2]).slice();
  const s = wx.reduce((a, b) => a + b, 0) || 1;
  const nw = wx.map((v) => v / s);
  return {
    name: o.name || '无名',
    wx: nw.slice(),
    baseWx: nw.slice(), // 本命结构：容量与容错基数由它决定，不随每日扰动变化
    yuan: o.yuan ?? 0,
    drift: o.drift ?? 1,
    day: 0,
    mohe: 0,
    jiji: false,
    alive: true,
    dead: '',
    stage: 0,
    hist: [],
    // 统计
    clashes: 0,
    lost: 0,
  };
}

/** 归一化 */
function norm(v) {
  const s = v.reduce((a, b) => a + b, 0) || 1;
  for (let i = 0; i < v.length; i++) v[i] /= s;
  return v;
}

// ── 一天 ───────────────────────────────────────────────
/**
 * @param {object} e 实体
 * @param {object} env { fertility 地力, seasonMul 节气系数, rng, rash 是否催长 }
 * @returns {object} 当日摘要
 */
export function tickDay(e, env = {}) {
  if (!e.alive) return { ok: false };
  const rng = env.rng || Math.random;
  const fert = env.fertility ?? 1;
  const season = env.seasonMul ?? 1;

  // ① 节气注入（扰动源：环境只往本季那一行偏压）
  if (env.jqEl != null) {
    e.wx[env.jqEl] += CONF.jieqiInject * season;
    norm(e.wx);
  }

  // ② 相生传导：纠偏 + 增殖（不耗元，反而涨元）
  let flowSum = 0;
  for (const [i, j] of SHENG_PAIRS) {
    const d = e.wx[i] - e.wx[j];
    if (d > 0) {
      const f = CONF.flowRate * d * e.wx[i];
      e.wx[i] -= f;
      e.wx[j] += f;
      flowSum += f;
    }
  }
  e.yuan += flowSum * CONF.growGain * e.drift;

  // ③ 外部输入（地力 × 节气）
  e.yuan += e.drift * fert * season;

  // ④ 失衡 → 扣元扛（血条机制）
  const cf = conflictOf(e.wx);
  const tol = toleranceOf(e.baseWx, e.mohe);
  let damaged = 0;
  if (cf > tol) {
    damaged = (cf - tol) * CONF.bufferCost;
    e.yuan -= damaged;
    e.clashes++;
    e.lost += damaged;
    if (e.yuan <= 0) {
      e.yuan = 0;
      e.alive = false;
      e.dead = '道基毁';
      return { ok: true, dead: true, damaged, cf, tol };
    }
  }

  // ⑤ 磨合：稳一天加一点；**互生传导也会加**（这就是「熬成既济」的机制）
  e.mohe = Math.min(1, Math.max(0, e.mohe + CONF.moheStep + flowSum * CONF.moheFlow));

  if (!e.jiji && e.mohe >= 1) e.jiji = true;
  if (e.jiji) {
    const p = CONF.weijiP + (env.rash ? CONF.weijiRash : 0);
    if (rng() < p) {
      e.jiji = false;
      e.mohe = 0;
    }
  }

  // ⑥ 容量封顶
  const cap = capacityOf(e.baseWx) * (e.jiji ? 1.2 : 1);
  if (e.yuan > cap) e.yuan = cap;

  e.day++;
  return { ok: true, damaged, cf, tol, cap, mature: e.yuan >= cap };
}

// ── 生长阶段（元的配置表，不是第 11 层）──────────────────
export const STAGES = [
  { name: '种子', at: 0 },
  { name: '幼苗', at: 0.15 },
  { name: '成株', at: 0.40 },
  { name: '开花', at: 0.68 },
  { name: '结果', at: 0.86 },
  { name: '成熟', at: 0.99 },
];

export function stageOf(e) {
  const cap = capacityOf(e.baseWx) * (e.jiji ? 1.2 : 1);
  const r = cap > 0 ? e.yuan / cap : 0;
  let idx = 0;
  for (let i = 0; i < STAGES.length; i++) if (r >= STAGES[i].at) idx = i;
  return { idx, name: STAGES[idx].name, ratio: r };
}

// ── 结构预设（用五行配比表示"搭了什么架子"）──────────────
// 注意：五行里每一对都有生克关系，不存在"无关"的一对。
export const STRUCTS = {
  单行_木: [1, 0, 0, 0, 0],
  相生_木火: [0.5, 0.5, 0, 0, 0],
  相生_木火土: [0.34, 0.33, 0.33, 0, 0],
  相克_火金: [0, 0.5, 0, 0.5, 0],
  相克_水火: [0, 0.5, 0, 0, 0.5],
  五行俱全: [0.2, 0.2, 0.2, 0.2, 0.2],
};

export { WUXING };
