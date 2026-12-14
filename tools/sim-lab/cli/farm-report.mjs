// 耕种玩法 · 验证报表
// 只验证「环存不存在」，不标定数值。

import {
  CONF, STRUCTS, capacityOf, conflictOf, toleranceOf,
} from '../core/philosophy.js';
import {
  CROPS, sampleCrop, yearPlan, JIEQI, YEAR_DAYS, seasonMul, growthCurve, structureTable,
} from '../core/farm.js';
import { makeRng } from '../core/rules.js';

const pad = (s, n) => String(s).padEnd(n);
const padl = (s, n) => String(s).padStart(n);
const pct = (x) => (x * 100).toFixed(1) + '%';
const num = (x, d = 2) => Number(x).toFixed(d);

function sec(t) {
  console.log('\n' + '─'.repeat(72));
  console.log('  ' + t);
  console.log('─'.repeat(72));
}

console.log('\n════════════════════════════════════════════════════════════════════════');
console.log('  耕种玩法 · 底层哲学引擎验证');
console.log('  验证目标：环存不存在（负反馈、相生增殖、相克收窄、既济）');
console.log('════════════════════════════════════════════════════════════════════════');

// ── 1. 结构对照 ────────────────────────────────────────
sec('一、结构 → 容量 / 容错（这是「自生」的地基）');
console.log(`  ${pad('结构', 12)}${padl('相生边', 7)}${padl('相克边', 7)}${padl('容量', 8)}${padl('容量倍率', 10)}${padl('冲突量', 9)}${padl('初始容错', 10)}${padl('既济后容错', 11)}`);
const st = structureTable(STRUCTS);
for (const r of st) {
  console.log(`  ${pad(r.name, 12)}${padl(r.sheng, 7)}${padl(r.ke, 7)}${padl(r.cap, 8)}${padl('×' + r.capMul, 10)}${padl(num(r.conflict, 3), 9)}${padl(num(r.tol0, 3), 10)}${padl(num(r.tol1, 3), 11)}`);
}
console.log('\n  读法：');
console.log('    · 容量 = 能装多少（越晚突破越强）');
console.log('    · 初始容错 = 离崩溃有多远（越小越险）');
console.log('    · 每多一条相克边，容错按 1/(1+' + CONF.tolKePenalty + '×边数) 收窄');

// ── 2. 成长曲线 ────────────────────────────────────────
sec('二、成长曲线（60 天，同一起点）');
const curves = {};
for (const [name, wx] of Object.entries(STRUCTS)) {
  curves[name] = growthCurve(wx, 60, 1);
}
const days = [1, 5, 10, 20, 30, 45, 60];
console.log('  ' + pad('结构', 12) + days.map((d) => padl('第' + d + '天', 10)).join('') + padl('结局', 10));
for (const [name, c] of Object.entries(curves)) {
  const cells = days.map((d) => {
    const p = c[Math.min(d - 1, c.length - 1)];
    return padl(p.alive ? num(p.yuan, 1) : '×', 10);
  });
  const last = c[c.length - 1];
  const endTxt = !last.alive ? '枯死' : last.jiji ? '既济' : '存活';
  console.log('  ' + pad(name, 12) + cells.join('') + padl(endTxt, 10));
}

// ── 3. 蒙特卡洛：哪种结构活得下来 ───────────────────────
sec('三、1000 次抽样：结构决定生死（用作物当 60 天样本）');
console.log(`  ${pad('结构', 12)}${padl('枯死率', 9)}${padl('成熟率', 9)}${padl('既济率', 9)}${padl('均日', 8)}${padl('均元', 9)}${padl('平均冲突次数', 13)}`);
for (const [name, wx] of Object.entries(STRUCTS)) {
  const crop = { name, wx, drift: 1, days: 60, seed: 0, price: 0 };
  const s = sampleCrop(crop, 1000);
  console.log(`  ${pad(name, 12)}${padl(pct(s.deadRate), 9)}${padl(pct(s.matureRate), 9)}${padl(pct(s.jijiRate), 9)}${padl(num(s.avgDays, 1), 8)}${padl(num(s.avgYuan, 1), 9)}${padl(num(s.avgClashes, 2), 13)}`);
}

// ── 4. 作物经济 ────────────────────────────────────────
sec(`四、一年 ${YEAR_DAYS} 天：每种种法能种几茬`);
console.log(`  ${pad('作物', 10)}${padl('茬数', 6)}${padl('收成', 6)}${padl('枯死', 6)}${padl('种子钱', 8)}${padl('收入', 8)}${padl('净利', 8)}${padl('期末地力', 10)}`);
const plans = [];
for (const c of CROPS) {
  const p = yearPlan(c);
  plans.push(p);
  console.log(`  ${pad(c.name, 10)}${padl(p.rounds, 6)}${padl(p.mature, 6)}${padl(p.dead, 6)}${padl(p.spent, 8)}${padl(p.revenue, 8)}${padl(p.profit, 8)}${padl(num(p.fertEnd, 3), 10)}`);
}

// ── 5. 节气是否真的影响 ─────────────────────────────────
sec('五、节气系数（作物五行 vs 节气五行）');
const sample = CROPS.find((c) => c.id === 'qingyamai');
const line = JIEQI.map((jq) => `${jq.name}${num(seasonMul(jq, sample.wx), 2)}`);
for (let i = 0; i < 24; i += 6) console.log('  ' + line.slice(i, i + 6).join('  '));
console.log(`\n  以「${sample.name}」（木）为例：生我/同我 → 加成，克我 → 减成`);

// ── 6. 负反馈自检 ──────────────────────────────────────
sec('六、自生自检：负反馈环是否存在');
const checks = [];
{
  const single = capacityOf(STRUCTS.单行_木);
  const wuxing = capacityOf(STRUCTS.五行俱全);
  checks.push(['容量随结构增大', wuxing > single, `单行 ${Math.round(single)} → 五行俱全 ${Math.round(wuxing)}`]);
}
{
  const t0 = toleranceOf(STRUCTS.五行俱全, 0);
  const c0 = conflictOf(STRUCTS.五行俱全);
  checks.push(['五行俱全冲突量 > 容错（开局必崩）', c0 > t0, `冲突 ${num(c0, 3)} vs 容错 ${num(t0, 3)}`]);
}
{
  const t1 = toleranceOf(STRUCTS.五行俱全, 1);
  const c0 = conflictOf(STRUCTS.五行俱全);
  checks.push(['磨合到满后能扛住（既济可达）', t1 >= c0, `冲突 ${num(c0, 3)} vs 满磨合容错 ${num(t1, 3)}`]);
}
{
  const t0 = toleranceOf(STRUCTS.相生_木火, 0);
  const c0 = conflictOf(STRUCTS.相生_木火);
  checks.push(['相生无冲突（稳）', c0 === 0, `冲突 ${num(c0, 3)}`]);
}
{
  const a = sampleCrop({ name: 'a', wx: STRUCTS.五行俱全, drift: 1, days: 60 }, 300);
  const b = sampleCrop({ name: 'b', wx: STRUCTS.相生_木火, drift: 1, days: 60 }, 300);
  checks.push(['五行俱全枯死率 > 相生', a.deadRate > b.deadRate, `五行 ${pct(a.deadRate)} vs 木火 ${pct(b.deadRate)}`]);
}
for (const [name, ok, detail] of checks) {
  console.log(`  ${ok ? '✓' : '✗'} ${pad(name, 34)} ${detail}`);
}
const passed = checks.filter((c) => c[1]).length;
console.log(`\n  ${passed}/${checks.length} 项通过`);

// ── 7. 结论 ────────────────────────────────────────────
sec('七、结论');
const best = plans.filter((p) => p.profit > 0).sort((a, b) => b.profit - a.profit)[0];
if (best) console.log(`  · 最优单作物：${best.crop}（净利 ${best.profit}，${best.rounds} 茬/年）`);
console.log(`  · 五行俱全容量是单行的 ${num(capacityOf(STRUCTS.五行俱全) / capacityOf(STRUCTS.单行_木), 2)} 倍`);
console.log('  · 参数全部写在 core/philosophy.js 的 CONF 里，未标定');
console.log('\n  ★ 验证的是环：结构 → 容量/容错 → 冲突 → 扣元 → 磨合 → 既济');
console.log('  ★ 不是验证数：数值仍需实测标定\n');
