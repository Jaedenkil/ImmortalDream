// 批量跑：把「材料 × 手法 × 六气 × 九宫」枚举一遍，回答四个问题
// 全部带固定种子，所以每次跑结果一致；游戏内换成 Math.random 就是真随机。

import { deduce } from './engine.js';
import { ALL_MATERIAL_IDS, GRADES, MATERIALS } from './materials.js';
import { METHODS, ENVIRONMENTS, AFFIXES, SUXING, CONFIG, POSITIONS, makeRng } from './rules.js';

function combinations(arr, k, start = 0, prefix = [], out = []) {
  if (prefix.length === k) { out.push(prefix.slice()); return out; }
  for (let i = start; i < arr.length; i++) {
    prefix.push(arr[i]);
    combinations(arr, k, i + 1, prefix, out);
    prefix.pop();
  }
  return out;
}

const median = (arr) => {
  if (!arr.length) return 0;
  const s = arr.slice().sort((a, b) => a - b);
  const m = s.length >> 1;
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};

function seededShuffle(arr, seed) {
  const a = arr.slice();
  const rng = makeRng(seed);
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    const t = a[i]; a[i] = a[j]; a[j] = t;
  }
  return a;
}

export function runBatch(cfg = CONFIG, opt = {}) {
  const { seed = 20261202, grades = Object.keys(GRADES), positions = 'rotate' } = opt;

  const instances = [];
  for (const id of ALL_MATERIAL_IDS) {
    // 食材只用于烹饪，不进锻造/炼丹的全空间扫描
    if (MATERIALS[id].kind === 'food') continue;
    for (const g of grades) instances.push({ mat: id, grade: g });
  }

  const sets = [...combinations(instances, 2), ...combinations(instances, 3)];
  const methodIds = Object.keys(METHODS);
  const envIds = Object.keys(ENVIRONMENTS);

  const rng = makeRng(seed);
  const rows = [];

  sets.forEach((set, si) => {
    // 位置不全交叉（否则 3276×3×6×9 = 53 万组太慢），按组序号轮转覆盖九宫
    const pos = positions === 'rotate' ? (si % 9) + 1 : Number(positions);
    for (const m of methodIds) {
      for (const e of envIds) {
        try {
          rows.push({ sel: set.map((x) => x.mat), selDet: set, methodId: m, envId: e, ...deduce(set, m, e, { pos, phase: 0, rng }, cfg) });
        } catch (err) {
          rows.push({ sel: set.map((x) => x.mat), selDet: set, methodId: m, envId: e, error: err.message });
        }
      }
    }
  });

  return summarize(rows);
}

function summarize(rows) {
  const ok = rows.filter((r) => !r.error);
  const total = ok.length;

  const outcomeCounts = { 成器: 0, 变异: 0, 炸炉: 0 };
  const tierCounts = { 0: 0, 1: 0, 2: 0, 3: 0, 4: 0, 5: 0 };
  const affixCounts = {};
  const suxingCounts = {};
  for (const a of AFFIXES) affixCounts[a.id] = 0;
  for (const k of Object.keys(SUXING)) suxingCounts[k] = 0;

  const sigs = new Set();
  const conflictList = [];
  let deviated = 0;

  for (const r of ok) {
    outcomeCounts[r.outcome] = (outcomeCounts[r.outcome] || 0) + 1;
    tierCounts[r.tier] = (tierCounts[r.tier] || 0) + 1;
    for (const a of r.affixes) affixCounts[a.id]++;
    for (const a of r.suxing) suxingCounts[a.id]++;
    sigs.add(r.signature);
    conflictList.push(r.conflict);
    if (r.deviation) deviated++;
  }

  const rated = ok.filter((r) => r.outcome !== '炸炉');
  const ranked = rated.slice().sort((a, b) => b.score - a.score);
  const topScore = ranked.length ? ranked[0].score : 0;
  const atTop = ranked.filter((r) => r.score === topScore).length;
  const nextDistinct = ranked.find((r) => r.score < topScore);
  const gap = nextDistinct ? topScore - nextDistinct.score : topScore;

  const reached = AFFIXES.filter((a) => affixCounts[a.id] > 0);
  const missed = AFFIXES.filter((a) => affixCounts[a.id] === 0);
  const suxReached = Object.values(SUXING).filter((a) => suxingCounts[a.id] > 0);
  const suxMissed = Object.values(SUXING).filter((a) => suxingCounts[a.id] === 0);

  const walk = seededShuffle(ok, 20261202);
  const seen = new Set();
  const curve = [];
  const marks = new Set([10, 25, 50, 100, 200, 500, 1000, 2000]);
  let halfAt = 0;
  for (let i = 0; i < walk.length; i++) {
    seen.add(walk[i].signature);
    if (!halfAt && seen.size >= sigs.size * 0.5) halfAt = i + 1;
    if (marks.has(i + 1)) curve.push({ n: i + 1, seen: seen.size });
  }

  return {
    total,
    errors: rows.filter((r) => r.error),
    outcomeCounts,
    tierCounts,
    affixCounts,
    suxingCounts,
    deviationCount: deviated,
    coverage: {
      reached: reached.length, total: AFFIXES.length, missed: missed.map((a) => a.name),
      suxReached: suxReached.length, suxTotal: Object.keys(SUXING).length, suxMissed: suxMissed.map((a) => a.name),
    },
    duplicate: { unique: sigs.size, rate: total ? 1 - sigs.size / total : 0 },
    explore: { curve, halfAt, totalTypes: sigs.size },
    conflict: {
      min: Math.min(...conflictList),
      median: median(conflictList),
      max: Math.max(...conflictList),
    },
    best: {
      topScore, atTop, gap,
      list: ranked.slice(0, 10).map((r) => ({
        name: r.name, score: r.score, tier: r.tier, outcome: r.outcome, conflict: r.conflict,
        sel: r.selDet ? r.selDet.map((x) => `${MATERIALS[x.mat].name}(${GRADES[x.grade].name})`) : r.sel,
        method: r.method, env: r.env,
        pos: POSITIONS[r.pos - 1].name,
        affixes: [...r.affixes.map((a) => a.name), ...r.suxing.map((a) => a.name)],
      })),
    },
    rows: ok,
  };
}

export { combinations };
