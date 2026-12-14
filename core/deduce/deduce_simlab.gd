extends RefCounted

# ── 依赖 ──────────────────────────────────────────────────────────────
const DeduceData = preload("res://core/deduce/deduce_data.gd")
const DeduceLayers = preload("res://core/deduce/deduce_layers.gd")
const DeduceOps = preload("res://core/deduce/deduce_ops.gd")

var data: DeduceData = DeduceData.new()
var layers: DeduceLayers = DeduceLayers.new()
var ops: DeduceOps = DeduceOps.new()

# ── 随机流 ────────────────────────────────────────────────────────────
var _rng_stream: Array = []
var _rng_index: int = 0

# ── 常量（从 data.rules 读取，缺省时用默认值）─────────────────────────
var WUXING: Array = []
var BAGUA: Array = []
var TIERS: Array = []
var AFFIXES: Array = []
var SUXING: Dictionary = {}
var POSITIONS: Array = []
var FORM_BY_DOM: Dictionary = {}

func _init() -> void:
	WUXING = data.rules("WUXING", ["木", "火", "土", "金", "水"])
	BAGUA = data.rules("BAGUA", ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤"])
	TIERS = data.rules("TIERS", [])
	AFFIXES = data.rules("AFFIXES", [])
	SUXING = data.rules("SUXING", {})
	POSITIONS = data.rules("POSITIONS", [])
	FORM_BY_DOM = data.rules("FORM_BY_DOM", {})

# ── 内部工具 ──────────────────────────────────────────────────────────
func _rng() -> float:
	if _rng_index < _rng_stream.size():
		var v: float = _rng_stream[_rng_index]
		_rng_index += 1
		return v
	_rng_index += 1
	return 0.5

func _clamp(x: float, lo: float, hi: float) -> float:
	return max(lo, min(hi, x))

func _norm(v: Array) -> Array:
	return layers._norm(v)

func _argmax(v: Array) -> int:
	return layers._argmax(v)

func _sum(arr: Array) -> float:
	var s: float = 0.0
	for x in arr:
		s += x
	return s

func _round(x: float) -> float:
	return ops.round4(x)

func _round_arr(arr: Array) -> Array:
	var out: Array = []
	for x in arr:
		out.append(_round(x))
	return out

func _object_values_bagua(bagua: Dictionary) -> Array:
	var out: Array = []
	for k in BAGUA:
		out.append(bagua.get(k, 0.0))
	return out

func _weighted_avg(parts: Array, field: String, n: int, wsum: float) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(0.0)
	for p in parts:
		var v: Array = p.get(field, [])
		var w: float = p.yuan / wsum
		for i in range(min(n, v.size())):
			out[i] += v[i] * w
	return out

func _max_by(parts: Array, field: String) -> Dictionary:
	var best: Dictionary = parts[0]
	for p in parts:
		if p.get(field, 0.0) > best.get(field, 0.0):
			best = p
	return best

func _affix_out(affixes: Array) -> Array:
	var out: Array = []
	for a in affixes:
		out.append({
			"id": a.id,
			"name": a.name,
			"mech": a.get("mech", ""),
		})
	return out

func _suxing_out(suxing_hits: Array) -> Array:
	var out: Array = []
	for s in suxing_hits:
		out.append({
			"id": s.id,
			"name": s.name,
			"mech": s.get("mech", ""),
			"from": s.get("from", ""),
		})
	return out

func _empty_result() -> Dictionary:
	return {
		"name": "", "outcome": "炸炉", "tier": 0, "tierName": "废",
		"yuan": 0.0, "conflict": 0.0, "entropy": 0.0, "purity": 0.0,
		"wuxing": [0.0, 0.0, 0.0, 0.0, 0.0],
		"qizhi": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"dom": "", "domQizhi": "",
		"cai": [0.0, 0.0, 0.0],
		"liuqi": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"qiqing": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"state": "solid", "sheng": 0.0, "deviation": null, "pExact": 1.0,
		"affixes": [], "suxing": [], "slots": [], "score": 0,
		"signature": "", "steps": [],
	}

# ── 主循环 ────────────────────────────────────────────────────────────
func run(participants: Array, method_id: String, env_id: String,
		opts: Dictionary = {}) -> Dictionary:
	_rng_stream = opts.get("random_stream", [])
	_rng_index = 0

	var cfg: Dictionary = data.rules("CONFIG", {})
	var envs: Dictionary = data.rules("ENVIRONMENTS", {})
	var env: Dictionary = envs.get(env_id, {})

	# ── 1. 解析参与者 ────────────────────────────────────────────────
	# 注：本版只支持凡品，material_vector 直接返回完整 part 数据。
	#     react 恒为 1，subdue 恒为 0（FORM_REACT 不需要）。
	var parts: Array = []
	for s in participants:
		var id: String
		if s is String:
			id = s
		elif s is Dictionary:
			id = s.get("mat", s.get("id", ""))
		else:
			id = str(s)
		var p: Dictionary = layers.material_vector(id)
		parts.append(p)

	if parts.is_empty():
		return _empty_result()

	# ── 2. 手法排序 ──────────────────────────────────────────────────
	var order: Array = ops.method_order(parts, method_id)
	var order0: int = order[0]

	var acc: Array = parts[order0].wuxing.duplicate()
	var accQ: Array = _object_values_bagua(parts[order0].layers.bagua)
	var conflict: float = 0.0
	var sheng_total: float = 0.0
	var purity: float = 0.0
	var prev_react: float = 1.0
	var prev_subdue: float = 0.0
	var pair_tally: Dictionary = {}

	# ── 3. 主循环 ────────────────────────────────────────────────────
	var steps: Array = []
	steps.append({
		"step": 0,
		"mat": parts[order0].name,
		"grade": parts[order0].gradeName,
		"sheng": 0,
		"ke": 0,
		"clash": 0,
		"pure": 0,
		"pairs": [],
		"acc": acc.duplicate(),
	})

	for s in range(1, order.size()):
		var p: Dictionary = parts[order[s]]
		var rel: Dictionary = ops.cross_wuxing(acc, p.wuxing, cfg, method_id)
		var nextQ: Array = _object_values_bagua(p.layers.bagua)
		var qrel: Dictionary = ops.cross_qizhi(accQ, nextQ, cfg)

		# 形态决定「能不能合」：粉最易相合，晶最难，气几乎抓不住
		var react: float = (prev_react + 1.0) / 2.0
		# 「伏」压的是烈性（克），不压药力（生）—— 这才是伏火
		var calm: float = 1.0 - ((prev_subdue + 0.0) / 2.0) * 0.85
		conflict += rel.ke * react * calm + qrel.clash * cfg.get("qizhiClash", 1.0) * calm
		sheng_total += rel.sheng * react
		purity += qrel.pure * cfg.get("qizhiPure", 1.0)
		prev_react = react
		prev_subdue = 0.0

		for q in rel.pairs:
			var label: String = q.label
			if not pair_tally.has(label):
				pair_tally[label] = {"label": label, "sign": q.sign, "value": 0.0}
			pair_tally[label].value += q.value

		# 加权混合 + 归一
		var blend: float = cfg.get("blend", 0.5)
		var blended: Array = []
		for i in range(acc.size()):
			blended.append(acc[i] * blend + p.wuxing[i] * (1.0 - blend))
		acc = _norm(ops.apply_wuxing(blended, rel, cfg))

		var blendedQ: Array = []
		for i in range(accQ.size()):
			blendedQ.append(accQ[i] * blend + nextQ[i] * (1.0 - blend))
		accQ = _norm(blendedQ)

		var step_pairs: Array = []
		for q in rel.pairs:
			step_pairs.append({"label": q.label, "value": _round(q.value)})
		var step_qpairs: Array = []
		for q in qrel.pairs:
			step_qpairs.append({"label": q.label, "value": _round(q.value)})

		steps.append({
			"step": s,
			"mat": p.name,
			"grade": p.gradeName,
			"sheng": _round(rel.sheng),
			"ke": _round(rel.ke),
			"clash": _round(qrel.clash),
			"pure": _round(qrel.pure),
			"pairs": step_pairs,
			"qpairs": step_qpairs,
			"acc": acc.duplicate(),
		})

	# ── 4. 环境与手法偏移 ────────────────────────────────────────────
	var env_bias: Array = env.get("bias", [])
	if _sum(env_bias) > 0:
		var new_acc: Array = []
		for i in range(acc.size()):
			new_acc.append(acc[i] + env_bias[i])
		acc = _norm(new_acc)

	var wuxing_shift: Array = opts.get("wuxingShift", [])
	if not wuxing_shift.is_empty():
		var new_acc2: Array = []
		for i in range(acc.size()):
			new_acc2.append(max(0.0, acc[i] + wuxing_shift[i]))
		acc = _norm(new_acc2)

	conflict *= env.get("conflictScale", 1.0)
	conflict *= opts.get("fireScatter", 1.0)
	conflict *= opts.get("conflictMul", 1.0)

	var env_element: int = env.get("element", 0)
	ops.tally_element(acc, env_element, cfg.get("envWeight", 1.0), cfg, pair_tally)

	# ── 世界位置（九宫 + 飞星）───────────────────────────────────────
	var pos: int = opts.get("pos", 1)
	var phase: int = opts.get("phase", 0)
	var local_el: int = ops.position_element(pos, phase)
	ops.tally_element(acc, local_el, cfg.get("posWeight", 1.0), cfg, pair_tally)

	var home_hits: int = 0
	for p in parts:
		if p.get("home", -1) == pos:
			home_hits += 1

	# ── 5. 十层产出 ──────────────────────────────────────────────────
	var wsum: float = 0.0
	for p in parts:
		wsum += p.yuan
	if wsum == 0.0:
		wsum = 1.0

	var cai_out: Array = _weighted_avg(parts, "cai", 3, wsum)
	var liuqi_out: Array = _weighted_avg(parts, "liuqi", 6, wsum)
	var qiqing_out: Array = _weighted_avg(parts, "qiqing", 7, wsum)
	var yang_p_out: Array = _weighted_avg(parts, "yangP", 3, wsum)

	var main_part: Dictionary = _max_by(parts, "yuan")
	var main_state: String = main_part.get("state", "solid")
	var prod_layers: Dictionary = layers.derive_layers(acc, main_state, cai_out, yang_p_out)

	# ── 关系性：只有最强的几条会留下「性」───────────────────────────
	var sorted_pairs: Array = []
	for k in pair_tally:
		sorted_pairs.append(pair_tally[k])
	sorted_pairs.sort_custom(func(a, b): return a.value > b.value)

	var cut: float = 0.0
	if sorted_pairs.size() > 0:
		cut = sorted_pairs[0].value * cfg.get("pairRatio", 1.0)
	var kept: Array = []
	var pair_keep: int = cfg.get("pairKeep", 99)
	for p in sorted_pairs:
		if kept.size() >= pair_keep:
			break
		if p.value >= cut:
			kept.append(p)

	var sheng_set: Array = []
	var ke_set: Array = []
	for p in kept:
		if p.sign > 0:
			sheng_set.append(p.label)
		else:
			ke_set.append(p.label)

	# ── 6. 判段 ──────────────────────────────────────────────────────
	var tol: float = env.get("tolerance", 0.0)
	var mutate_t: float = cfg.get("mutateThreshold", 0.5) + tol
	var fail_t: float = cfg.get("failThreshold", 0.5) + tol

	var outcome: String = "成器"
	if conflict >= fail_t:
		outcome = "炸炉"
	elif conflict >= mutate_t:
		outcome = "变异"

	# ── 7. 元气 ──────────────────────────────────────────────────────
	var base_yuan: float = 0.0
	for p in parts:
		base_yuan += p.yuan
	base_yuan /= parts.size()
	var home_bonus: float = home_hits * 0.05
	var yuan: float = 0.0
	if outcome == "炸炉":
		yuan = 0.0
	else:
		yuan = _clamp(
			base_yuan + sheng_total * 0.10 + purity - conflict * 0.16 + home_bonus,
			0.05, 1.0)

	var tier: int = 0
	if outcome != "炸炉":
		for t in TIERS:
			if yuan >= t.min:
				tier = t.tier

	# ── 8. 词条 ──────────────────────────────────────────────────────
	var entropy: float = ops.shannon(acc)

	var f: Dictionary = {
		"dom": WUXING[_argmax(acc)],
		"entropy": entropy,
		"conflict": conflict,
		"yuan": yuan,
		"sheng": sheng_set,
		"ke": ke_set,
		"outcome": outcome,
		"mutateT": mutate_t,
		"failT": fail_t,
	}

	var affixes_all: Array = []
	if outcome != "炸炉":
		for a in AFFIXES:
			# 按 cond 数据判定：优先使用 Callable，其次尝试简单字典匹配
			var cond = a.get("cond", a.get("test", null))
			if cond is Callable:
				if cond.call(f):
					affixes_all.append(a)
			elif cond is Dictionary:
				if _eval_cond(cond, f):
					affixes_all.append(a)
			else:
				# 没有条件则默认通过（与 JS 中 test 总是存在不同，此处容错）
				affixes_all.append(a)

	var affix_pool: Array = opts.get("affixPool", [])
	var affixes: Array = []
	if not affix_pool.is_empty():
		for a in affixes_all:
			if a.id in affix_pool:
				affixes.append(a)
	else:
		affixes = affixes_all

	# ── 9. 宿性 ──────────────────────────────────────────────────────
	var by_yuan: Array = parts.duplicate()
	by_yuan.sort_custom(func(a, b): return a.yuan > b.yuan)

	var total_yuan: float = 0.0
	for p in parts:
		total_yuan += p.yuan
	if total_yuan == 0.0:
		total_yuan = 1.0

	var suxing_hits: Array = []
	for i in range(by_yuan.size()):
		var p: Dictionary = by_yuan[i]
		var share: float = p.yuan / total_yuan
		# 第一名必出，其余按元气占比概率出
		var include: bool = (i == 0) or (_rng() < share * 0.85)
		if include:
			var sx_list = p.get("suxingList", [p.get("suxing", "")])
			for sx_id in sx_list:
				var sx = SUXING.get(sx_id, null)
				if sx != null:
					var already: bool = false
					for x in suxing_hits:
						if x.id == sx.id:
							already = true
							break
					if not already:
						var hit: Dictionary = sx.duplicate()
						hit["from"] = p.name
						suxing_hits.append(hit)

	# fireSuxing 本版不做（跳过）

	# ── 10. 天意 ─────────────────────────────────────────────────────
	var weird_count: int = 0
	for p in parts:
		if p.get("weird", 0) > 0:
			weird_count += 1

	var edge_dist: float = min(
		abs(conflict - fail_t), abs(conflict - mutate_t))
	var sigma: float = cfg.get("uneaseSigma", 1.0)
	var unease_amp: float = cfg.get("uneaseAmp", 0.0)
	var unease_weird: float = cfg.get("uneaseWeird", 0.0)
	var unease: float = unease_amp * exp(
		-(edge_dist * edge_dist) / (2.0 * sigma * sigma)) + unease_weird * weird_count
	var instability: float = _clamp(unease, 0.0, 0.95)
	var luck_cap: float = cfg.get("luckCap", 0.9999)
	var p_exact: float = min(luck_cap, 1.0 - instability)
	var roll: float = _rng()
	var deviation = null

	if roll >= p_exact:
		var bad_chance: float = 0.5 + (conflict / fail_t) * 0.3
		var bad: bool = _rng() < bad_chance
		if bad:
			if outcome == "成器":
				outcome = "变异"
				deviation = "气机走偏，成了异品"
			elif outcome == "变异" and tier > 2:
				tier -= 1
				deviation = "气机走偏，品阶落了一档"
			else:
				outcome = "炸炉"
				tier = 0
				yuan = 0.0
				deviation = "最后关头气机散了 —— 天意"
			if outcome != "成器" and affixes.size() > 0:
				affixes.pop_back()
		else:
			if outcome == "炸炉":
				outcome = "变异"
				tier = 2
				deviation = "本该炸的，却被一缕气救了回来"
			elif tier < 5:
				tier += 1
				deviation = "得了意外之喜，品阶上了一档"
			else:
				deviation = "诸事已极，只余一线不定"

	# 宿性最后合并（炸炉则无效）
	var final_suxing: Array = []
	if outcome != "炸炉":
		final_suxing = suxing_hits

	# ── 11. 命名 ─────────────────────────────────────────────────────
	var main: Dictionary = by_yuan[0]
	var dom_idx: int = _argmax(acc)
	var dom_name: String = WUXING[dom_idx]
	var form_map: Dictionary = opts.get("formMap", {})
	var form: String = form_map.get(dom_name, FORM_BY_DOM.get(dom_name, "物"))

	var tier_def: Dictionary = {}
	for t in TIERS:
		if t.tier == tier:
			tier_def = t
			break
	var tier_name: String = tier_def.get("name", "废")

	var name: String = ""
	if outcome == "炸炉":
		name = "废料·" + main.name
	elif affixes.size() > 0:
		var affix_names: Array = []
		for i in range(min(2, affixes.size())):
			affix_names.append(affixes[i].name)
		name = "".join(affix_names) + "·" + main.name + form
	else:
		name = tier_name + main.name + form

	# ── 12. 签名与评分 ──────────────────────────────────────────────
	var affix_ids: Array = []
	for a in affixes:
		affix_ids.append(a.id)
	affix_ids.sort()

	var suxing_ids: Array = []
	for s in final_suxing:
		suxing_ids.append(s.id)
	suxing_ids.sort()

	var signature: String = "%s|%d|%s|%s" % [
		outcome, tier, ",".join(affix_ids), ",".join(suxing_ids)]

	var score: int = 0
	if outcome == "炸炉":
		score = 0
	else:
		score = tier * 10 + min(affixes.size() + final_suxing.size(), 6) * 3 \
			+ (2 if outcome == "变异" else 0)

	# ── 13. 组装返回 ────────────────────────────────────────────────
	var domQizhi: String = BAGUA[_argmax(accQ)]

	var slots: Array = layers.to_slots({
		"yuan": yuan,
		"cai": cai_out,
		"liuqi": liuqi_out,
		"qiqing": qiqing_out,
		"layers": prod_layers,
	})

	var parts_out: Array = []
	for p in parts:
		parts_out.append({
			"name": p.name,
			"gradeName": p.gradeName,
			"yuan": _round(p.yuan),
			"wuxing": _round_arr(p.wuxing),
			"qizhi": _round_arr(p.qizhi),
			"home": p.get("home", -1),
		})

	var pos_name: String = ""
	if pos - 1 < POSITIONS.size():
		pos_name = POSITIONS[pos - 1].name

	var local_element_name: String = ""
	if local_el < WUXING.size():
		local_element_name = WUXING[local_el]

	var result: Dictionary = {
		"name": name,
		"outcome": outcome,
		"tier": tier,
		"tierName": tier_name,
		"yuan": _round(yuan),
		"conflict": _round(conflict),
		"entropy": _round(entropy),
		"purity": _round(purity),
		"wuxing": _round_arr(acc),
		"qizhi": _round_arr(accQ),
		"dom": dom_name,
		"domQizhi": domQizhi,
		"cai": _round_arr(cai_out),
		"liuqi": _round_arr(liuqi_out),
		"qiqing": _round_arr(qiqing_out),
		"state": main_state,
		"four": prod_layers.sixiangMain,
		"baguaMain": prod_layers.baguaMain,
		"gan": prod_layers.gan,
		"gong": prod_layers.gong,
		"slots": slots,
		"affixes": _affix_out(affixes),
		"suxing": _suxing_out(final_suxing),
		"steps": steps,
		"sheng": _round(sheng_total),
		"shengPairs": sheng_set,
		"kePairs": ke_set,
		"signature": signature,
		"score": score,
		"method": opts.get("method_name", method_id),
		"env": env.get("name", env_id),
		"pos": pos,
		"posName": pos_name,
		"phase": phase,
		"localElement": local_element_name,
		"homeHits": home_hits,
		"deviation": deviation,
		"pExact": _round(p_exact),
		"parts": parts_out,
	}
	return result

# ── 简单条件求值（当 cond 为字典时使用）──────────────────────────────
func _eval_cond(cond: Dictionary, f: Dictionary) -> bool:
	for key in cond:
		var val = cond[key]
		if key == "dom":
			if f.dom != val:
				return false
		elif key == "entropy_gt":
			if f.entropy <= val:
				return false
		elif key == "entropy_lt":
			if f.entropy >= val:
				return false
		elif key == "conflict_gt":
			if f.conflict <= val:
				return false
		elif key == "conflict_lt":
			if f.conflict >= val:
				return false
		elif key == "yuan_gt":
			if f.yuan <= val:
				return false
		elif key == "yuan_lt":
			if f.yuan >= val:
				return false
		elif key == "outcome":
			if f.outcome != val:
				return false
		elif key == "sheng_has":
			if not (val in f.sheng):
				return false
		elif key == "ke_has":
			if not (val in f.ke):
				return false
		else:
			return false
	return true
