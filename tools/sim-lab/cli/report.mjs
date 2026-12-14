// 命令行报表：一次跑完全空间，把「模型到底成不成立」摊开
// 用法： node cli/report.mjs

import { runBatch } from '../core/batch.js';
import { deduce, explain } from '../core/engine.js';
import { CONFIG, AFFIXES, SUXING, METHODS, ENVIRONMENTS, POSITIONS, TIERS, WUXING, QIZHI, STATE_NAME, BAGUA, SIXIANG, makeRng } from '../core/rules.js';
import { MATERIALS, GRADES, ALL_MATERIAL_IDS, deriveLayers } from '../core/materials.js';
import { makeEntity, refine, fuse, prepare, snapshot } from '../core/refine.js';
import { craft, cook, CRAFT, FIRES, RHYTHMS, WUWEI, fortuneRates, FORTUNE, FORTUNE_LIMIT } from '../core/craft.js';
import { MAIN_GLYPHS, SUB_GLYPHS, PAPERS, INKS, inscribe, glyphStats, LING, blessTalisman, clashOf, OPEN_TIERS } from '../core/talisman.js';

const LINE = '─'.repeat(68);
const pct = (x) => `${(x * 100).toFixed(1)}%`;
const pad = (s, n) => {
  let w = 0;
  for (const ch of String(s)) w += /[\u4e00-\u9fa5]/.test(ch) ? 2 : 1;
  return String(s) + ' '.repeat(Math.max(0, n - w));
};
const section = (t) => console.log(`\n${LINE}\n${t}\n${LINE}`);

// ── 0. 配置 ──
section('参数（改 core/rules.js 就能调）');
for (const [k, v] of Object.entries(CONFIG)) console.log(`  ${pad(k, 20)} ${v}`);

section('牌堆（十层俱在：四象与八卦是推导出来的）');
console.log(`  ${pad('材料', 10)}${pad('态', 3)}${pad('五行', 14)}${pad('四象', 5)}${pad('八卦', 5)}${pad('宫', 4)}${pad('干', 3)}${pad('宿性', 8)}元`);
for (const id of ALL_MATERIAL_IDS) {
  const m = MATERIALS[id];
  const L = deriveLayers(m.wuxing, m.state, m.cai, m.yangP);
  const w = L.wuxing.map((x, i) => (x > 0 ? `${WUXING[i]}${x.toFixed(2)}` : '')).filter(Boolean).join('');
  console.log(`  ${pad(m.name, 10)}${pad(STATE_NAME[m.state], 3)}${pad(w, 14)}${pad(L.sixiangMain, 5)}${pad(L.baguaMain, 5)}${pad(POSITIONS[L.gong - 1].name, 4)}${pad(L.gan, 3)}${pad(SUXING[m.suxing].name, 8)}${m.yuan}`);
}
console.log(`  手法 ${Object.values(METHODS).map((m) => m.name).join('/')}`);
console.log(`  六气 ${Object.values(ENVIRONMENTS).map((e) => e.name.split('（')[0]).join('/')}`);
console.log(`  九宫 1~9 轮转　飞星 phase 0`);

// ── 1. 批量 ──
const t0 = Date.now();
const res = runBatch(CONFIG);
const ms = Date.now() - t0;

section(`批量结果：${res.total} 组，耗时 ${ms} ms（固定种子，可复现）`);
console.log(`  成器 ${res.outcomeCounts['成器'] || 0}   变异 ${res.outcomeCounts['变异'] || 0}   炸炉 ${res.outcomeCounts['炸炉'] || 0}`);
console.log(`  成器率 ${pct((res.outcomeCounts['成器'] || 0) / res.total)}   变异率 ${pct((res.outcomeCounts['变异'] || 0) / res.total)}   炸炉率 ${pct((res.outcomeCounts['炸炉'] || 0) / res.total)}`);
console.log(`  天意偏移 ${res.deviationCount} 次（${pct(res.deviationCount / res.total)}）`);
console.log(`  冲突值  min ${res.conflict.min.toFixed(3)}  med ${res.conflict.median.toFixed(3)}  max ${res.conflict.max.toFixed(3)}`);

// ── 2. 判据 ──
section('判据');
const verdict = [];

console.log(`① 最优解：最高分 ${res.best.topScore}，同分 ${res.best.atTop} 组，领先次高 ${res.best.gap} 分`);
if (res.best.atTop === 1) { console.log('   ✗ 只有一个组合能到顶 → 存在唯一最优解'); verdict.push('fail1'); }
else if (res.best.atTop < 3) console.log('   △ 顶部太窄');
else console.log(`   ✓ 顶部 ${res.best.atTop} 组并列，没有单一解`);

console.log(`② 关系词条覆盖：${res.coverage.reached}/${res.coverage.total}　宿性覆盖：${res.coverage.suxReached}/${res.coverage.suxTotal}`);
if (res.coverage.reached === res.coverage.total && res.coverage.suxReached === res.coverage.suxTotal) console.log('   ✓ 全部可达');
else {
  const miss = [...res.coverage.missed, ...res.coverage.suxMissed];
  console.log(`   ✗ 出不来：${miss.join('、')}`); verdict.push('fail2');
}

console.log(`③ 感知类型：${res.duplicate.unique} 种（全空间 ${res.total} 组）`);
console.log(`   探索曲线：${res.explore.curve.map((c) => `${c.n}次→${c.seen}`).join('  ')}`);
console.log(`   见识一半类型需要 ${res.explore.halfAt} 次尝试`);
if (res.duplicate.unique < 200) { console.log('   ✗ 类型太少'); verdict.push('fail3'); }
else if (res.duplicate.unique < 500) console.log('   △ 类型偏少');
else console.log(`   ✓ 类型够多（重复率 ${pct(res.duplicate.rate)} 在大空间下正常，看曲线）`);

console.log('④ 品阶分布：');
for (const [t, c] of Object.entries(res.tierCounts).filter(([t]) => Number(t) > 0)) {
  const name = TIERS.find((x) => x.tier === Number(t))?.name || '废';
  console.log(`   ${t}阶 ${pad(name, 4)} ${pad(c, 6)} ${pct(c / res.total)} ${'█'.repeat(Math.max(1, Math.round((c / res.total) * 40)))}`);
}
const mid = (res.tierCounts[2] || 0) + (res.tierCounts[3] || 0) + (res.tierCounts[4] || 0);
if (mid / res.total < 0.2) { console.log('   ✗ 中间档太薄'); verdict.push('fail4'); }
else console.log(`   ✓ 中间档占 ${pct(mid / res.total)}`);

// ── 3. 词条明细 ──
section('词条明细（关系词条 + 材料宿性）');
const rows = [
  ...AFFIXES.map((a) => ({ name: a.name, c: res.affixCounts[a.id], kind: '关系' })),
  ...Object.values(SUXING).map((a) => ({ name: a.name, c: res.suxingCounts[a.id], kind: '宿性' })),
].sort((a, b) => b.c - a.c);
for (const a of rows) {
  console.log(`  ${pad(a.name, 6)}${pad(a.kind, 5)}${pad(a.c, 7)}${'▇'.repeat(Math.max(0, Math.round((a.c / res.total) * 30)))}`);
}

// ── 4. Top 10 ──
section('Top 10');
for (const [i, b] of res.best.list.entries()) {
  console.log(`  ${String(i + 1).padStart(2)}. ${pad(b.name, 18)} 分 ${pad(b.score, 4)} ${pad(b.tier + '阶', 4)} 冲突 ${b.conflict.toFixed(3)}`);
  console.log(`      ${b.sel.join(' + ')} · ${b.method} · ${b.env.split('（')[0]} · ${b.pos}`);
  console.log(`      → ${b.affixes.join('、') || '—'}`);
}

// ── 5. 同一配方推两万次 ──
section('同一配方推两万次（验证「没有绝对」）');
const trialSel = [{ mat: 'xuantie', grade: 'fan' }, { mat: 'hanlan', grade: 'fan' }, { mat: 'yuehuasha', grade: 'fan' }];
const rng2 = makeRng(12345);
const N = 20000;
const count = new Map();
let devs = 0;
let sample = null;
for (let i = 0; i < N; i++) {
  const r = deduce(trialSel, 'cui', 'han', { pos: 1, phase: 0, rng: rng2 }, CONFIG);
  if (!sample) sample = r;
  const key = `${r.outcome}${r.tier ? r.tier + '阶' : ''}`;
  count.set(key, (count.get(key) || 0) + 1);
  if (r.deviation) devs++;
}
const topK = [...count.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5);
console.log(`  配方 ${trialSel.map((s) => MATERIALS[s.mat].name).join(' + ')} · 淬 · 寒 · 坎一`);
console.log(`  单次确定度 ${(sample.pExact * 100).toFixed(2)}%（封顶 ${(CONFIG.luckCap * 100).toFixed(2)}%）`);
for (const [k, c] of topK) console.log(`  ${((c / N) * 100).toFixed(3).padStart(8)}%  ${k}`);
console.log(`  天意偏移 ${devs} 次（${((devs / N) * 100).toFixed(3)}%）`);
const topShare = topK[0][1] / N;
if (topShare <= CONFIG.luckCap) console.log(`   ✓ 最高占比 ${(topShare * 100).toFixed(3)}% ≤ 封顶 ${(CONFIG.luckCap * 100).toFixed(2)}%，没有绝对`);
else console.log('   ✗ 出现了超过封顶的结果，封顶逻辑失效');

// ── 6. 手法与环境的影响 ──
section('同料不同法（手法 = 结算顺序）');
for (const methodId of ['cui', 'duan', 'ni']) {
  const r = deduce([{ mat: 'xuantie', grade: 'fan' }, { mat: 'hanlan', grade: 'fan' }], methodId, 'feng', { pos: 6, phase: 0, rng: makeRng(11) }, CONFIG);
  console.log(`  ${pad(r.method, 6)} → ${pad(r.name, 18)} ${pad(r.tier + '阶', 4)} 冲突 ${r.conflict.toFixed(3)}　${explain(r)}`);
}

// ── 7. 同料不同位 ──
section('同法不同位（世界位置参与推演）');
for (const pos of [1, 3, 5, 6, 9]) {
  const r = deduce([{ mat: 'xuantie', grade: 'fan' }, { mat: 'hanlan', grade: 'fan' }], 'duan', 'feng', { pos, phase: 0, rng: makeRng(11) }, CONFIG);
  console.log(`  ${pad(r.posName, 6)} 地气${r.localElement} 本命${r.homeHits} → ${pad(r.name, 18)} ${pad(r.tier + '阶', 4)} 冲突 ${r.conflict.toFixed(3)}`);
}

// ── 8. 十层推导示范 ──
section('玉流星铁的十层（每一层都是算出来的，不是填的）');
{
  const Y = MATERIALS.yuliuxingtie;
  const LY = deriveLayers(Y.wuxing, Y.state, Y.cai, Y.yangP);
  const f2 = (x) => x.toFixed(2);
  console.log(`  1 太极   元 ${Y.yuan}　（至重至密）`);
  console.log(`  2 两仪   阴 ${f2(LY.yinyang[0])} / 阳 ${f2(LY.yinyang[1])}　（体阴重浊，用阳流动）`);
  console.log(`  3 三才   天 ${Y.cai[0]}  地 ${Y.cai[1]}  人 ${Y.cai[2]}　（陨自天外 · 坠地受气 · 需人熔铸）`);
  console.log(`  4 四象   ${LY.sixiangMain}`);
  console.log(`           体之阳度 ${f2(LY.bodyYang)}（金水体阴）　用之阳度 ${f2(LY.useYang)}（液态用阳）`);
  console.log(`           下爻阴 + 上爻阳 = ${LY.sixiangMain}　${SIXIANG.map((k) => `${k}:${f2(LY.sixiang[k])}`).join(' ')}`);
  console.log(`  5 五行   ${LY.wuxing.map((x, i) => `${WUXING[i]}${f2(x)}`).join(' ')}`);
  console.log(`  6 六气   ${Y.liuqi.map((x, i) => `${['风', '君火', '湿', '相火', '燥', '寒'][i]}${f2(x)}`).join(' ')}`);
  console.log(`  7 七情   ${Y.qiqing.map((x, i) => `${['喜', '怒', '忧', '思', '悲', '恐', '惊'][i]}${f2(x)}`).join(' ')}　（受击流走=恐，缓渗=忧）`);
  console.log(`  8 八卦   ${LY.baguaMain}　${BAGUA.map((k) => `${k}:${f2(LY.bagua[k])}`).filter((s) => !s.endsWith(':0.00')).join(' ')}`);
  console.log(`           三才阳度 天${Y.yangP[0]} 地${Y.yangP[1]} 人${Y.yangP[2]} → 2³ 全枚举 巽(入也、风也)最旺`);
  console.log(`  9 九宫   ${POSITIONS[LY.gong - 1].name}　（金 + 体阴）`);
  console.log(` 10 天干   ${LY.gan}　（金 + 阴 = 辛，辛为珠玉水银之象，正对液体金属）`);
}

section('一件产物诞生时，十层同样全部要算');
{
  const rr = deduce([{ mat: 'xuantie', grade: 'fan' }, { mat: 'yuliuxingtie', grade: 'fan' }], 'cui', 'feng', { pos: 6, phase: 0, rng: makeRng(3) }, CONFIG);
  const f2 = (x) => x.toFixed(2);
  console.log(`  产物 ${rr.name}　${rr.outcome}　${rr.tier}阶`);
  console.log(`         2两仪 阴${f2(rr.layers.yinyang[0])}/阳${f2(rr.layers.yinyang[1])}　3三才 ${rr.cai.map(f2).join('/')}　4四象 ${rr.four}`);
  console.log(`         5五行 ${rr.wuxing.map((x, i) => WUXING[i] + f2(x)).join(' ')}`);
  console.log(`         6六气 ${rr.liuqi.map(f2).join(' ')}　7七情 ${rr.qiqing.map(f2).join(' ')}`);
  console.log(`         8八卦 ${rr.baguaMain}　9九宫 ${POSITIONS[rr.gong - 1].name}　10天干 ${rr.gan}`);
  console.log(`         55 槽非零 ${rr.slots.filter((x) => x > 0).length} / 55`);
}

// ── 9. 炮制：改「形」以改「用」──
section('同一块玄铁，六种炮制，六种东西');
{
  const hl = makeEntity('hanlan', 'fan', makeRng(5));
  const base = () => makeEntity('xuantie', 'fan', makeRng(5));
  const rng = makeRng(3);
  const cases = [
    ['原样', null, {}],
    ['研（成粉）', 'yan', {}],
    ['水飞（极细）', 'shuifei', {}],
    ['煅（脆粉）', 'duan', {}],
    ['熔（成液）', 'rong', {}],
    ['升（成气）', 'sheng', {}],
    ['伏（定气）', 'fu', {}],
    ['酒炙（入火）', 'zhi', { aux: 'jiu' }],
  ];
  console.log(`  ${pad('炮制', 12)}${pad('形态', 4)}${pad('四象', 5)}${pad('元气', 7)}${pad('可合度', 7)}${pad('产物', 22)}冲突`);
  for (const [label, id, opt] of cases) {
    const e = id ? prepare(base(), id, opt, rng) : base();
    const r = deduce([e, hl], 'cui', 'feng', { pos: 6, rng: makeRng(9) }, CONFIG);
    console.log(`  ${pad(label, 12)}${pad(STATE_NAME[e.state], 4)}${pad(r.four, 5)}${pad(e.yuan.toFixed(2), 7)}${pad((e.react ?? 1).toFixed(2), 7)}${pad(r.name, 22)}${r.conflict.toFixed(3)}`);
  }
  console.log('  可合度：粉最易相合（接触面大），液次之，固难，晶最难，气几乎抓不住');
  console.log('  伏：不改形，只压烈性，冲突最低；升：元气十去其四，主角都可能易位');
}

// ── 10. 材料树：精炼 · 融合 · 递归 ──
section('材料树（自然料 → 精炼 → 融合 → 本材再炼成器）');
{
  const rng = makeRng(7);
  const sxName = (e) => e.suxing.map((k) => SUXING[k]?.name ?? k).join('+') || '—';
  const line = (e, tag) => {
    const s = snapshot(e);
    console.log(`  ${pad(tag, 10)}${pad(e.name, 12)}${pad('元' + s.元, 9)}${pad('四象' + s.四象, 7)}${pad('卦' + s.八卦, 5)}${pad('态' + s.物态, 4)}${pad(s.天干, 3)}宿性 ${sxName(e)}${e.gen ? `　[${e.gen}代]` : ''}`);
  };
  const t1 = makeEntity('xuantie', 'fan', rng);
  const t2 = refine(t1, rng);
  const t3 = fuse(t2, makeEntity('ronghuojing', 'fan', rng), rng);
  const t4 = refine(t3, rng);
  line(t1, '自然料');
  line(t2, '精炼一次');
  line(t3, '融合熔火精');
  line(t4, '再精炼');
  const item = deduce([t4, makeEntity('hanlan', 'fan', rng)], 'cui', 'feng', { pos: 6, rng }, CONFIG);
  console.log(`  ${pad('炼成器', 10)}${pad(item.name, 12)}${pad(item.outcome + item.tier + '阶', 9)}冲突 ${item.conflict}　宿性 ${item.suxing.map((a) => a.name).join('+') || '—'}`);

  console.log('\n  融合的规矩（可学，不是盲盒）：');
  console.log('    相生 → 双宿性俱全，元气不受损');
  console.log('    无关 → 双宿性俱全，元气略损');
  console.log('    相克 → 只留主导一方宿性，元气 -30%，名带「驳」');
}

// ── 10. 四象覆盖 ──
section('四象覆盖（补了熔火精之后）');
{
  const cnt = { 太阳: 0, 少阴: 0, 少阳: 0, 太阴: 0 };
  for (const id of ALL_MATERIAL_IDS) {
    const m = MATERIALS[id];
    const L = deriveLayers(m.wuxing, m.state, m.cai, m.yangP);
    cnt[L.sixiangMain]++;
  }
  for (const k of SIXIANG) console.log(`  ${pad(k, 5)}${'█'.repeat(cnt[k] * 8)} ${cnt[k]}`);
}

// ── 11. 三套系统 ──
section('锻造 / 炼丹（法有招牌，火有阶）');
{
  const rng = makeRng(5);
  const A = makeEntity('xuantie', 'fan', rng), B = makeEntity('hanlan', 'fan', rng);
  const O = makeEntity('ronghuojing', 'fan', rng), D = makeEntity('disui', 'fan', rng);

  console.log(`  【锻造】料：玄铁+寒兰　火：三昧真火　位：乾六　目标：${CRAFT.forge.goal}`);
  for (const m of Object.keys(CRAFT.forge.methods)) {
    const r = craft([A, B], { system: 'forge', method: m, fire: 'sanmei', pos: 6 }, makeRng(9));
    const sig = r.affixes.map((x) => x.name + (x.signature ? '★' : '') + (x.mech ? '' : '')).join('+') || '—';
    console.log(`    ${pad(r.craftMethod, 6)}→ ${pad(r.name, 16)}${pad(r.outcome + r.tier + '阶', 7)}冲突 ${pad(r.conflict.toFixed(3), 7)}特效 ${pad(sig, 12)}宿性 ${r.suxing.map((x) => x.name).join('+') || '—'}`);
  }
  console.log(`  【炼丹】料：熔火精+地髓　火：南明离火　位：离九　目标：${CRAFT.alchemy.goal}`);
  for (const m of Object.keys(CRAFT.alchemy.methods)) {
    const r = craft([O, D], { system: 'alchemy', method: m, fire: 'nanming', pos: 9 }, makeRng(9));
    const sig = r.affixes.map((x) => x.name + (x.signature ? '★' : '')).join('+') || '—';
    console.log(`    ${pad(r.craftMethod, 8)}→ ${pad(r.name, 16)}${pad(r.outcome + r.tier + '阶', 7)}冲突 ${pad(r.conflict.toFixed(3), 7)}特效 ${pad(sig, 12)}宿性 ${r.suxing.map((x) => x.name).join('+') || '—'}`);
  }
  console.log('  特效分四层：本命（纯正必出）· 招牌（手法必出）· 机制（条件触发）· 宿性（材料与火固有）　—— 词缀（变爻等）是另一回事');
  console.log('  【同法换火】炼丹·火炼，只看火');
  for (const [fi, f] of Object.keys(FIRES).entries()) {
    const r = craft([O, D], { system: 'alchemy', method: 'huolian', fire: f, pos: 9 }, makeRng(30 + fi));
    console.log(`    ${pad(FIRES[f].name, 8)}${pad(FIRES[f].tier + '阶', 4)}散度 ${pad(FIRES[f].scatter.toFixed(2), 6)}→ 冲突 ${pad(r.conflict.toFixed(3), 7)}${pad(r.outcome + r.tier + '阶', 7)}传性${pad(FIRES[f].suxing ? SUXING[FIRES[f].suxing].name : '—', 5)}宿性 ${r.suxing.map((x) => x.name + (x.from === '火' ? '(火)' : '')).join('+') || '—'}`);
  }
}

section('烹饪（五味调和，动七情）');
{
  const rng = makeRng(3);
  const E = (id) => makeEntity(id, 'fan', rng);
  const dish = [E('lingmi'), E('lingshourou'), E('qingshu')];
  console.log('  料：灵米 + 灵兽肉 + 青蔬');
  const rows = [
    ['炙', { method: 'zhi', fire: 'chai' }],
    ['炖', { method: 'dun', fire: 'chai' }],
    ['蒸', { method: 'zheng', fire: 'chai' }],
    ['炖+盐', { method: 'dun', fire: 'chai', season: ['yan'] }],
    ['炖+糖醋', { method: 'dun', fire: 'chai', season: ['tang', 'cu'] }],
    ['炖·陈两旬', { method: 'dun', fire: 'chai', ages: [2, 1, 0] }],
    ['炖·全腐', { method: 'dun', fire: 'chai', ages: [3, 3, 3] }],
  ];
  for (const [label, opt] of rows) {
    const r = cook(dish, opt, makeRng(9));
    console.log(`  ${pad(label, 12)}${pad(r.grade, 4)}${pad(r.outcome, 4)}和度 ${pad(r.harmony.toFixed(2), 5)}耐煮 ${pad(r.tenderMatch.toFixed(2), 5)}新鲜 ${pad(r.fresh.toFixed(2), 5)}主味${pad(r.flavorMain, 2)}动「${r.emoMain}」 ${r.note || ''}`);
  }
  console.log('  五味：酸木 苦火 甘土 辛金 咸水　→　五志：怒 喜 思 悲 恐');
}

section('双向封顶：没有绝对可能，也没有绝对不可能');
{
  const rng = makeRng(3);
  const A = makeEntity('xuantie', 'fan', rng), B = makeEntity('hanlan', 'fan', rng);
  const N = 20000;

  let cnt = {};
  for (let i = 0; i < N; i++) {
    const r = craft([A, B], { system: 'forge', method: 'duanda', fire: 'sanmei', pos: 6 }, makeRng(i + 1));
    const k = r.outcome + (r.tier || '');
    cnt[k] = (cnt[k] || 0) + 1;
  }
  const top = Object.entries(cnt).sort((a, b) => b[1] - a[1])[0];
  console.log(`  ① 极稳的组合（玄铁+寒兰·锻打·三昧真火）推 ${N} 次`);
  console.log(`     最常见结果「${top[0]}」占 ${((top[1] / N) * 100).toFixed(3)}%  ← 上限 99.99%，永远留一线`);

  let miracle = 0;
  let fail = 0;
  for (let i = 0; i < N; i++) {
    const r = craft([A, B], { system: 'forge', method: 'baogang', fire: 'chai', pos: 6 }, makeRng(i + 1));
    if (r.outcome === '力有不逮') fail++;
    else miracle++;
  }
  console.log(`  ② 火阶不够（包钢需 2 阶，柴火只有 1 阶）推 ${N} 次`);
  console.log(`     力有不逮 ${(((fail / N) * 100)).toFixed(3)}%　★越阶成器 ${(((miracle / N) * 100)).toFixed(3)}%  ← 下限 0.01%，不是绝对不可能`);

  let m2 = 0;
  for (let i = 0; i < N; i++) {
    const r = cook([A, B], { method: 'dun', fire: 'chai', ages: [3, 3] }, makeRng(i + 1));
    if (r.miracle) m2++;
  }
  console.log(`  ③ 全腐食材推 ${N} 次 → 出奇迹 ${m2} 次（${((m2 / N) * 100).toFixed(3)}%）`);
}

// ── 12. 加档（赌博）──
section('加档：阳必配阴，阳有总数上限');
{
  console.log(`  每一档都带一条代价，且阴分量 ≥ 阳 × ${FORTUNE_LIMIT.minYinRatio}（独阳不长）`);
  for (const f of Object.values(FORTUNE)) {
    console.log(`    ${pad(f.name, 4)}阳 ${pad('+' + (f.yang.tier || 0) + '阶/' + f.yang.val, 10)}阴「${f.yin.tag}」${pad(f.yin.val, 5)}${f.yin.mech}`);
  }
  console.log(`  结构性上限：一炉最多 ${FORTUNE_LIMIT.maxTiers} 档，单件总阳 ≤ ${FORTUNE_LIMIT.maxYang}，阴/阳 ≥ ${FORTUNE_LIMIT.minYinRatio}`);
  console.log('  盛极必反：每多一次加档，下一次反噬率 +' + (FORTUNE_LIMIT.backlashPer * 100) + '%，反噬则折一阶');

  const rng = makeRng(5);
  const A = makeEntity('xuantie', 'fan', rng), B = makeEntity('hanlan', 'fan', rng);
  const N = 20000;
  let war = 0, titan = 0, sign = 0, heaven = 0, yang = 0, yin = 0, multi = 0;
  for (let i = 0; i < N; i++) {
    const r = craft([A, B], { system: 'forge', method: 'duanda', fire: 'chai', pos: 6 }, makeRng(i + 1));
    const f = r.fortune || [];
    if (f.includes('变爻')) war++;
    if (f.includes('之卦')) titan++;
    if (f.includes('异象')) sign++;
    if (f.includes('天工')) heaven++;
    if (f.length >= 2) multi++;
    yang += r.yang || 0; yin += r.yin || 0;
  }
  console.log(`\n  实测 ${N} 炉（玄铁+寒兰·锻打·凡火）：`);
  console.log(`    变爻 ${(war / N * 100).toFixed(3)}%　之卦 ${(titan / N * 100).toFixed(3)}%　异象 ${(sign / N * 100).toFixed(3)}%　天工 ${(heaven / N * 100).toFixed(4)}%`);
  console.log(`    触发两档的 ${multi} 炉（${(multi / N * 100).toFixed(3)}%）　阴阳总计 阳 ${yang.toFixed(1)} / 阴 ${yin.toFixed(1)} = 1 : ${(yin / Math.max(1, yang)).toFixed(2)}`);

  // 盛极必反
  let bl = 0;
  for (let i = 0; i < N; i++) {
    const r = craft([A, B], { system: 'forge', method: 'duanda', fire: 'chai', pos: 6, priorFortune: 3 }, makeRng(i + 1));
    if (r.backlash) bl++;
  }
  console.log(`    同一件已加档 3 次再炼：反噬 ${bl} 次（${(bl / N * 100).toFixed(2)}%）`);

  let sample = null;
  for (let i = 1; i < 400 && !sample; i++) {
    const r = craft([A, B], { system: 'forge', method: 'duanda', fire: 'sanmei', pos: 6 }, makeRng(i));
    if (r.fortune) sample = r;
  }
  if (sample) {
    console.log(`\n  阴兑现成数值（样本 ${sample.name}）：`);
    console.log(`    阳 ${sample.yang}　阴 ${sample.yin}　耐久 ${sample.durability}　修复费 ×${sample.repair}　可修复 ${sample.repairable}　主人气运 ${sample.ownerLuck}　认主 ${sample.bound}`);
    console.log(`    阴：${(sample.fortuneYin || []).map((y) => '〔' + y.tag + '〕' + y.mech).join('　')}`);
    console.log(`    词条：${sample.affixes.map((a) => a.name + (a.power && a.power < 1 ? '(×' + a.power + ')' : '')).join(' ')}`);
  }
  const bc = {};
  for (let i = 0; i < 5000; i++) {
    const r = craft([A, B], { system: 'forge', method: 'duanda', fire: 'chai', pos: 6, priorFortune: 3 }, makeRng(i + 1));
    if (r.backlash) bc[r.backlash] = (bc[r.backlash] || 0) + 1;
  }
  console.log(`    反噬三档（5000 次）：折 ${bc['折'] || 0}　损 ${bc['损'] || 0}　破 ${bc['破'] || 0}`);
}

// ── 13. 符箓 ──
section('符箓：108 篆字 = 36 天罡 + 72 地煞');
{
  const st = glyphStats();
  console.log(`  字数：主字 ${st.main}（九门 × 四象）　辅字 ${st.sub}（六气 × 十二辰）　合 ${st.total}`);
  console.log('\n  三十六天罡（动词）：');
  const gates = [...new Set(Object.values(MAIN_GLYPHS).map((g) => g.gateName))];
  for (const gn of gates) {
    const list = Object.values(MAIN_GLYPHS).filter((g) => g.gateName === gn);
    console.log(`    ${pad(gn, 3)}${list.map((g) => `${g.char}(${g.shiName})`).join(' ')}`);
  }
  console.log('\n  七十二地煞（状语）前 12：' + Object.values(SUB_GLYPHS).slice(0, 12).map((g) => g.char).join(' '));

  console.log('\n  符纸（容量）与朱砂（五行）：');
  console.log(`    ${PAPERS.map((p) => `${p.name}${p.cap}`).join(' ')}`);
  console.log(`    ${INKS.map((i) => `${i.name}(${WUXING[i.wuxing]})`).join(' ')}`);

  console.log('\n  判符四例：');
  const cases = [
    ['黄纸·斩', { paper: 'huang', ink: 'jinfen', main: 'zhu_meng' }],
    ['玉简·全句', { paper: 'yujian', ink: 'jinfen', main: 'zhu_meng', mods: ['zao_shen', 'shi_chen'], hour: 'shen', gan: 'jia', nowGan: 'jia' }],
    ['火气配诛', { paper: 'yujian', ink: 'jinfen', main: 'zhu_meng', mods: ['xianghuo_wu'] }],
    ['敕令写错', { paper: 'taomu', ink: 'mo', main: 'zhu_meng', gan: 'jia', nowGan: 'yi' }],
  ];
  for (const [label, o] of cases) {
    const r = inscribe(o, makeRng(3));
    console.log(`    ${pad(label, 11)}${pad(r.outcome, 4)}力 ${pad(r.power, 7)}灵验 ${pad(r.gauge, 6)}${r.reason || r.text || ''}`);
  }

  // 哑符率
  let cnt = { 灵符: 0, 哑符: 0, 断符: 0, 反符: 0 };
  const N = 20000;
  for (let i = 0; i < N; i++) {
    const noMod = i % 2 === 0;
    const r = inscribe({
      paper: noMod ? 'huang' : 'yujian', ink: 'mo', main: 'zhu_meng',
      mods: noMod ? [] : ['zao_shen', 'shi_chen'], hour: 'shen', gan: 'jia', nowGan: 'jia',
    }, makeRng(i + 1));
    cnt[r.outcome] = (cnt[r.outcome] || 0) + 1;
  }
  console.log(`\n  ${N} 张符（一半只写主字用黄纸，一半写全句用玉简）：`);
  console.log(`    灵符 ${(cnt['灵符'] / N * 100).toFixed(2)}%　哑符 ${(cnt['哑符'] / N * 100).toFixed(2)}%　断符 ${(cnt['断符'] / N * 100).toFixed(2)}%`);
  console.log('  ★ 写满就清楚，留白才含糊：黄纸写一字 = 92% 灵；玉简只写一字 = 57% 灵');
  console.log('\n  开口（由符纸容量自然递进）：');
  for (const t of OPEN_TIERS) console.log(`    ${t.tier} ${pad(t.name, 3)}${pad(t.paper, 9)}${t.say}`);

  console.log('\n  敕令（十日值事之神）：' + Object.values(LING).map((l) => `${l.gan}${l.shen}`).join(' '));
  const o = { paper: 'yujian', ink: 'jinfen', main: 'zhu_meng', mods: ['zao_shen'], hour: 'shen', gan: 'jia', nowGan: 'jia' };
  const t1 = blessTalisman(inscribe(o, makeRng(3)), makeRng(3));
  console.log(`  加档（符无阶可升，只升力）：${t1.name} 词缀 ${(t1.prefixes || []).join('·') || '无'}　力 ${t1.power}`);
  const trio = [inscribe(o, makeRng(3)), inscribe(o, makeRng(4)), inscribe(o, makeRng(5))];
  const cl = clashOf(trio);
  console.log(`  在持 ${cl.hold} / ${cl.max} 张：${cl.rows.join('；') || '无冲'}`);
}

// ── 14. 结论 ──
section('结论');
if (verdict.length === 0) console.log('  判据全过。骨架成立，可以进调参。');
else console.log(`  未通过：${verdict.join(' ')}`);
