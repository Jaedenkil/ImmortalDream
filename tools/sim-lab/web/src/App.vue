<script setup>
import { ref, reactive, computed, watch, onMounted, onBeforeUnmount, nextTick } from 'vue'
import * as echarts from 'echarts'
import {
  CONF, STRUCTS, capacityOf, conflictOf, toleranceOf, structureOf,
  makeEntity, tickDay, stageOf,
} from '@core/philosophy.js'
import { CROPS, yearPlan, simulateCrop, makePlot, jieqiAt, seasonMul, growthCurve } from '@core/farm.js'
import { makeRng } from '@core/rules.js'

// ── 参数：直接绑到引擎的 CONF（引擎每次调用都现读，所以赋值即生效）──
const P = reactive({ ...CONF })
watch(P, () => Object.assign(CONF, P), { deep: true, immediate: true })

const PARAM_DEFS = [
  { key: 'capBase', label: '容量基数', min: 20, max: 200, step: 5 },
  { key: 'shengCap', label: '相生扩容/条', min: 0, max: 0.8, step: 0.02 },
  { key: 'keCap', label: '相克扩容/条', min: 0, max: 1.5, step: 0.05 },
  { key: 'tolBase', label: '基础容错', min: 0.02, max: 0.8, step: 0.01 },
  { key: 'tolKePenalty', label: '相克收窄系数', min: 0, max: 1.5, step: 0.05 },
  { key: 'tolMoheGain', label: '磨合放大容错', min: 0, max: 4, step: 0.1 },
  { key: 'flowRate', label: '相生传导速率', min: 0.01, max: 0.3, step: 0.005 },
  { key: 'growGain', label: '传导增殖', min: 0, max: 3, step: 0.05 },
  { key: 'bufferCost', label: '失衡扣元', min: 0.2, max: 6, step: 0.1 },
  { key: 'moheStep', label: '每日磨合', min: 0, max: 0.05, step: 0.001 },
  { key: 'moheFlow', label: '传导折磨合', min: 0, max: 3, step: 0.05 },
  { key: 'jieqiInject', label: '节气扰动量', min: 0, max: 0.06, step: 0.002 },
  { key: 'weijiP', label: '未济概率/天', min: 0, max: 0.02, step: 0.0005 },
]

// ── 全局状态 ──
const tab = ref('timeline')
const structName = ref('五行俱全')
const structNames = Object.keys(STRUCTS)

// ── 1) 时间轴：逐日推进 ──
const sim = ref(null)
const chartTick = ref(0)
const playing = ref(false)
const speed = ref(120)
let timer = null

function resetSim() {
  stop()
  const wx = STRUCTS[structName.value]
  const e = makeEntity({ name: structName.value, wx, drift: 1 })
  sim.value = {
    e, day: 0, rng: makeRng(12345),
    log: [], dead: false,
  }
  step()
}

function step() {
  const s = sim.value
  if (!s || s.dead) { stop(); return }
  const e = s.e
  const day = s.day + 1
  const jq = jieqiAt(((day - 1) % 120) + 1)
  const sm = seasonMul(jq, e.wx)
  const r = tickDay(e, { fertility: 1, seasonMul: sm, rng: s.rng, jqEl: jq.wx })
  const st = stageOf(e)
  s.day = day
  s.log.push({
    day,
    yuan: +e.yuan.toFixed(2),
    tol: +toleranceOf(e.baseWx, e.mohe).toFixed(4),
    cf: +conflictOf(e.wx).toFixed(4),
    mohe: +e.mohe.toFixed(3),
    jiji: e.jiji,
    stage: st.name,
    jq: jq.name,
    wx: e.wx.map((v) => +v.toFixed(3)),
  })
  chartTick.value++
  if (!e.alive) { s.dead = true; stop() }
  if (day >= 240) stop()
}

function play() {
  if (playing.value) return
  playing.value = true
  timer = setInterval(() => { step() }, Math.max(16, 1000 / speed.value))
}
function stop() {
  playing.value = false
  if (timer) { clearInterval(timer); timer = null }
}

const last = computed(() => sim.value?.log[sim.value.log.length - 1] || null)

// ── 2) 报表：切输入即重算 ──
const structRows = computed(() => {
  void P.tolBase; void P.tolKePenalty; void P.tolMoheGain; void P.capBase; void P.shengCap; void P.keCap
  return Object.entries(STRUCTS).map(([name, wx]) => {
    const n = wx.map((v) => v / (wx.reduce((a, b) => a + b, 0) || 1))
    const s = structureOf(n)
    return {
      name, sheng: s.sheng, ke: s.ke,
      cap: Math.round(capacityOf(n)),
      mul: +(capacityOf(n) / CONF.capBase).toFixed(2),
      cf: +conflictOf(n).toFixed(3),
      t0: +toleranceOf(n, 0).toFixed(3),
      t1: +toleranceOf(n, 1).toFixed(3),
    }
  })
})

const yearRows = computed(() => {
  void P.capBase; void P.bufferCost; void P.flowRate; void P.growGain; void P.tolBase
  return CROPS.map((c) => ({ crop: c, plan: yearPlan(c) }))
})

// ── 3) 蒙特卡洛：分块跑，实时进度 ──
const mc = reactive({ running: false, done: 0, total: 3000, rows: [], t0: 0 })

function runMC() {
  if (mc.running) return
  mc.running = true; mc.done = 0; mc.rows = []; mc.t0 = performance.now()
  const acc = {}
  for (const name of structNames) acc[name] = { dead: 0, mature: 0, jiji: 0, yuan: 0 }

  const chunk = () => {
    const CH = 25
    for (let k = 0; k < CH && mc.done < mc.total; k++) {
      const name = structNames[mc.done % structNames.length]
      const crop = { name, wx: STRUCTS[name], drift: 1, days: 60, seed: 0, price: 0 }
      const r = simulateCrop(crop, { rng: makeRng(mc.done + 1), plot: makePlot(), maxDays: 60 })
      const a = acc[name]
      if (!r.alive) a.dead++
      if (r.mature) a.mature++
      if (r.jiji) a.jiji++
      a.yuan += r.yuan
      mc.done++
    }
    if (mc.done < mc.total) {
      // 实时刷新中间结果
      mc.rows = summarise(acc)
      requestAnimationFrame(chunk)
    } else {
      mc.rows = summarise(acc)
      mc.running = false
    }
  }
  requestAnimationFrame(chunk)
}

function summarise(acc) {
  const per = mc.total / structNames.length
  return structNames.map((name) => {
    const a = acc[name]
    return {
      name,
      dead: a.dead / per,
      mature: a.mature / per,
      jiji: a.jiji / per,
      yuan: a.yuan / per,
    }
  })
}

// ── 图表 ──
const curveEl = ref(null)
const mcEl = ref(null)
let curveChart = null
let mcChart = null

function renderCurve() {
  const el = curveEl.value
  if (!el) return
  if (el.clientWidth < 20 || el.clientHeight < 20) { setTimeout(renderCurve, 80); return }
  if (!curveChart) curveChart = echarts.init(el, null, { renderer: 'canvas' })
  curveChart.resize()
  const log = sim.value?.log || []
  const x = log.map((p) => p.day)
  const series = [
    { name: '元', data: log.map((p) => p.yuan), color: '#c8a45c', yAxisIndex: 0 },
    { name: '容错', data: log.map((p) => p.tol), color: '#5fa87a', yAxisIndex: 1 },
    { name: '冲突', data: log.map((p) => p.cf), color: '#c8584f', yAxisIndex: 1 },
    { name: '磨合', data: log.map((p) => p.mohe), color: '#5a8fd6', yAxisIndex: 1 },
  ]
  curveChart.setOption({
    backgroundColor: 'transparent',
    grid: { left: 48, right: 52, top: 34, bottom: 28 },
    legend: { data: series.map((s) => s.name), textStyle: { color: '#7c8394' }, top: 4 },
    tooltip: { trigger: 'axis' },
    xAxis: { type: 'category', data: x, axisLine: { lineStyle: { color: '#242938' } }, axisLabel: { color: '#7c8394' } },
    yAxis: [
      { type: 'value', name: '元', axisLabel: { color: '#7c8394' }, splitLine: { lineStyle: { color: '#1c202b' } } },
      { type: 'value', name: '0..1', axisLabel: { color: '#7c8394' }, splitLine: { show: false } },
    ],
    series: series.map((s) => ({
      name: s.name, type: 'line', data: s.data, yAxisIndex: s.yAxisIndex,
      showSymbol: false, lineStyle: { width: s.name === '元' ? 2.2 : 1.4, color: s.color }, itemStyle: { color: s.color },
    })),
  }, true)
}

function renderMC() {
  const el = mcEl.value
  if (!el || !mc.rows.length) return
  if (el.clientWidth < 20 || el.clientHeight < 20) { setTimeout(renderMC, 80); return }
  if (!mcChart) mcChart = echarts.init(el, null, { renderer: 'canvas' })
  mcChart.resize()
  mcChart.setOption({
    backgroundColor: 'transparent',
    grid: { left: 48, right: 20, top: 34, bottom: 28 },
    legend: { textStyle: { color: '#7c8394' }, top: 4 },
    tooltip: { trigger: 'axis' },
    xAxis: { type: 'category', data: mc.rows.map((r) => r.name), axisLabel: { color: '#7c8394', rotate: 12 } },
    yAxis: [{ type: 'value', max: 1, axisLabel: { color: '#7c8394', formatter: (v) => (v * 100) + '%' }, splitLine: { lineStyle: { color: '#1c202b' } } }],
    series: [
      { name: '枯死率', type: 'bar', data: mc.rows.map((r) => +r.dead.toFixed(3)), itemStyle: { color: '#c8584f' } },
      { name: '成熟率', type: 'bar', data: mc.rows.map((r) => +r.mature.toFixed(3)), itemStyle: { color: '#5fa87a' } },
      { name: '既济率', type: 'bar', data: mc.rows.map((r) => +r.jiji.toFixed(3)), itemStyle: { color: '#5a8fd6' } },
    ],
  }, true)
}

watch(chartTick, async () => { await nextTick(); renderCurve() })
watch(mc.rows, async () => { await nextTick(); renderMC() }, { deep: true })
watch(P, () => { resetSim(); renderCurve() }, { deep: true })

onMounted(() => { resetSim(); nextTick(() => { renderCurve(); }) })
onBeforeUnmount(() => {
  stop()
  window.removeEventListener('resize', onResize)
  curveChart?.dispose(); mcChart?.dispose()
})
function onResize() { curveChart?.resize(); mcChart?.resize() }
onMounted(() => window.addEventListener('resize', onResize))

function reset() {
  P.capBase = CONF.capBase; P.shengCap = CONF.shengCap; P.keCap = CONF.keCap
  P.tolBase = CONF.tolBase; P.tolKePenalty = CONF.tolKePenalty; P.tolMoheGain = CONF.tolMoheGain
  P.flowRate = CONF.flowRate; P.growGain = CONF.growGain; P.bufferCost = CONF.bufferCost
  P.moheStep = CONF.moheStep; P.moheFlow = CONF.moheFlow; P.jieqiInject = CONF.jieqiInject; P.weijiP = CONF.weijiP
}
</script>

<template>
  <div class="app">
    <header>
      <h1>耕种推演台 <small>哲学引擎 · 实时验证</small></h1>
      <nav>
        <button :class="{ on: tab === 'timeline' }" @click="tab = 'timeline'">时间轴</button>
        <button :class="{ on: tab === 'report' }" @click="tab = 'report'">报表</button>
        <button :class="{ on: tab === 'mc' }" @click="tab = 'mc'">蒙特卡洛</button>
      </nav>
    </header>

    <div class="body">
      <aside>
        <h2>结构（本命五行）</h2>
        <div class="pills">
          <button v-for="n in structNames" :key="n" :class="{ on: n === structName }"
                  @click="structName = n; resetSim()">{{ n }}</button>
        </div>

        <h2>参数 <button class="mini" @click="reset">复位</button></h2>
        <div v-for="d in PARAM_DEFS" :key="d.key" class="param">
          <label>{{ d.label }}<b class="mono">{{ P[d.key] }}</b></label>
          <input type="range" v-model.number="P[d.key]" :min="d.min" :max="d.max" :step="d.step" />
        </div>
      </aside>

      <main>
        <!-- 时间轴 -->
        <template v-if="tab === 'timeline'">
          <div class="bar">
            <button :class="{ on: playing }" @click="playing ? stop() : play()">{{ playing ? '暂停' : '播放' }}</button>
            <button @click="step">单步</button>
            <button @click="resetSim">重置</button>
            <span class="dim">速度</span>
            <input type="range" v-model.number="speed" :min="10" :max="400" step="10" style="width:120px" />
            <span class="mono dim">{{ speed }}/s</span>
            <span class="spacer"></span>
            <span class="mono dim">第 {{ sim?.day || 0 }} 天</span>
          </div>

          <div class="stats" v-if="last">
            <div><span class="dim">元</span><b class="acc mono">{{ last.yuan }}</b></div>
            <div><span class="dim">容量</span><b class="mono">{{ Math.round(capacityOf(STRUCTS[structName])) }}</b></div>
            <div><span class="dim">容错</span><b class="ok mono">{{ last.tol }}</b></div>
            <div><span class="dim">冲突</span><b class="bad mono">{{ last.cf }}</b></div>
            <div><span class="dim">磨合</span><b class="mono">{{ last.mohe }}</b></div>
            <div><span class="dim">阶段</span><b>{{ last.stage }}</b></div>
            <div><span class="dim">节气</span><b>{{ last.jq }}</b></div>
            <div><span class="dim">既济</span><b :class="last.jiji ? 'ok' : 'dim'">{{ last.jiji ? '是' : '否' }}</b></div>
          </div>

          <div ref="curveEl" class="chart"></div>

          <div class="wx" v-if="last">
            <span v-for="(v, i) in last.wx" :key="i" class="mono">
              {{ ['木','火','土','金','水'][i] }} <b>{{ v.toFixed(3) }}</b>
            </span>
          </div>
        </template>

        <!-- 报表 -->
        <template v-else-if="tab === 'report'">
          <h2>结构 → 容量 / 容错</h2>
          <table><tbody>
            <tr><th>结构</th><th>相生边</th><th>相克边</th><th>容量</th><th>倍率</th><th>冲突量</th><th>初始容错</th><th>既济后容错</th></tr>
            <tr v-for="r in structRows" :key="r.name" :class="{ hl: r.name === structName }">
              <td>{{ r.name }}</td><td>{{ r.sheng }}</td><td>{{ r.ke }}</td>
              <td class="mono">{{ r.cap }}</td><td class="mono">×{{ r.mul }}</td>
              <td class="mono">{{ r.cf }}</td><td class="mono">{{ r.t0 }}</td><td class="mono ok">{{ r.t1 }}</td>
            </tr>
          </tbody></table>

          <h2>一年 120 天农事</h2>
          <table><tbody>
            <tr><th>作物</th><th>天数</th><th>茬数</th><th>收成</th><th>枯死</th><th>种子</th><th>收入</th><th>净利</th><th>期末地力</th></tr>
            <tr v-for="{ crop, plan } in yearRows" :key="crop.id">
              <td>{{ crop.name }} <span class="dim">{{ crop.note }}</span></td>
              <td class="mono">{{ crop.days }}</td>
              <td class="mono">{{ plan.rounds }}</td>
              <td class="mono">{{ plan.mature }}</td>
              <td class="mono" :class="plan.dead ? 'bad' : 'dim'">{{ plan.dead }}</td>
              <td class="mono">{{ plan.spent }}</td>
              <td class="mono">{{ plan.revenue }}</td>
              <td class="mono" :class="plan.profit >= 0 ? 'ok' : 'bad'">{{ plan.profit }}</td>
              <td class="mono">{{ plan.fertEnd.toFixed(2) }}</td>
            </tr>
          </tbody></table>
        </template>

        <!-- 蒙特卡洛 -->
        <template v-else>
          <div class="bar">
            <button :class="{ on: mc.running }" @click="runMC" :disabled="mc.running">
              {{ mc.running ? '运行中…' : '开始采样' }}
            </button>
            <span class="mono dim">{{ mc.done }} / {{ mc.total }}</span>
            <div class="progress"><i :style="{ width: (mc.done / mc.total * 100) + '%' }"></i></div>
          </div>
          <div ref="mcEl" class="chart"></div>
          <table><tbody>
            <tr><th>结构</th><th>枯死率</th><th>成熟率</th><th>既济率</th><th>均元</th></tr>
            <tr v-for="r in mc.rows" :key="r.name">
              <td>{{ r.name }}</td>
              <td class="mono" :class="r.dead > 0 ? 'bad' : 'dim'">{{ (r.dead * 100).toFixed(1) }}%</td>
              <td class="mono">{{ (r.mature * 100).toFixed(1) }}%</td>
              <td class="mono">{{ (r.jiji * 100).toFixed(1) }}%</td>
              <td class="mono">{{ r.yuan.toFixed(1) }}</td>
            </tr>
          </tbody></table>
        </template>
      </main>
    </div>
  </div>
</template>

<style scoped>
.app { display: flex; flex-direction: column; height: 100vh; }
header {
  display: flex; align-items: center; gap: 24px;
  padding: 12px 20px; border-bottom: 1px solid var(--line); flex: none;
}
h1 { margin: 0; font-size: 16px; font-weight: 600; }
h1 small { color: var(--dim); font-weight: 400; font-size: 12px; margin-left: 8px; }
nav { display: flex; gap: 8px; }
.body { display: flex; flex: 1; min-height: 0; }
aside {
  width: 268px; flex: none; border-right: 1px solid var(--line);
  padding: 14px; overflow-y: auto;
}
aside h2, main h2 {
  font-size: 11px; letter-spacing: 1px; color: var(--acc);
  margin: 16px 0 8px; font-weight: 600; display: flex; align-items: center; gap: 8px;
}
aside h2:first-child { margin-top: 0; }
.mini { padding: 1px 8px; font-size: 11px; }
.pills { display: flex; flex-wrap: wrap; gap: 6px; }
.pills button { padding: 4px 10px; font-size: 12px; border-radius: 14px; }
.param { margin-bottom: 9px; }
.param label { display: flex; justify-content: space-between; font-size: 11px; color: var(--dim); margin-bottom: 2px; }
.param label b { color: var(--fg); font-weight: 500; }
main { flex: 1; padding: 14px 18px; overflow-y: auto; min-width: 0; }
.bar { display: flex; align-items: center; gap: 10px; margin-bottom: 12px; }
.spacer { flex: 1; }
.progress { flex: 1; height: 8px; background: #1c202b; border-radius: 4px; overflow: hidden; }
.progress i { display: block; height: 100%; background: var(--acc); transition: width .1s linear; }
.stats {
  display: grid; grid-template-columns: repeat(8, 1fr); gap: 8px;
  margin-bottom: 12px; font-size: 12px;
}
.stats > div { background: var(--panel); border: 1px solid var(--line); border-radius: 6px; padding: 6px 8px; }
.stats .dim { display: block; font-size: 11px; }
.chart { width: 100%; height: 320px; background: var(--panel); border: 1px solid var(--line); border-radius: 6px; }
.wx { display: flex; gap: 18px; margin-top: 10px; font-size: 12px; color: var(--dim); }
.wx b { color: var(--fg); }
tr.hl td { background: #1e222c; }
</style>
