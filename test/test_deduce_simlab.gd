extends GdUnitTestSuite

const SIM = preload("res://core/deduce/deduce_simlab.gd")
const FIXTURE := "res://test/fixtures/deduce_engine_reference.json"

var _sim = null

func before_test() -> void:
	_sim = SIM.new()

func after_test() -> void:
	_sim = null

func _near(a, b, tol := 0.0001) -> bool:
	if a == null or b == null:
		return a == b
	return abs(float(a) - float(b)) <= tol

func _load_cases() -> Array:
	if not FileAccess.file_exists(FIXTURE):
		push_error("缺少夹具: %s" % FIXTURE)
		return []
	var file := FileAccess.open(FIXTURE, FileAccess.READ)
	if file == null:
		push_error("无法打开夹具: %s" % FIXTURE)
		return []
	var text := file.get_as_text()
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		push_error("夹具 JSON 解析失败: %s" % json.get_error_message())
		return []
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY or not data.has("cases"):
		push_error("夹具结构错误: 缺少 cases")
		return []
	var cases = data["cases"]
	if typeof(cases) != TYPE_ARRAY:
		push_error("夹具结构错误: cases 不是数组")
		return []
	return cases

func _msg(index: int, field: String, expected, actual) -> String:
	return "第 %d 个场景 %s: 期望 %s, 实际 %s" % [index + 1, field, str(expected), str(actual)]

func _as_array(value) -> Array:
	if typeof(value) == TYPE_ARRAY:
		return value
	return []

func _assert_near_field(index: int, field: String, actual, expected, tol := 0.0001) -> void:
	var ok := _near(actual, expected, tol)
	assert_that(ok).override_failure_message(_msg(index, field, expected, actual)).is_true()

func _assert_near_array(index: int, field: String, actual, expected, tol := 0.0001) -> void:
	var a := _as_array(actual)
	var e := _as_array(expected)
	assert_that(a.size()).override_failure_message(
		_msg(index, field + ".size", e.size(), a.size())).is_equal(e.size())
	if a.size() != e.size():
		return
	for j in range(e.size()):
		_assert_near_field(index, "%s[%d]" % [field, j], a[j], e[j], tol)

func _assert_int_field(index: int, field: String, actual, expected) -> void:
	var a := int(actual)
	var e := int(expected)
	assert_that(a).override_failure_message(_msg(index, field, e, a)).is_equal(e)

func _assert_str_field(index: int, field: String, actual, expected) -> void:
	var a := str(actual)
	var e := str(expected)
	assert_that(a).override_failure_message(_msg(index, field, e, a)).is_equal(e)

func _assert_nullable_str_field(index: int, field: String, actual, expected) -> void:
	if expected == null:
		assert_that(actual == null).override_failure_message(
			_msg(index, field, "null", str(actual))).is_true()
		return
	if actual == null:
		assert_that(actual != null).override_failure_message(
			_msg(index, field, str(expected), "null")).is_true()
		return
	_assert_str_field(index, field, actual, expected)

func _sorted_ids(values) -> Array:
	var ids := []
	var arr := _as_array(values)
	for value in arr:
		if typeof(value) == TYPE_DICTIONARY:
			ids.append(str(value.get("id", "")))
		else:
			ids.append(str(value))
	ids.sort()
	return ids

func _assert_ids_equal(index: int, field: String, actual, expected) -> void:
	var a := _sorted_ids(actual)
	var e := _sorted_ids(expected)
	assert_that(a).override_failure_message(_msg(index, field, e, a)).is_equal(e)

func _run_case(case_data) -> Dictionary:
	var request = case_data.get("request", {})
	var options := {
		"pos": int(request.get("pos", 0)),
		"phase": int(request.get("phase", 0)),
		"random_stream": case_data.get("random_stream", []),
	}
	return _sim.run(request.get("sel", []), str(request.get("method", "")),
		str(request.get("env", "")), options)

func test_deduce_matches_reference() -> void:
	var cases := _load_cases()
	assert_that(cases.is_empty()).override_failure_message("夹具为空").is_false()
	for i in range(cases.size()):
		var case_dict: Dictionary = cases[i]
		var expect: Dictionary = case_dict.get("expect", {})
		var run := _run_case(case_dict)
		assert_that(run.is_empty()).override_failure_message(
			"第 %d 个场景: 模拟器返回空字典" % (i + 1)).is_false()

		_assert_str_field(i, "name", run.get("name"), expect.get("name"))
		_assert_str_field(i, "outcome", run.get("outcome"), expect.get("outcome"))
		_assert_int_field(i, "tier", run.get("tier"), expect.get("tier"))
		_assert_str_field(i, "tierName", run.get("tierName"), expect.get("tierName"))
		_assert_near_field(i, "yuan", run.get("yuan"), expect.get("yuan"))
		_assert_near_field(i, "conflict", run.get("conflict"), expect.get("conflict"))
		_assert_near_field(i, "entropy", run.get("entropy"), expect.get("entropy"))
		_assert_near_field(i, "purity", run.get("purity"), expect.get("purity"))
		_assert_near_array(i, "wuxing", run.get("wuxing", []), expect.get("wuxing", []))
		_assert_near_array(i, "qizhi", run.get("qizhi", []), expect.get("qizhi", []))
		_assert_str_field(i, "dom", run.get("dom"), expect.get("dom"))
		_assert_str_field(i, "domQizhi", run.get("domQizhi"), expect.get("domQizhi"))
		_assert_near_array(i, "cai", run.get("cai", []), expect.get("cai", []))
		_assert_near_array(i, "liuqi", run.get("liuqi", []), expect.get("liuqi", []))
		_assert_near_array(i, "qiqing", run.get("qiqing", []), expect.get("qiqing", []))
		_assert_str_field(i, "state", run.get("state"), expect.get("state"))
		_assert_near_field(i, "sheng", run.get("sheng"), expect.get("sheng"))
		_assert_nullable_str_field(i, "deviation", run.get("deviation"),
			expect.get("deviation"))
		_assert_near_field(i, "pExact", run.get("pExact"), expect.get("pExact"))
		_assert_ids_equal(i, "affixes", run.get("affixes", []), expect.get("affixes", []))
		_assert_ids_equal(i, "suxing", run.get("suxing", []), expect.get("suxing", []))
		_assert_near_array(i, "slots", run.get("slots", []), expect.get("slots", []))
		_assert_int_field(i, "score", run.get("score"), expect.get("score"))
		_assert_str_field(i, "signature", run.get("signature"), expect.get("signature"))
		var steps = run.get("steps", [])
		_assert_int_field(i, "steps_count", steps.size(), expect.get("steps_count"))

func test_outcome_in_contract_vocabulary() -> void:
	var cases := _load_cases()
	assert_that(cases.is_empty()).override_failure_message("夹具为空").is_false()
	var allowed := {"成器": true, "变异": true, "炸炉": true}
	for i in range(cases.size()):
		var run := _run_case(cases[i])
		var outcome := str(run.get("outcome", ""))
		assert_that(allowed.has(outcome)).override_failure_message(
			"第 %d 个场景 outcome: 期望合约词表, 实际 %s" % [i + 1, outcome]).is_true()

func test_slots_range() -> void:
	var cases := _load_cases()
	assert_that(cases.is_empty()).override_failure_message("夹具为空").is_false()
	for i in range(cases.size()):
		var run := _run_case(cases[i])
		var slots := _as_array(run.get("slots", []))
		assert_that(slots.size()).override_failure_message(
			"第 %d 个场景 slots: 期望 55 个, 实际 %d 个" % [i + 1, slots.size()]).is_equal(55)
		for j in range(slots.size()):
			var value = slots[j]
			assert_that(value >= 0.0 and value <= 1.0).override_failure_message(
				"第 %d 个场景 slots[%d]: 期望 [0,1], 实际 %s" % [i + 1, j, str(value)]).is_true()
