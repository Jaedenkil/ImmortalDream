## 作用：从材料基础数据推导分层（阴阳、四象、八卦、宫、干、主位）并生成 55 槽向量
## 大白话：算出一个材料的各项比例特征，再按固定槽位铺成数组
## 上游：core/deduce/deduce_data.gd（rules.json / materials.json）
## 下游：推演调度、打包序列化
extends RefCounted

var data = preload("res://core/deduce/deduce_data.gd").new()

func _norm(v: Array) -> Array:
	var s := 0.0
	for x in v:
		s += float(x)
	var out: Array = []
	if s > 1e-9:
		for x in v:
			out.append(float(x) / s)
	else:
		for x in v:
			out.append(float(x))
	return out

func _clamp01(x: float) -> float:
	return max(0.0, min(1.0, x))

func _argmax(v: Array) -> int:
	var m := 0
	for i in range(1, v.size()):
		if float(v[i]) > float(v[m]):
			m = i
	return m

func _r4(x: float) -> float:
	return round(x * 10000.0) / 10000.0

func derive_layers(wuxing: Array, state: String, cai: Array, yang_p: Array) -> Dictionary:
	var w := _norm(wuxing)
	var body_yang := float(w[0]) + float(w[1])

	var sy = data.rules("STATE_YANG", {})
	var use_yang := 0.5
	if sy is Dictionary and sy.has(state):
		use_yang = float(sy[state])

	var yang := body_yang * 0.6 + use_yang * 0.4

	# sixiang 顺序：太阳 / 少阴 / 少阳 / 太阴
	var sixiang_values := [
		body_yang * use_yang,
		(1.0 - body_yang) * use_yang,
		body_yang * (1.0 - use_yang),
		(1.0 - body_yang) * (1.0 - use_yang),
	]
	var sixiang_order = data.rules("SIXIANG", ["太阳", "少阴", "少阳", "太阴"])
	if not (sixiang_order is Array) or sixiang_order.size() != 4:
		sixiang_order = ["太阳", "少阴", "少阳", "太阴"]
	var sixiang := {}
	for i in range(4):
		sixiang[sixiang_order[i]] = sixiang_values[i]
	var sixiang_main: String = str(sixiang_order[_argmax(sixiang_values)])

	# bagua 顺序：乾 / 兑 / 离 / 震 / 巽 / 坎 / 艮 / 坤
	var pt := float(yang_p[0])
	var pd := float(yang_p[1])
	var ph := float(yang_p[2])
	var bagua_values := [
		pd * ph * pt,
		pd * ph * (1.0 - pt),
		pd * (1.0 - ph) * pt,
		pd * (1.0 - ph) * (1.0 - pt),
		(1.0 - pd) * ph * pt,
		(1.0 - pd) * ph * (1.0 - pt),
		(1.0 - pd) * (1.0 - ph) * pt,
		(1.0 - pd) * (1.0 - ph) * (1.0 - pt),
	]
	var bagua_order = data.rules("BAGUA", ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤"])
	if not (bagua_order is Array) or bagua_order.size() != 8:
		bagua_order = ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤"]
	var bagua := {}
	for i in range(8):
		bagua[bagua_order[i]] = bagua_values[i]
	var bagua_main: String = str(bagua_order[_argmax(bagua_values)])

	var dom := _argmax(w)
	var is_yang := body_yang >= 0.5

	var gong_by = data.rules("GONG_BY", [])
	var gan_arr = data.rules("GAN", [])
	var gong: Variant = 0
	var gan: Variant = ""
	if gong_by is Array and dom < gong_by.size():
		var pair = gong_by[dom]
		if pair is Array and pair.size() >= 2:
			gong = pair[0] if is_yang else pair[1]
	if gan_arr is Array and dom < gan_arr.size():
		var pair2 = gan_arr[dom]
		if pair2 is Array and pair2.size() >= 2:
			gan = pair2[0] if is_yang else pair2[1]

	return {
		"wuxing": w,
		"state": state,
		"yinyang": [1.0 - yang, yang],
		"bodyYang": body_yang,
		"useYang": use_yang,
		"cai": cai,
		"sixiang": sixiang,
		"sixiangMain": sixiang_main,
		"bagua": bagua,
		"baguaMain": bagua_main,
		"gong": gong,
		"gan": gan,
		"dom": dom,
		"isYang": is_yang,
	}

func to_slots(item: Dictionary) -> Array:
	var s: Array = []
	s.resize(55)
	for i in range(55):
		s[i] = 0.0
	var off: Array = data.LAYER_OFFSET

	var layers: Dictionary = item["layers"]
	var yy: Array = layers["yinyang"]
	# item.cai 上不存在时退回到 layers.cai（material_vector 会把 cai 放在 layers 里）
	var cai: Array = item.get("cai", layers.get("cai", [0.0, 0.0, 0.0]))

	s[int(off[1]) + 0] = _r4(_clamp01(float(item.get("yuan", 0.0))))
	s[int(off[2]) + 0] = _r4(_clamp01(float(yy[0])))
	s[int(off[2]) + 1] = _r4(_clamp01(float(yy[1])))
	for i in range(3):
		var v: float = float(cai[i]) if i < cai.size() else 0.0
		s[int(off[3]) + i] = _r4(_clamp01(v))

	var sixiang_order = data.rules("SIXIANG", ["太阳", "少阴", "少阳", "太阴"])
	if not (sixiang_order is Array) or sixiang_order.size() != 4:
		sixiang_order = ["太阳", "少阴", "少阳", "太阴"]
	var sixiang: Dictionary = layers["sixiang"]
	for i in range(4):
		s[int(off[4]) + i] = _r4(_clamp01(float(sixiang[sixiang_order[i]])))

	var wuxing: Array = layers["wuxing"]
	for i in range(5):
		s[int(off[5]) + i] = _r4(_clamp01(float(wuxing[i])))

	var liuqi: Array = item.get("liuqi", [])
	for i in range(6):
		s[int(off[6]) + i] = _r4(_clamp01(float(liuqi[i])))

	var qiqing: Array = item.get("qiqing", [])
	for i in range(7):
		s[int(off[7]) + i] = _r4(_clamp01(float(qiqing[i])))

	var bagua_order = data.rules("BAGUA", ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤"])
	if not (bagua_order is Array) or bagua_order.size() != 8:
		bagua_order = ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤"]
	var bagua: Dictionary = layers["bagua"]
	for i in range(8):
		s[int(off[8]) + i] = _r4(_clamp01(float(bagua[bagua_order[i]])))

	s[int(off[9]) + (int(layers["gong"]) - 1)] = 1.0

	var dom: int = int(layers["dom"])
	var is_yang_flag: bool = bool(layers["isYang"])
	s[int(off[10]) + dom * 2 + (0 if is_yang_flag else 1)] = 1.0

	return s

func material_vector(mat_id: String) -> Dictionary:
	var base: Dictionary = data.material(mat_id)
	if base.is_empty():
		push_warning("deduce_layers: 未知材料 id " + mat_id)
		return {}

	var wuxing_arr: Array = base.get("wuxing", [])
	var state_str: String = str(base.get("state", ""))
	var cai_arr: Array = base.get("cai", [])
	var yang_p_arr: Array = base.get("yangP", [])

	var w := _norm(wuxing_arr)
	var layers := derive_layers(w, state_str, cai_arr, yang_p_arr)

	var liuqi_src: Array = base.get("liuqi", [])
	var qiqing_src: Array = base.get("qiqing", [])

	return {
		"yuan": float(base.get("yuan", 0.0)) * 1.0,
		"wuxing": layers["wuxing"],
		"liuqi": liuqi_src.duplicate(),
		"qiqing": qiqing_src.duplicate(),
		"layers": layers,
	}
