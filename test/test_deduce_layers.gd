extends GdUnitTestSuite
##
## 作用：验证 core/deduce/deduce_layers.gd 相对 JS 原版的移植保真度。
## 大白话：拿原版跑出的 17 份标准答案逐格对答案，错一格就喊出「哪个材料、哪个字段、
##         期望多少、实际多少」。
## 上游：res://test/fixtures/deduce_reference.json（只读，JS 原版生成）。
## 下游：deduce_layers.gd 的 material_vector() / to_slots()。

const LAYERS = preload("res://core/deduce/deduce_layers.gd")
const FIXTURE_PATH := "res://test/fixtures/deduce_reference.json"

const SLOT_COUNT := 55
const SIXIANG_KEYS := ["太阳", "少阴", "少阳", "太阴"]
const BAGUA_KEYS := ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤"]

var _lv = null


func before_test() -> void:
	_lv = LAYERS.new()


func after_test() -> void:
	# deduce_layers 是 RefCounted，交给引用计数回收，不要手动 free()
	_lv = null


# ------------------------------------------------------------------ 夹具读取

## 作用：读取夹具 JSON，返回其中的 cases 数组。
## 大白话：把标准答案卷翻开，抽出一叠答题卡；翻不开就大声报错，不装没事。
## 上游：FIXTURE_PATH。
## 下游：三个测试用例。
func _load_cases() -> Array:
	if not FileAccess.file_exists(FIXTURE_PATH):
		push_error("夹具文件不存在：" + FIXTURE_PATH)
		return []
	var file := FileAccess.open(FIXTURE_PATH, FileAccess.READ)
	if file == null:
		push_error("夹具文件无法打开：" + FIXTURE_PATH)
		return []
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("夹具 JSON 解析失败：" + FIXTURE_PATH)
		return []
	var root: Dictionary = parsed
	var raw_cases: Variant = root.get("cases", [])
	if typeof(raw_cases) != TYPE_ARRAY:
		push_error("夹具 cases 字段不是数组：" + FIXTURE_PATH)
		return []
	var result: Array = raw_cases
	return result


## 作用：带容差的浮点比较。
## 大白话：两个小数差得比头发丝（0.0001）还近，就算一样。
## 上游：夹具期望值与 material_vector()/to_slots() 的实测值。
## 下游：所有浮点断言。
func _near(a: float, b: float, tol: float = 0.0001) -> bool:
	return absf(a - b) <= tol


# ------------------------------------------------------------------ 断言辅助

## 作用：带自定义失败信息的布尔断言。
## 大白话：这一句负责「喊出来」——把材料名、字段名、期望值、实际值都念一遍。
## 上游：所有 _check_* 辅助。
## 下游：gdUnit4 的 assert_bool。
func _check_true(ok: bool, msg: String) -> void:
	var assertion := assert_bool(ok)
	assertion.override_failure_message(msg)
	assertion.is_true()


func _check_float(label: String, mat: String, expected: float, actual: float) -> void:
	var msg := "%s.%s 不符：期望 %.6f，实际 %.6f" % [mat, label, expected, actual]
	_check_true(_near(expected, actual), msg)


func _check_int(label: String, mat: String, expected: int, actual: int) -> void:
	var msg := "%s.%s 不符：期望 %d，实际 %d" % [mat, label, expected, actual]
	_check_true(expected == actual, msg)


func _check_str(label: String, mat: String, expected: String, actual: String) -> void:
	var msg := "%s.%s 不符：期望 %s，实际 %s" % [mat, label, expected, actual]
	_check_true(expected == actual, msg)


func _check_bool(label: String, mat: String, expected: bool, actual: bool) -> void:
	var msg := "%s.%s 不符：期望 %s，实际 %s" % [mat, label, str(expected), str(actual)]
	_check_true(expected == actual, msg)


func _check_float_array(label: String, mat: String, expected: Array, actual) -> void:
	if typeof(actual) != TYPE_ARRAY:
		_check_true(false, "%s.%s 类型错误：期望 Array，实际 %s" % [mat, label, str(actual)])
		return
	var arr: Array = actual
	if arr.size() != expected.size():
		var msg := "%s.%s 长度不符：期望 %d，实际 %d" % [mat, label, expected.size(), arr.size()]
		_check_true(false, msg)
		return
	for i in expected.size():
		_check_float("%s[%d]" % [label, i], mat, float(expected[i]), float(arr[i]))


func _check_dict_floats(label: String, mat: String, keys: Array,
		ref_dict: Dictionary, act_dict: Dictionary) -> void:
	for key in keys:
		var k := str(key)
		if not act_dict.has(k):
			_check_true(false, "%s.%s 缺少键 %s" % [mat, label, k])
			continue
		_check_float("%s[%s]" % [label, k], mat, float(ref_dict.get(k, 0.0)),
			float(act_dict[k]))


# ------------------------------------------------------------------ 核心用例

## 作用：逐材料、逐字段比对 material_vector()/to_slots() 与 JS 原版夹具。
## 大白话：17 份标准答案一份一份对，哪格不对就点名。
## 上游：_load_cases() + LAYERS.material_vector()/to_slots()。
## 下游：无（测试终点）。
func test_all_materials_match_reference() -> void:
	var cases := _load_cases()
	if cases.is_empty():
		_check_true(false, "夹具缺失或为空：" + FIXTURE_PATH)
		return
	for ref_case in cases:
		var mat := str(ref_case.get("mat", ""))
		var v: Dictionary = _lv.material_vector(mat)
		if v.is_empty():
			_check_true(false, "%s：material_vector 返回空字典，期望有数据" % mat)
			continue

		# ---- 顶层字段 ----
		_check_float("yuan", mat, float(ref_case.get("yuan", 0.0)),
			float(v.get("yuan", 0.0)))
		_check_float_array("wuxing", mat, ref_case.get("wuxing", []), v.get("wuxing", []))
		_check_float_array("liuqi", mat, ref_case.get("liuqi", []), v.get("liuqi", []))
		_check_float_array("qiqing", mat, ref_case.get("qiqing", []), v.get("qiqing", []))

		# ---- layers 标量 ----
		var ref_layers: Dictionary = ref_case.get("layers", {})
		var layers: Dictionary = v.get("layers", {})
		_check_str("layers.state", mat, str(ref_layers.get("state", "")),
			str(layers.get("state", "")))
		_check_float("layers.bodyYang", mat, float(ref_layers.get("bodyYang", 0.0)),
			float(layers.get("bodyYang", 0.0)))
		_check_float("layers.useYang", mat, float(ref_layers.get("useYang", 0.0)),
			float(layers.get("useYang", 0.0)))
		_check_float_array("layers.yinyang", mat,
			ref_layers.get("yinyang", []), layers.get("yinyang", []))
		_check_int("layers.dom", mat, int(ref_layers.get("dom", 0)),
			int(layers.get("dom", 0)))
		_check_int("layers.gong", mat, int(ref_layers.get("gong", 0)),
			int(layers.get("gong", 0)))
		_check_str("layers.gan", mat, str(ref_layers.get("gan", "")),
			str(layers.get("gan", "")))
		_check_bool("layers.isYang", mat, bool(ref_layers.get("isYang", false)),
			bool(layers.get("isYang", false)))
		_check_str("layers.sixiangMain", mat, str(ref_layers.get("sixiangMain", "")),
			str(layers.get("sixiangMain", "")))
		_check_str("layers.baguaMain", mat, str(ref_layers.get("baguaMain", "")),
			str(layers.get("baguaMain", "")))

		# ---- layers 子字典 ----
		_check_dict_floats("layers.sixiang", mat, SIXIANG_KEYS,
			ref_layers.get("sixiang", {}), layers.get("sixiang", {}))
		_check_dict_floats("layers.bagua", mat, BAGUA_KEYS,
			ref_layers.get("bagua", {}), layers.get("bagua", {}))

		# ---- 55 槽展开 ----
		var slots: Array = _lv.to_slots(v)
		_check_int("slots.size", mat, SLOT_COUNT, slots.size())
		_check_float_array("slots", mat, ref_case.get("slots", []), slots)


## 作用：确认 to_slots() 输出 55 个槽且全部落在 [0, 1]。
## 大白话：55 个格子必须都在 0 到 1 之间，不能有人跑出去。
## 上游：夹具第一个材料。
## 下游：无（测试终点）。
func test_slot_count_and_range() -> void:
	var cases := _load_cases()
	if cases.is_empty():
		_check_true(false, "夹具缺失或为空：" + FIXTURE_PATH)
		return
	var mat := str(cases[0].get("mat", ""))
	var v: Dictionary = _lv.material_vector(mat)
	_check_true(not v.is_empty(), "%s：material_vector 返回空字典" % mat)
	var slots: Array = _lv.to_slots(v)
	_check_int("slots.size", mat, SLOT_COUNT, slots.size())
	for i in slots.size():
		var x := float(slots[i])
		_check_true(x >= 0.0 and x <= 1.0,
			"%s slots[%d] 超出 [0,1] 范围：%f" % [mat, i, x])


## 作用：未知材料 id 必须安全返回空字典。
## 大白话：查不到就交白卷，别崩。
## 上游：LAYERS.material_vector()。
## 下游：无（测试终点）。
func test_unknown_material_returns_empty() -> void:
	var v = _lv.material_vector("no_such_mat")
	_check_true(typeof(v) == TYPE_DICTIONARY and v.is_empty(),
		"未知材料应返回空字典，实际：%s" % str(v))
