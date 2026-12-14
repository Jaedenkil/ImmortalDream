extends GdUnitTestSuite

const ECHO = preload("res://core/deduce/deduce_engine_echo.gd")
const REQUIRED_RESULT_KEYS: Array[String] = [
	"contract", "ok", "error", "engine", "slots", "layers", "outcome",
	"score", "signature", "steps", "affixes", "suxing", "p_exact"
]

var _eng


## 作用：每个测试前创建 echo 引擎。
## 大白话：每个用例都用新实例，避免状态串味。
## 上游：gdUnit4 生命周期。
## 下游：各测试用例。
func before_test() -> void:
	_eng = ECHO.new()


## 作用：每个测试后释放 echo 引擎。
## 大白话：不留下孤儿节点。
## 上游：gdUnit4 生命周期。
## 下游：无。
func after_test() -> void:
	if is_instance_valid(_eng):
		_eng.free()


## 作用：构造合法请求样例。
## 大白话：契约版本、参与者、方法、环境都填好。
## 上游：各测试用例。
## 下游：_call_deduce、_call_validate。
func _valid_request() -> Dictionary:
	return {
		"contract": 1,
		"participants": [{"mat": "test", "name": "测试料"}],
		"method": "forge",
		"environment": "normal"
	}


## 作用：带 has_method 保护地调用 deduce。
## 大白话：跨模块调用先确认方法存在。
## 上游：测试用例。
## 下游：引擎 deduce。
func _call_deduce(request: Dictionary) -> Dictionary:
	if not _eng.has_method("deduce"):
		return {"ok": false, "error": "no_deduce"}
	return _eng.deduce(request)


## 作用：带 has_method 保护地调用 _validate_result。
## 大白话：测试内部校验时也先确认方法存在。
## 上游：测试用例。
## 下游：引擎 _validate_result。
func _call_validate(result: Dictionary) -> Dictionary:
	if not _eng.has_method("_validate_result"):
		return {"ok": false, "error": "no_validate"}
	return _eng._validate_result(result, _valid_request())


## 作用：构造一个可通过校验的合法结果。
## 大白话：只改坏目标字段，避免其它字段先失败。
## 上游：校验类测试。
## 下游：_call_validate。
func _make_valid_result() -> Dictionary:
	if not _eng.has_method("_make_result_template"):
		return {}
	var result: Dictionary = _eng._make_result_template()
	result["ok"] = true
	result["error"] = ""
	result["engine"] = "echo"
	result["outcome"] = "成功"
	result["score"] = 0.0
	result["signature"] = "echo"
	result["p_exact"] = 1.0
	return result


## 作用：测试契约版本不匹配。
## 大白话：contract=99 必须被 contract 错误拦下。
## 上游：gdUnit4。
## 下游：_call_deduce。
func test_contract_version_rejected() -> void:
	var req: Dictionary = _valid_request()
	req["contract"] = 99
	var res: Dictionary = _call_deduce(req)
	assert(res["ok"] == false)
	assert(res["error"] == "contract")


## 作用：测试参与者为空。
## 大白话：participants=[] 必须报 no_participants。
## 上游：gdUnit4。
## 下游：_call_deduce。
func test_missing_participants() -> void:
	var req: Dictionary = _valid_request()
	req["participants"] = []
	var res: Dictionary = _call_deduce(req)
	assert(res["ok"] == false)
	assert(res["error"] == "no_participants")


## 作用：测试合法请求的结果形状。
## 大白话：ok、error、slots、engine、必需键都要对。
## 上游：gdUnit4。
## 下游：_call_deduce。
func test_ok_result_shape() -> void:
	var res: Dictionary = _call_deduce(_valid_request())
	assert(res["ok"] == true)
	assert(res["error"] == "")
	var slots: Array = res["slots"]
	assert(slots.size() == 55)
	for i in slots.size():
		var slot_value: Variant = slots[i]
		assert(typeof(slot_value) == TYPE_FLOAT or typeof(slot_value) == TYPE_INT)
		var slot_float: float = float(slot_value)
		assert(slot_float >= 0.0 and slot_float <= 1.0)
	assert(res["engine"] == "echo")
	for key in REQUIRED_RESULT_KEYS:
		assert(res.has(key))


## 作用：测试 slots 数量错误被校验拦下。
## 大白话：54 个槽不是合法结果，必须变 internal。
## 上游：gdUnit4。
## 下游：_call_validate。
func test_validate_catches_bad_slots() -> void:
	var bad: Dictionary = _make_valid_result()
	var slots: Array = []
	for i in 54:
		slots.append(0.0)
	bad["slots"] = slots
	var res: Dictionary = _call_validate(bad)
	assert(res["ok"] == false)
	assert(res["error"] == "internal")


## 作用：测试槽值越界被校验拦下。
## 大白话：55 个槽但有一个 1.5，必须变 internal。
## 上游：gdUnit4。
## 下游：_call_validate。
func test_validate_catches_out_of_range() -> void:
	var bad: Dictionary = _make_valid_result()
	var slots: Array = []
	for i in 55:
		slots.append(0.0)
	slots[0] = 1.5
	bad["slots"] = slots
	var res: Dictionary = _call_validate(bad)
	assert(res["ok"] == false)
	assert(res["error"] == "internal")
