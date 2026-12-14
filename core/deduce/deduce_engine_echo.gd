extends "res://core/deduce/deduce_engine.gd"


## 作用：返回 echo 引擎标识。
## 大白话：假引擎只用来验证装配和契约。
## 上游：基类结果构造与校验。
## 下游：装配链路、测试。
func engine_id() -> String:
	return "echo"


## 作用：原样回传式假推演。
## 大白话：只抄第一个参与者的 layers，其他全部固定值。
## 上游：基类 deduce 第 2 步。
## 下游：契约校验、测试。
func _deduce_impl(request: Dictionary) -> Dictionary:
	var result: Dictionary = _make_result_template()
	result["ok"] = true
	result["error"] = ""
	result["engine"] = engine_id()
	result["outcome"] = "成器"
	result["score"] = 0.0
	result["signature"] = "echo"
	result["p_exact"] = 1.0
	result["steps"] = []
	result["affixes"] = []
	result["suxing"] = []
	result["slots"] = _make_zero_slots()
	result["layers"] = _echo_layers(request)
	return result


## 作用：从第一个参与者抄 layers（字典形式）。
## 大白话：参与者带十层结构就原样抄，没有就给空字典。
## 上游：_deduce_impl。
## 下游：结果 layers 字段。
func _echo_layers(request: Dictionary) -> Dictionary:
	var participants: Variant = request.get("participants", [])
	if typeof(participants) != TYPE_ARRAY:
		return {}
	var participants_arr: Array = participants
	if participants_arr.is_empty():
		return {}
	var first: Variant = participants_arr[0]
	if typeof(first) != TYPE_DICTIONARY:
		return {}
	var participant: Dictionary = first
	var source: Variant = participant.get("layers", null)
	if typeof(source) != TYPE_DICTIONARY:
		return {}
	return (source as Dictionary).duplicate(true)
