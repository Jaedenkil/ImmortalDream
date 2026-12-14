extends Node
## 功能链：base_defaults.gd 基线 + world/*.json 档案 + skins/*.json 皮肤 → 校验合并 → 对外只读查询
## 上游：res://data/config/base/base_defaults.gd、res://data/config/world/*.json、res://data/config/skins/*.json
## 下游：main.gd（装配器）、各模块驱动、skin_driver.gd
## 大白话：配置总管。基线先摆好默认值，JSON 档案来了就逐键核对覆盖，类型不对就退回默认值。
## 注意：JSON 规范里数字全是 float（例如 20261210 会解析成 20261210.0），
##       所以 int 基线键必须用 round 收拢；有小数损失时 push_warning；其它强转失败返回 null 由调用方保留基线。

signal profile_applied(profile_id: String)
signal skin_changed(skin_id: String)

## 基线：module_id -> {key: 默认值}，类型由默认值声明，用于校验 JSON
var _base: Dictionary = {}
## 合并后的模块参数：module_id -> {key: 值}
var _modules: Dictionary = {}
## 档案的 world 段
var _world: Dictionary = {}
## 当前档案 id
var _profile_id: String = ""
## 当前皮肤字典
var _skin: Dictionary = {}
## 当前皮肤 id
var _skin_id: String = ""


## 作用：autoload 启动时载入基线并应用默认档案。
## 大白话：先把默认值表搬进来，再读一份默认世界档案。
## 上游：base_defaults.gd、data/config/world/default.json
## 下游：无（初始化）
func _ready() -> void:
	_base = preload("res://data/config/base/base_defaults.gd").BASE
	load_profile("res://data/config/world/default.json")


## 作用：读取并应用一份 world 档案（基线归零 → 逐键校验合并）。
## 大白话：换一份世界配置，参数按基线核对后覆盖。
## 上游：main.gd（装配器 / F2 重开世界）
## 下游：profile_applied 信号、各模块后续读取
func load_profile(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_error("Config：找不到档案 %s" % path)
		return false
	var text: String = FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not (data is Dictionary):
		push_error("Config：档案 %s 不是合法 JSON" % path)
		return false
	var dict: Dictionary = data
	# --- world 段 ---
	_world = {}
	var raw_world: Variant = dict.get("world", {})
	if raw_world is Dictionary:
		_world = raw_world
	_profile_id = str(_world.get("id", path))
	# --- 归零：每个基线模块先复制一份默认参数 ---
	_modules.clear()
	for module_id in _base:
		_modules[module_id] = (_base[module_id] as Dictionary).duplicate(true)
	# --- 合并 JSON 模块参数 ---
	var mods: Dictionary = {}
	var raw_mods: Variant = dict.get("modules", {})
	if raw_mods is Dictionary:
		mods = raw_mods
	for module_id in mods:
		if not _base.has(module_id):
			push_warning("Config：基线里没有模块 %s，忽略该段" % str(module_id))
			continue
		var raw_mod: Variant = mods[module_id]
		if not (raw_mod is Dictionary):
			push_warning("Config：模块 %s 的配置不是对象，忽略" % str(module_id))
			continue
		var json_mod: Dictionary = raw_mod
		var base_mod: Dictionary = _base[module_id]
		for key in json_mod:
			if not base_mod.has(key):
				push_warning("Config：未知配置键 %s.%s，忽略" % [str(module_id), str(key)])
				continue
			var base_val: Variant = base_mod[key]
			var coerced: Variant = _coerce(json_mod[key], base_val)
			if coerced == null:
				push_warning("Config：%s.%s 类型不匹配，保留基线值 %s" % [str(module_id), str(key), str(base_val)])
			else:
				_modules[module_id][key] = coerced
	profile_applied.emit(_profile_id)
	return true


## 作用：返回档案 world 段副本。
## 大白话：要世界级信息（id/seed/模块清单/skin）就找它。
## 上游：档案 JSON
## 下游：main.gd、模块驱动
func world() -> Dictionary:
	return _world.duplicate(true)


## 作用：返回某模块的合并参数副本。
## 大白话：拿一个模块的全部最终参数。
## 上游：_modules
## 下游：各模块驱动
func module_params(id: String) -> Dictionary:
	var m: Variant = _modules.get(id, {})
	if m is Dictionary:
		return (m as Dictionary).duplicate(true)
	return {}


## 作用：取某模块某键参数，缺失时返回 fallback。
## 大白话：拿单个参数，没配就用兜底。
## 上游：_modules
## 下游：各模块驱动
func param(id: String, key: String, fallback: Variant) -> Variant:
	var m: Variant = _modules.get(id, {})
	if m is Dictionary and (m as Dictionary).has(key):
		return (m as Dictionary)[key]
	return fallback


## 作用：返回当前皮肤字典副本。
## 大白话：现在世界长什么样（颜色/雾/水）都在这。
## 上游：set_skin
## 下游：skin_driver.gd、各模块 apply_skin
func skin() -> Dictionary:
	return _skin.duplicate(true)


## 作用：返回可选皮肤 id 列表。
## 大白话：F 键切换时可用的皮肤清单。
## 上游：无
## 下游：skin_driver.gd
func skin_ids() -> Array:
	return ["tai_jie", "xu_yuan"]


## 作用：加载并应用一份皮肤。
## 大白话：换世界墨水（配色/雾/水），并广播通知。
## 上游：main.gd（装配前）、skin_driver.gd（按 F）
## 下游：skin_changed 信号
func set_skin(skin_id: String) -> void:
	var path: String = "res://data/config/skins/%s.json" % skin_id
	if not FileAccess.file_exists(path):
		push_error("Config：找不到皮肤 %s" % path)
		return
	var text: String = FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not (data is Dictionary):
		push_error("Config：皮肤 %s 不是合法 JSON" % path)
		return
	_skin = data
	_skin_id = skin_id
	skin_changed.emit(skin_id)


## 作用：按基线类型把 JSON 值强转成目标类型，失败返回 null。
## 大白话：类型对不上就试着掰一掰，掰不动就告诉调用方“保留默认值”。
## 上游：load_profile
## 下游：无（私有）
func _coerce(v: Variant, base: Variant) -> Variant:
	if base is int:
		if v is int:
			return v
		if v is float:
			var r: float = round(v)
			if not is_equal_approx(r, v):
				push_warning("Config：整型配置收到小数 %s，四舍五入（有损）" % str(v))
			return int(r)
		if v is bool:
			return 1 if v else 0
		if v is String and (v as String).is_valid_int():
			return int(v)
		if v is String and (v as String).is_valid_float():
			var rf: float = round(float(v))
			if not is_equal_approx(rf, float(v)):
				push_warning("Config：整型配置收到小数 %s，四舍五入（有损）" % str(v))
			return int(rf)
		return null
	if base is float:
		if v is float:
			return v
		if v is int:
			return float(v)
		if v is bool:
			return 1.0 if v else 0.0
		if v is String and (v as String).is_valid_float():
			return float(v)
		return null
	if base is bool:
		if v is bool:
			return v
		if v is float or v is int:
			return float(v) != 0.0
		if v is String:
			var s: String = (v as String).to_lower()
			if s == "true":
				return true
			if s == "false":
				return false
		return null
	if base is String:
		if v is String:
			return v
		if v is float or v is int or v is bool:
			return str(v)
		return null
	if base is Vector3:
		if v is Array:
			var arr: Array = v
			if arr.size() == 3:
				return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		return null
	if base is Color:
		if v is String:
			if Color.html_is_valid(v as String):
				return Color.html(v as String)
			return null
		if v is Array:
			var arr: Array = v
			if arr.size() == 3:
				return Color(float(arr[0]), float(arr[1]), float(arr[2]))
			if arr.size() == 4:
				return Color(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
		return null
	return v
