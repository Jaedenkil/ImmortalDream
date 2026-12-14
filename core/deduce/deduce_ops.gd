# gdlint: disable=max-returns
## 作用：移植 JS 推演引擎的数值原语，提供五行、气数、八卦等基础计算函数。
## 大白话：把推演里常用的数学计算（归一化、熵、生克、气数、排序）原样搬过来。
## 上游：core/deduce/deduce_data.gd、core/deduce/deduce_layers.gd。
## 下游：推演层与规则计算。

extends RefCounted

const BAGUA_PAIRS = [[0, 7], [1, 6], [2, 5], [3, 4]]

var data = preload("res://core/deduce/deduce_data.gd").new()
var layers = preload("res://core/deduce/deduce_layers.gd").new()


func shannon(v: Array) -> float:
	var pos = []
	for x in v:
		if float(x) > 0.0:
			pos.append(float(x))
	var p = _norm(pos)
	if p.size() <= 1:
		return 0.0
	var h = 0.0
	for x in p:
		h -= float(x) * log(float(x))
	return h / log(5.0)


func cross_wuxing(acc: Array, next: Array, cfg: Dictionary, method_id: String) -> Dictionary:
	var k_table = data.rules("K", [])
	var wuxing_names = data.rules("WUXING", [])
	var sheng = 0.0
	var ke = 0.0
	var pairs = []
	var rel_strength = float(cfg.get("relationStrength", 1.0))
	var pair_min = float(cfg.get("pairTraceMin", 0.0))
	for i in range(5):
		if float(acc[i]) < 1e-12 and float(next[i]) < 1e-12:
			continue
		for j in range(5):
			var k = 0
			if k_table.size() > i and k_table[i] is Array and (k_table[i] as Array).size() > j:
				k = int(k_table[i][j])
			if k == 0:
				continue
			var w = 1.0
			if method_id != "":
				w = method_weight(i, j, method_id)
			var co = (float(acc[i]) * float(next[j]) + float(next[i]) * float(acc[j])) * rel_strength * w
			if co < 1e-12:
				continue
			if k > 0:
				sheng += co
			else:
				ke += co
			if co >= pair_min:
				var wi = ""
				if wuxing_names.size() > i:
					wi = str(wuxing_names[i])
				var wj = ""
				if wuxing_names.size() > j:
					wj = str(wuxing_names[j])
				var label = ""
				if k > 0:
					label = wi + "生" + wj
				else:
					label = wi + "克" + wj
				pairs.append({
					"i": i,
					"j": j,
					"value": co,
					"sign": k,
					"label": label,
					"_idx": pairs.size()
				})
	pairs.sort_custom(func(a, b):
		if a["value"] == b["value"]:
			return a["_idx"] < b["_idx"]
		return a["value"] > b["value"]
	)
	var out_pairs = []
	for p in pairs:
		out_pairs.append({
			"i": p["i"],
			"j": p["j"],
			"value": p["value"],
			"sign": p["sign"],
			"label": p["label"]
		})
	return {"sheng": sheng, "ke": ke, "pairs": out_pairs}


func apply_wuxing(v: Array, rel: Dictionary, cfg: Dictionary) -> Array:
	var out = v.duplicate()
	var sheng_gain = float(cfg.get("shengGain", 0.0))
	var ke_suppress = float(cfg.get("keSuppress", 0.0))
	for p in rel["pairs"]:
		var j = int(p["j"])
		if int(p["sign"]) > 0:
			out[j] = float(out[j]) + sheng_gain * float(p["value"])
		else:
			out[j] = float(out[j]) - ke_suppress * float(p["value"])
	for i in range(5):
		if float(out[i]) < 0.0:
			out[i] = 0.0
	return out


func cross_qizhi(acc_q: Array, next_q: Array, cfg: Dictionary) -> Dictionary:
	var bagua_names = data.rules("BAGUA", [])
	var clash = 0.0
	var pure = 0.0
	var pairs = []
	var qizhi_weight = float(cfg.get("qizhiWeight", 1.0))
	for pair in BAGUA_PAIRS:
		var a = int(pair[0])
		var b = int(pair[1])
		var co = (float(acc_q[a]) * float(next_q[b]) + float(acc_q[b]) * float(next_q[a])) * qizhi_weight
		if co > 1e-12:
			clash += co
			if co >= 0.02:
				var ba = ""
				if bagua_names.size() > a:
					ba = str(bagua_names[a])
				var bb = ""
				if bagua_names.size() > b:
					bb = str(bagua_names[b])
				pairs.append({
					"label": ba + "↔" + bb,
					"value": round4(co),
					"_idx": pairs.size()
				})
	for i in range(8):
		pure += float(acc_q[i]) * float(next_q[i])
	pairs.sort_custom(func(a, b):
		if a["value"] == b["value"]:
			return a["_idx"] < b["_idx"]
		return a["value"] > b["value"]
	)
	var out_pairs = []
	for p in pairs:
		out_pairs.append({"label": p["label"], "value": p["value"]})
	return {"clash": clash, "pure": pure, "pairs": out_pairs}


func tally_element(acc: Array, element: int, weight: float, cfg: Dictionary, tally: Dictionary) -> void:
	if element < 0 or element >= 5 or weight <= 0.0:
		return
	var unit = [0, 0, 0, 0, 0]
	unit[element] = 1
	var new_cfg = cfg.duplicate()
	new_cfg["relationStrength"] = weight
	var rel = cross_wuxing(acc, unit, new_cfg, "")
	for q in rel["pairs"]:
		var label = q["label"]
		if not tally.has(label):
			tally[label] = {"label": label, "sign": q["sign"], "value": 0.0}
		var cur = tally[label]
		cur["value"] = float(cur["value"]) + float(q["value"])
		tally[label] = cur


func position_element(gong: int, phase: int = 0) -> int:
	var idx = ((gong - 1 + phase) % 9 + 9) % 9
	var positions = data.rules("POSITIONS", [])
	return int(positions[idx]["element"])


func method_order(parts: Array, method_id: String) -> Array:
	var n = parts.size()
	var identity = range(n)
	if method_id == "":
		return identity
	var methods = data.rules("METHODS", {})
	if not methods.has(method_id):
		return identity
	var m = methods[method_id]
	if not m.has("order"):
		return identity
	var order = m["order"]
	if not (order is Dictionary):
		return identity
	var kind = str(order.get("kind", ""))
	if kind == "":
		return identity
	var desc = bool(order.get("desc", true))
	if kind.begins_with("wuxing"):
		var seq = order.get("seq", order.get("order", order.get("value", null)))
		if seq is Array and seq.size() > 0:
			var seq_map = {}
			for idx in range(seq.size()):
				seq_map[int(seq[idx])] = idx
			var res = _sort_by(parts, func(p): return seq_map.get(int(p.get("wuxing", 0)), 999), true)
			if bool(order.get("reverse", false)):
				res.reverse()
			return res
		else:
			return _sort_by(parts, func(p): return int(p.get("wuxing", 0)), desc)
	if kind == "alternate":
		return _alternate_indices(n)
	if kind == "reverse":
		var out = []
		for i in range(n - 1, -1, -1):
			out.append(i)
		return out
	if kind == "position":
		return _sort_by(parts, func(p): return int(p.get("position", p.get("pos", 0))), desc)
	if kind == "score":
		var key = str(order.get("key", "score"))
		return _sort_by(parts, func(p): return float(p.get(key, 0.0)), desc)
	if kind == "custom":
		var scores = order.get("scores", [])
		if scores is Array and scores.size() == n:
			var items = []
			for i in range(n):
				items.append({"i": i, "s": float(scores[i])})
			items.sort_custom(func(a, b):
				if a["s"] == b["s"]:
					return a["i"] < b["i"]
				return a["s"] > b["s"]
			)
			var out = []
			for x in items:
				out.append(x["i"])
			return out
		return identity
	return _sort_by(parts, func(p): return float(p.get(kind, 0.0)), desc)


func method_weight(i: int, j: int, method_id: String) -> float:
	if method_id == "":
		return 1.0
	var methods = data.rules("METHODS", {})
	if not methods.has(method_id):
		return 1.0
	var m = methods[method_id]
	if not m.has("weight"):
		return 1.0
	var w = m["weight"]
	if w is Dictionary and w.has("rules"):
		return _eval_weight_rules(i, j, w["rules"])
	return _eval_weight_rules(i, j, w)


func round4(x: float) -> float:
	return floor(x * 10000.0 + 0.5) / 10000.0


func _norm(v: Array) -> Array:
	var s = 0.0
	for x in v:
		s += float(x)
	if s > 1e-9:
		var out = []
		for x in v:
			out.append(float(x) / s)
		return out
	return v.duplicate()


func _sort_by(parts: Array, score: Callable, desc: bool = true) -> Array:
	var items = []
	for i in range(parts.size()):
		items.append({"i": i, "s": score.call(parts[i])})
	items.sort_custom(func(a, b):
		if a["s"] == b["s"]:
			return a["i"] < b["i"]
		if desc:
			return a["s"] > b["s"]
		else:
			return a["s"] < b["s"]
	)
	var out = []
	for x in items:
		out.append(x["i"])
	return out


func _alternate_indices(n: int) -> Array:
	var idx = range(n)
	var out = []
	var lo = 0
	var hi = n - 1
	var take_head = true
	while lo <= hi:
		if take_head:
			out.append(idx[lo])
			lo += 1
		else:
			out.append(idx[hi])
			hi -= 1
		take_head = not take_head
	return out


func _eval_weight_rules(i: int, j: int, rules: Variant) -> float:
	if rules == null:
		return 1.0
	if rules is Array:
		var arr = rules as Array
		if arr.is_empty():
			return 1.0
		if arr.size() == 5 and arr[0] is Array and (arr[0] as Array).size() == 5:
			return float(arr[i][j])
		for rule in arr:
			var r = _match_weight_rule(i, j, rule)
			if r != null:
				return float(r)
		return 1.0
	if rules is Dictionary:
		var d = rules as Dictionary
		var keys = [
			str(i) + "," + str(j),
			str(i) + "-" + str(j),
			str(i) + "_" + str(j),
			"%d,%d" % [i, j],
			"%d-%d" % [i, j],
			"%d_%d" % [i, j]
		]
		for k in keys:
			if d.has(k):
				return float(d[k])
		if d.has(str(i)) and d[str(i)] is Dictionary:
			var sub = d[str(i)] as Dictionary
			if sub.has(str(j)):
				return float(sub[str(j)])
		var k_table = data.rules("K", [])
		var sign = 0
		if k_table.size() > i and k_table[i] is Array and (k_table[i] as Array).size() > j:
			sign = int(k_table[i][j])
		if sign > 0:
			for key in ["sheng", "生", "generating"]:
				if d.has(key):
					return float(d[key])
		if sign < 0:
			for key in ["ke", "克", "controlling"]:
				if d.has(key):
					return float(d[key])
		if d.has("default"):
			return float(d["default"])
		return 1.0
	if rules is float or rules is int:
		return float(rules)
	return 1.0


func _match_weight_rule(i: int, j: int, rule: Variant) -> Variant:
	if rule is Array:
		var a = rule as Array
		if a.size() >= 3:
			if int(a[0]) == i and int(a[1]) == j:
				return float(a[2])
		return null
	if rule is Dictionary:
		var d = rule as Dictionary
		var pair = d.get("pair", d.get("ij", null))
		if pair is Array and (pair as Array).size() >= 2:
			var pa = pair as Array
			if int(pa[0]) == i and int(pa[1]) == j:
				return _get_weight_value(d)
		var ri = d.get("i", d.get("from", d.get("a", d.get("src", d.get("x", null)))))
		var rj = d.get("j", d.get("to", d.get("b", d.get("dst", d.get("y", null)))))
		if ri != null and rj != null:
			if int(ri) == i and int(rj) == j:
				return _get_weight_value(d)
		if d.has("when"):
			var when = str(d["when"])
			var k_table = data.rules("K", [])
			var sign = 0
			if k_table.size() > i and k_table[i] is Array and (k_table[i] as Array).size() > j:
				sign = int(k_table[i][j])
			if (when == "sheng" or when == "生") and sign > 0:
				return _get_weight_value(d)
			if (when == "ke" or when == "克") and sign < 0:
				return _get_weight_value(d)
		if d.has("sign"):
			var k_table = data.rules("K", [])
			var sign = 0
			if k_table.size() > i and k_table[i] is Array and (k_table[i] as Array).size() > j:
				sign = int(k_table[i][j])
			if sign == int(d["sign"]):
				return _get_weight_value(d)
		return null
	return null


func _get_weight_value(d: Dictionary) -> float:
	for key in ["w", "weight", "value", "factor", "mul", "v", "val"]:
		if d.has(key):
			return float(d[key])
	if d.has("default"):
		return float(d["default"])
	return 1.0
