# gdlint: disable=max-returns
extends Node

const CONTRACT_VERSION: int = 1
const SLOT_COUNT: int = 55
const LAYER_OFFSET: Array[int] = [0, 0, 1, 3, 6, 10, 15, 21, 28, 36, 45]
const LAYER_WIDTH: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
const LAYER_NAMES: Array[String] = ["", "太极", "两仪", "三才", "四象", "五行",
	"六气", "七情", "八卦", "九宫", "天干"]
const OUTCOMES: Array[String] = ["成器", "变异", "炸炉"]
const REQUIRED_RESULT_KEYS: Array[String] = [
	"contract", "ok", "error", "engine", "slots", "layers", "outcome",
	"score", "signature", "steps", "affixes", "suxing", "p_exact"
]


## 作用：执行一次推演，对外唯一入口。
## 大白话：先验请求，再跑子类实现，最后验结果，坏结果统一变 internal。
## 上游：上层玩法/调试工具调用。
## 下游：_normalize_request、_deduce_impl、_validate_result。
func deduce(request: Dictionary) -> Dictionary:
	var req: Dictionary = _normalize_request(request)
	var req_error: String = String(req.get("_error", ""))
	if req_error != "":
		return _fail(req_error, req)
	var result: Dictionary = _deduce_impl(req)
	result = _validate_result(result, req)
	return result


## 作用：真正的推演实现，子类重写。
## 大白话：基类不知道玩法，只负责报错并返回空结果。
## 上游：deduce 第 2 步调用。
## 下游：具体推演引擎子类。
func _deduce_impl(_request: Dictionary) -> Dictionary:
	push_error("推演引擎：基类 _deduce_impl 未被重写")
	return {}


## 作用：实现标识，子类重写。
## 大白话：告诉外层当前装配的是哪个引擎。
## 上游：结果构造、失败构造、校验。
## 下游：echo / simlab 等实现。
func engine_id() -> String:
	return "abstract"


## 作用：校验并补默认值，写入内部键 _error。
## 大白话：把坏请求尽早拦下，合法请求补齐缺省字段。
## 上游：deduce 第 1 步调用。
## 下游：_deduce_impl、_fail。
func _normalize_request(raw: Dictionary) -> Dictionary:
	var req: Dictionary = raw.duplicate(true)
	req["_error"] = ""
	if not req.has("contract"):
		req["_error"] = "contract"
		return req
	var contract_value: Variant = req["contract"]
	if typeof(contract_value) != TYPE_INT or int(contract_value) != CONTRACT_VERSION:
		req["_error"] = "contract"
		return req
	if not req.has("position"):
		req["position"] = 5
	if not req.has("phase"):
		req["phase"] = 0
	if not req.has("seed"):
		req["seed"] = 0
	if not req.has("options"):
		req["options"] = {}
	var participants: Variant = req.get("participants", null)
	if typeof(participants) != TYPE_ARRAY:
		req["_error"] = "no_participants"
		return req
	var participants_arr: Array = participants
	if participants_arr.is_empty():
		req["_error"] = "no_participants"
		return req
	var method_value: Variant = req.get("method", null)
	if typeof(method_value) != TYPE_STRING:
		req["_error"] = "bad_request"
		return req
	if String(method_value).strip_edges() == "":
		req["_error"] = "bad_request"
		return req
	var environment_value: Variant = req.get("environment", null)
	if typeof(environment_value) != TYPE_STRING:
		req["_error"] = "bad_request"
		return req
	if String(environment_value).strip_edges() == "":
		req["_error"] = "bad_request"
		return req
	return req


## 作用：构造规范失败结果。
## 大白话：失败也要键齐全，方便上层无脑读。
## 上游：请求非法、内部校验失败、子类主动失败。
## 下游：上层逻辑读取 ok/error/engine/slots。
func _fail(code: String, _req: Dictionary = {}) -> Dictionary:
	var result: Dictionary = _make_result_template()
	result["ok"] = false
	result["error"] = code
	result["engine"] = engine_id()
	result["slots"] = _make_zero_slots()
	return result


## 作用：按契约第 6 节校验结果。
## 大白话：键、类型、长度、范围、引擎标识都对了才放行。
## 上游：deduce 第 3 步调用。
## 下游：_validation_fail 或返回合法结果。
func _validate_result(result: Dictionary, req: Dictionary) -> Dictionary:
	for key in REQUIRED_RESULT_KEYS:
		if not result.has(key):
			return _validation_fail("missing:" + key, req)
	var contract_value: Variant = result["contract"]
	if typeof(contract_value) != TYPE_INT or int(contract_value) != CONTRACT_VERSION:
		return _validation_fail("contract", req)
	if typeof(result["ok"]) != TYPE_BOOL:
		return _validation_fail("ok", req)
	if typeof(result["error"]) != TYPE_STRING:
		return _validation_fail("error", req)
	var ok_value: bool = bool(result["ok"])
	var error_text: String = String(result["error"])
	if ok_value and error_text != "":
		return _validation_fail("ok_error", req)
	if not ok_value and error_text == "":
		return _validation_fail("missing_error", req)
	if typeof(result["engine"]) != TYPE_STRING:
		return _validation_fail("engine", req)
	if String(result["engine"]) != engine_id():
		return _validation_fail("engine_mismatch", req)
	var slots_check: Dictionary = _validate_slots(result["slots"])
	if not bool(slots_check["ok"]):
		return _validation_fail(String(slots_check["reason"]), req)
	var layers_check: Dictionary = _validate_layers(result["layers"])
	if not bool(layers_check["ok"]):
		return _validation_fail(String(layers_check["reason"]), req)
	if typeof(result["outcome"]) != TYPE_STRING:
		return _validation_fail("outcome", req)
	var outcome_text: String = String(result["outcome"])
	if ok_value and not OUTCOMES.has(outcome_text):
		return _validation_fail("outcome_value", req)
	if not ok_value and outcome_text != "" and not OUTCOMES.has(outcome_text):
		return _validation_fail("outcome_value", req)
	if not _is_number(result["score"]):
		return _validation_fail("score", req)
	if typeof(result["signature"]) != TYPE_STRING:
		return _validation_fail("signature", req)
	if typeof(result["steps"]) != TYPE_ARRAY:
		return _validation_fail("steps", req)
	if typeof(result["affixes"]) != TYPE_ARRAY:
		return _validation_fail("affixes", req)
	if typeof(result["suxing"]) != TYPE_ARRAY:
		return _validation_fail("suxing", req)
	if not _is_number(result["p_exact"]):
		return _validation_fail("p_exact", req)
	var p_exact: float = float(result["p_exact"])
	if p_exact < 0.0 or p_exact > 1.0:
		return _validation_fail("p_exact_range", req)
	return result


## 作用：构造所有必需键齐全的空白结果。
## 大白话：子类拿到后只填自己的内容。
## 上游：_fail、子类 _deduce_impl。
## 下游：结果校验与上层读取。
func _make_result_template() -> Dictionary:
	return {
		"contract": CONTRACT_VERSION,
		"ok": false,
		"error": "",
		"engine": engine_id(),
		"slots": _make_zero_slots(),
		"layers": _make_zero_layers(),
		"outcome": "",
		"score": 0.0,
		"signature": "",
		"steps": [],
		"affixes": [],
		"suxing": [],
		"p_exact": 0.0
	}


## 作用：造 55 个 0.0 槽。
## 大白话：空槽位就是全零。
## 上游：模板、失败、echo。
## 下游：结果 slots 字段。
func _make_zero_slots() -> Array:
	var slots: Array = []
	slots.resize(SLOT_COUNT)
	slots.fill(0.0)
	return slots


## 作用：造空白十层结构（字典，可读视图）。
## 大白话：结果 layers 默认是空字典；55 槽才是无损向量，这里只放人能读的结构。
## 上游：模板、echo。
## 下游：结果 layers 字段。
func _make_zero_layers() -> Dictionary:
	return {}


## 作用：判断 Variant 是否为数字。
## 大白话：int / float 都算数字。
## 上游：结果校验。
## 下游：槽、层、score、p_exact 校验。
func _is_number(value: Variant) -> bool:
	var value_type: int = typeof(value)
	return value_type == TYPE_INT or value_type == TYPE_FLOAT


## 作用：校验 slots 字段。
## 大白话：必须 55 个、全是数字、全在 0 到 1。
## 上游：_validate_result。
## 下游：返回 ok/reason。
func _validate_slots(value: Variant) -> Dictionary:
	if typeof(value) != TYPE_ARRAY:
		return {"ok": false, "reason": "slots_not_array"}
	var slots: Array = value
	if slots.size() != SLOT_COUNT:
		return {"ok": false, "reason": "slots_size"}
	for i in slots.size():
		var slot_value: Variant = slots[i]
		if not _is_number(slot_value):
			return {"ok": false, "reason": "slot_type"}
		var slot_float: float = float(slot_value)
		if slot_float < 0.0 or slot_float > 1.0:
			return {"ok": false, "reason": "slot_range"}
	return {"ok": true, "reason": ""}


## 作用：校验 layers 字段。
## 大白话：必须是字典（十层的可读结构），空字典也合法。
## 上游：_validate_result。
## 下游：返回 ok/reason。
func _validate_layers(value: Variant) -> Dictionary:
	if typeof(value) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "layers_not_dict"}
	return {"ok": true, "reason": ""}


## 作用：统一处理校验失败。
## 大白话：push_error 说明原因，然后返回 internal 失败结果。
## 上游：_validate_result。
## 下游：_fail。
func _validation_fail(reason: String, req: Dictionary) -> Dictionary:
	push_error("推演引擎结果校验失败：" + reason)
	return _fail("internal", req)
