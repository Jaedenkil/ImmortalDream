// 推演内核 v2
// 纯函数、无外部依赖、node 与浏览器共用。
//
// 这里有【两套关系系统】互相正交：
//   五行生克  —— 决定「能不能合」，合出来是什么效果
//   八卦气质  —— 决定「合出来什么手感」，对冲则裂、同气则纯
// 再加【世界位置】【六气环境】【材料的宿性】，最后过一层【天意】。

import { CONFIG, K, WUXING, BAGUA, BAGUA_PAIRS, SIXIANG, LIUQI, QIQING, METHODS, ENVIRONMENTS, POSITIONS, positionElement, TIERS, AFFIXES, SUXING, FORM_BY_DOM, relLabel } from './rules.js';
import { materialVector, deriveLayers, toSlots, MATERIALS } from './materials.js';
import { asPart } from './refine.js';

// 入参三种形态都吃：材料 id 字符串 / {mat,grade} 选择器 / 实体（自然料·精炼料·融合料·成品）
function toPart(s, rng) {
  if (typeof s === 'string') return materialVector({ mat: s }, rng);
  if (s.layers && s.suxingList) return s;       // 已经是 part
  if (s.mat && !s.layers) return materialVector(s, rng);
  return asPart(s);                              // 实体
}

const sum = (a) => a.reduce((x, y) => x + y, 0);
const norm = (v) => { const s = sum(v); return s > 1e-9 ? v.map((x) => x / s) : v.slice(); };
const argmax = (v) => { let m = 0; for (let i = 1; i < v.length; i++) if (v[i] > v[m]) m = i; return m; };
const round = (x) => Math.round(x * 10000) / 10000;
const clamp = (x, lo, hi) => Math.max(lo, Math.min(hi, x));

export function shannon(v) {
  const p = norm(v.filter((x) => x > 0));
  if (p.length <= 1) return 0;
  let h = 0;
  for (const x of p) h -= x * Math.log(x);
  return h / Math.log(5);
}

// ── 一、五行关系 ─────────────────────────────────────
// co = acc[i]*next[j] + next[i]*acc[j]
//   生：两边都算，因为「木生火」无论木在旧料还是新料都成立
//   克：两边都算，因为只要同炉就会碰撞，方向只决定谁被压
function crossWuxing(acc, next, cfg, weightFn) {
  let sheng = 0;
  let ke = 0;
  const pairs = [];
  for (let i = 0; i < 5; i++) {
    if (acc[i] < 1e-12 && next[i] < 1e-12) continue;
    for (let j = 0; j < 5; j++) {
      const k = K[i][j];
      if (!k) continue;
      const w = weightFn ? weightFn(i, j) : 1;
      const co = (acc[i] * next[j] + next[i] * acc[j]) * cfg.relationStrength * w;
      if (co < 1e-12) continue;
      if (k > 0) sheng += co; else ke += co;
      if (co >= cfg.pairTraceMin) pairs.push({ i, j, value: co, sign: k, label: relLabel(i, j) });
    }
  }
  pairs.sort((a, b) => b.value - a.value);
  return { sheng, ke, pairs };
}

function applyWuxing(v, rel, cfg) {
  const out = v.slice();
  for (const p of rel.pairs) {
    if (p.sign > 0) out[p.j] += cfg.shengGain * p.value;
    else out[p.j] -= cfg.keSuppress * p.value;
  }
  for (let i = 0; i < 5; i++) if (out[i] < 0) out[i] = 0;
  return out;
}

// ── 二、八卦关系（第 8 层：三才各分阴阳，2³）──────────
// 八卦是分布（和为 1），所以用「错卦对冲」看裂不裂：
//   乾↔坤、兑↔艮、离↔坎、震↔巽
function crossQizhi(accQ, nextQ, cfg) {
  let clash = 0;
  let pure = 0;
  const pairs = [];
  for (const [a, b] of BAGUA_PAIRS) {
    const co = (accQ[a] * nextQ[b] + accQ[b] * nextQ[a]) * cfg.qizhiWeight;
    if (co > 1e-12) {
      clash += co;
      if (co >= 0.02) pairs.push({ label: `${BAGUA[a]}↔${BAGUA[b]}`, value: Math.round(co * 10000) / 10000 });
    }
  }
  for (let i = 0; i < 8; i++) pure += accQ[i] * nextQ[i];
  pairs.sort((a, b) => b.value - a.value);
  return { clash, pure, pairs };
}

// ── 主推演 ───────────────────────────────────────────
/**
 * @param {Array<{mat:string,grade?:string}>} sel
 * @param {string} methodId 手法
 * @param {string} envId    六气环境
 * @param {object} opts     { pos:1~9 世界位置, phase:0~8 飞星偏移, rng }
 * @param {object} cfg
 */
export function deduce(sel, methodId, envId, opts = {}, cfg = CONFIG) {
  const { pos = 5, phase = 0, rng = Math.random, affixPool = null, fireScatter = 1, fireSuxing = null, firePassRate = 0, wuxingShift = null, conflictMul = 1, formMap = null } = opts;
  const method = METHODS[methodId];
  const env = ENVIRONMENTS[envId];
  if (!method) throw new Error(`未知手法: ${methodId}`);
  if (!env) throw new Error(`未知环境: ${envId}`);
  if (!Array.isArray(sel) || sel.length === 0) throw new Error('至少一味材料');
  if (sel.length > 5) throw new Error('最多五味材料');

  const parts = sel.map((s) => toPart(s, rng));
  const order = method.order(parts);

  let acc = parts[order[0]].wuxing.slice();
  let accQ = Object.values(parts[order[0]].layers.bagua);
  let conflict = 0;
  let shengTotal = 0;
  let purity = 0;
  let prevReact = parts[order[0]].react ?? 1;
  let prevSubdue = parts[order[0]].subdue ?? 0;
  const pairTally = new Map();
  const steps = [{
    step: 0, mat: parts[order[0]].name, grade: parts[order[0]].gradeName,
    sheng: 0, ke: 0, clash: 0, pure: 0, pairs: [], acc: acc.slice(),
  }];

  for (let s = 1; s < order.length; s++) {
    const p = parts[order[s]];
    const rel = crossWuxing(acc, p.wuxing, cfg, method.weight);
    const nextQ = Object.values(p.layers.bagua);
    const qrel = crossQizhi(accQ, nextQ, cfg);

    // 形态决定「能不能合」：粉最易相合，晶最难，气几乎抓不住
    const react = ((prevReact + (p.react ?? 1)) / 2);
    // 「伏」压的是烈性（克），不压药力（生）—— 这才是伏火
    const calm = 1 - ((prevSubdue + (p.subdue ?? 0)) / 2) * 0.85;
    conflict += rel.ke * react * calm + qrel.clash * cfg.qizhiClash * calm;
    shengTotal += rel.sheng * react;
    purity += qrel.pure * cfg.qizhiPure;
    prevReact = react;
    prevSubdue = (p.subdue ?? 0);

    for (const q of rel.pairs) {
      const cur = pairTally.get(q.label) || { label: q.label, sign: q.sign, value: 0 };
      cur.value += q.value;
      pairTally.set(q.label, cur);
    }

    acc = norm(applyWuxing(acc.map((x, i) => x * cfg.blend + p.wuxing[i] * (1 - cfg.blend)), rel, cfg));
    accQ = norm(accQ.map((x, i) => x * cfg.blend + nextQ[i] * (1 - cfg.blend)));

    steps.push({
      step: s, mat: p.name, grade: p.gradeName,
      sheng: round(rel.sheng), ke: round(rel.ke),
      clash: round(qrel.clash), pure: round(qrel.pure),
      pairs: rel.pairs.map((q) => ({ label: q.label, value: round(q.value) })),
      qpairs: qrel.pairs.map((q) => ({ label: q.label, value: round(q.value) })),
      acc: acc.slice(),
    });
  }

  // ── 环境（六气）──
  if (sum(env.bias) > 0) acc = norm(acc.map((x, i) => x + env.bias[i]));
  // 手法偏移：不同的法往不同的五行上使劲（炙入辛、炖入甘……）
  if (wuxingShift) acc = norm(acc.map((x, i) => Math.max(0, x + wuxingShift[i])));
  conflict *= env.conflictScale ?? 1;
  conflict *= fireScatter ?? 1;      // 好火散气少
  conflict *= conflictMul ?? 1;      // 手法本身的倾向（如急冷易裂）
  tallyElement(acc, env.element, cfg.envWeight, cfg, pairTally);

  // ── 世界位置（九宫 + 飞星）──
  const localEl = positionElement(pos, phase);
  tallyElement(acc, localEl, cfg.posWeight, cfg, pairTally);
  const homeHits = parts.filter((p) => p.home === pos).length;

  // ── 十层：产物诞生时，每一层都要算 ──
  const wsum = sum(parts.map((p) => p.yuan)) || 1;
  const avgArr = (fn, n) => {
    const out = new Array(n).fill(0);
    for (const p of parts) { const v = fn(p); const w = p.yuan / wsum; for (let i = 0; i < n; i++) out[i] += v[i] * w; }
    return out;
  };
  const caiOut = avgArr((p) => p.cai, 3);
  const liuqiOut = avgArr((p) => p.liuqi, 6);
  const qiqingOut = avgArr((p) => p.qiqing, 7);
  const yangPOut = avgArr((p) => p.yangP, 3);
  const mainPart = parts.slice().sort((a, b) => b.yuan - a.yuan)[0];
  const prodLayers = deriveLayers(acc, mainPart.state || 'solid', caiOut, yangPOut);

  // 只有最强的几条关系会留下「性」
  const sortedPairs = [...pairTally.values()].sort((a, b) => b.value - a.value);
  const cut = sortedPairs.length ? sortedPairs[0].value * cfg.pairRatio : 0;
  const kept = sortedPairs.filter((p) => p.value >= cut).slice(0, cfg.pairKeep);
  const shengSet = new Set();
  const keSet = new Set();
  for (const p of kept) { if (p.sign > 0) shengSet.add(p.label); else keSet.add(p.label); }

  // ── 判段 ──
  const tol = env.tolerance || 0;
  const mutateT = cfg.mutateThreshold + tol;
  const failT = cfg.failThreshold + tol;

  let outcome = '成器';
  if (conflict >= failT) outcome = '炸炉';
  else if (conflict >= mutateT) outcome = '变异';

  // ── 元气 ──
  const baseYuan = parts.reduce((s, p) => s + p.yuan, 0) / parts.length;
  const homeBonus = homeHits * 0.05;
  let yuan = outcome === '炸炉' ? 0
    : clamp(baseYuan + shengTotal * 0.10 + purity - conflict * 0.16 + homeBonus, 0.05, 1);

  let tier = 0;
  if (outcome !== '炸炉') for (const t of TIERS) if (yuan >= t.min) tier = t.tier;

  // ── 词条：关系词条 + 材料宿性 ──
  const entropy = shannon(acc);
  const f = {
    dom: WUXING[argmax(acc)], entropy, conflict, yuan,
    sheng: shengSet, ke: keSet, outcome, mutateT, failT,
  };
  const affixesAll = outcome === '炸炉' ? [] : AFFIXES.filter((a) => a.test(f));
  // 手法决定「这一炉能出什么」——词条池之外的一概不出
  const affixes = affixPool && affixPool.length ? affixesAll.filter((a) => affixPool.includes(a.id)) : affixesAll;

  // 宿性：主材必出，其余按元气占比概率出
  const byYuan = parts.slice().sort((a, b) => b.yuan - a.yuan);
  const totalYuan = sum(parts.map((p) => p.yuan));
  const suxingHits = [];
  for (let i = 0; i < byYuan.length; i++) {
    const p = byYuan[i];
    const share = p.yuan / totalYuan;
    if (i === 0 || rng() < share * 0.85) {
      for (const sxId of (p.suxingList || [p.suxing])) {
        const sx = SUXING[sxId];
        if (sx && !suxingHits.some((x) => x.id === sx.id)) suxingHits.push({ ...sx, from: p.name });
      }
    }
  }

  // 火的宿性：火阶越高越容易把自己的性传进产物
  if (fireSuxing && outcome !== '炸炉' && rng() < firePassRate) {
    const fs = SUXING[fireSuxing];
    if (fs && !suxingHits.some((x) => x.id === fs.id)) suxingHits.push({ ...fs, from: '火' });
  }

  // ── 天意：没有绝对 ──
  // 不确定度不来自「运气」，来自「离边界多近」：
  //   离炸炉线/变异线越近，越赌；离得越远，越稳。
  //   但无论多稳，pExact 都被 luckCap 封在 99.99%，永远留一线。
  const weirdCount = parts.filter((p) => p.weird > 0).length;
  const edgeDist = Math.min(Math.abs(conflict - failT), Math.abs(conflict - mutateT));
  const sigma = cfg.uneaseSigma;
  const unease = cfg.uneaseAmp * Math.exp(-(edgeDist * edgeDist) / (2 * sigma * sigma)) + cfg.uneaseWeird * weirdCount;
  const instability = clamp(unease, 0, 0.95);
  const pExact = Math.min(cfg.luckCap, 1 - instability);
  const roll = rng();
  let deviation = null;

  if (roll >= pExact) {
    const badChance = 0.5 + (conflict / cfg.failThreshold) * 0.3;
    const bad = rng() < badChance;
    if (bad) {
      if (outcome === '成器') { outcome = '变异'; deviation = '气机走偏，成了异品'; }
      else if (outcome === '变异' && tier > 2) { tier -= 1; deviation = '气机走偏，品阶落了一档'; }
      else {
        outcome = '炸炉'; tier = 0; yuan = 0;
        deviation = '最后关头气机散了 —— 天意';
      }
      if (outcome !== '成器') affixes.pop();
    } else {
      if (outcome === '炸炉') { outcome = '变异'; tier = 2; deviation = '本该炸的，却被一缕气救了回来'; }
      else if (tier < 5) { tier += 1; deviation = '得了意外之喜，品阶上了一档'; }
      else deviation = '诸事已极，只余一线不定';
    }
  }

  // 宿性最后合并（炸炉则无效）
  const finalSuxing = outcome === '炸炉' ? [] : suxingHits;

  // ── 命名 ──
  const main = byYuan[0];
  const domIdx = argmax(acc);
  const form = (formMap && formMap[WUXING[domIdx]]) || FORM_BY_DOM[WUXING[domIdx]] || '物';
  const tierDef = TIERS.find((t) => t.tier === tier);
  const tierName = tierDef ? tierDef.name : '废';
  const name = outcome === '炸炉'
    ? `废料·${main.name}`
    : affixes.length > 0
      ? `${affixes.slice(0, 2).map((a) => a.name).join('')}·${main.name}${form}`
      : `${tierName}${main.name}${form}`;

  const signature = `${outcome}|${tier}|${affixes.map((a) => a.id).sort().join(',')}|${finalSuxing.map((a) => a.id).sort().join(',')}`;
  const score = outcome === '炸炉' ? 0
    : tier * 10 + Math.min(affixes.length + finalSuxing.length, 6) * 3 + (outcome === '变异' ? 2 : 0);

  return {
    name, outcome, tier, tierName,
    yuan: round(yuan),
    conflict: round(conflict),
    entropy: round(entropy),
    purity: round(purity),
    wuxing: acc.map(round),
    qizhi: accQ.map(round),
    dom: WUXING[domIdx],
    domQizhi: BAGUA[argmax(accQ)],
    // ── 十层全量输出 ──
    layers: prodLayers,
    cai: caiOut.map(round),
    liuqi: liuqiOut.map(round),
    qiqing: qiqingOut.map(round),
    state: mainPart.state || 'solid',
    four: prodLayers.sixiangMain,
    baguaMain: prodLayers.baguaMain,
    gan: prodLayers.gan,
    gong: prodLayers.gong,
    slots: toSlots({ yuan, cai: caiOut, liuqi: liuqiOut, qiqing: qiqingOut, layers: prodLayers }),
    affixes: affixes.map((a) => ({ id: a.id, name: a.name, mech: a.mech })),
    suxing: finalSuxing.map((a) => ({ id: a.id, name: a.name, mech: a.mech, from: a.from })),
    steps,
    sheng: round(shengTotal),
    shengPairs: [...shengSet],
    kePairs: [...keSet],
    signature, score,
    method: method.name, env: env.name,
    pos, posName: POSITIONS[pos - 1].name, phase,
    localElement: WUXING[localEl], homeHits,
    deviation,
    pExact: round(pExact),
    parts: parts.map((p) => ({ name: p.name, gradeName: p.gradeName, yuan: round(p.yuan), wuxing: p.wuxing.map(round), qizhi: p.qizhi.map(round), home: p.home })),
  };
}

// 把某股「外气」（天气/地气）算进关系账
function tallyElement(acc, element, weight, cfg, tally) {
  if (!(element >= 0) || !(weight > 0)) return;
  const unit = [0, 0, 0, 0, 0];
  unit[element] = 1;
  const rel = crossWuxing(acc, unit, { ...cfg, relationStrength: weight }, null);
  for (const q of rel.pairs) {
    const cur = tally.get(q.label) || { label: q.label, sign: q.sign, value: 0 };
    cur.value += q.value;
    tally.set(q.label, cur);
  }
}

// ── 解释 ─────────────────────────────────────────────
export function explain(r) {
  const bits = [];
  if (r.outcome === '炸炉') {
    const worst = r.steps.slice(1).sort((a, b) => b.ke - a.ke)[0];
    const top = worst && worst.pairs.filter((p) => p.label.includes('克')).slice(0, 2).map((p) => p.label).join('、');
    bits.push(`冲突 ${r.conflict} 越过炸炉线：${top || '诸气不调'}`);
  } else {
    const s = r.steps.slice(1).flatMap((st) => st.pairs.filter((p) => p.label.includes('生')).map((p) => p.label));
    const uniq = [...new Set(s)].slice(0, 3);
    bits.push(uniq.length ? `五行顺：${uniq.join('、')}` : '五行平稳');
    const q = r.steps.slice(1).flatMap((st) => (st.qpairs || []).map((p) => p.label));
    const qUniq = [...new Set(q)].slice(0, 2);
    if (qUniq.length) bits.push(`气质冲：${qUniq.join('、')}`);
    if (r.homeHits > 0) bits.push(`得本命宫地气`);
    if (r.outcome === '变异') bits.push('戾气未散，成了异品');
  }
  if (r.deviation) bits.push(`天意：${r.deviation}`);
  return bits.join('；');
}
