## 作用：载入推演规则与材料数据，提供只读查询接口
## 大白话：把两份 JSON 配置文件读进内存，按 key 取出来
## 上游：data/config/deduce/rules.json、data/config/deduce/materials.json
## 下游：core/deduce/deduce_layers.gd
extends RefCounted

const LAYER_OFFSET: Array = [0, 0, 1, 3, 6, 10, 15, 21, 28, 36, 45]
const LAYER_WIDTH: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
const SLOT_COUNT: int = 55

var _rules: Dictionary = {}
var _materials: Dictionary = {}

func _init() -> void:
	_rules = _load_json_dict("res://data/config/deduce/rules.json")
	var mats_root := _load_json_dict("res://data/config/deduce/materials.json")
	if mats_root.has("materials") and mats_root["materials"] is Dictionary:
		_materials = mats_root["materials"]
	else:
		_materials = mats_root

func _load_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("deduce_data: 缺少文件 " + path)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	if txt == "":
		push_error("deduce_data: 空文件 " + path)
		return {}
	var parsed = JSON.parse_string(txt)
	if parsed == null:
		push_error("deduce_data: JSON 解析失败 " + path)
		return {}
	if not (parsed is Dictionary):
		push_error("deduce_data: 根节点不是字典 " + path)
		return {}
	return parsed

func rules(key: String, fallback: Variant) -> Variant:
	if _rules.has(key):
		return _rules[key]
	return fallback

func material(id: String) -> Dictionary:
	if _materials.has(id):
		var m = _materials[id]
		if m is Dictionary:
			return m
	return {}

func material_ids() -> Array:
	return _materials.keys()
