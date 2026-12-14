# gdlint: disable=max-file-lines
extends Node3D

# ============================================================================
# 文件头
# 功能链：Config("farm" 参数) → crops.json 归一化 → 3x3 地块生成
#         → 每帧（时段倍率 + 生长推进 + 悬停拾取） → 左键播种/收获 → Events 广播
# 上游：Config.param("farm", ...)、res://data/config/crops.json、
#       GameTime.GAME_HOUR / GameTime.IS_PAUSED、GlobalParams.TIME_SPEED_SCALE
# 下游：Events.emit_event("farm_hour_rate", {mul, period})
#       Events.emit_event("rice_changed", {total}) —— 只通知，不关心谁订阅
# 大白话：装配器把这个节点挂到 Main/Modules 下，广场上就出现 3x3 九块田；
#         鼠标移上去会亮，左键点空地播种，点成熟的作物收获，作物按游戏时间段长得快慢不同。
# ============================================================================

const PLOT_COLOR := Color(0.78, 0.60, 0.43)
const PLOT_PLANTED_COLOR := Color(0.55, 0.42, 0.32)
const PLOT_HOVER_COLOR := Color(0.86, 0.68, 0.51)
const PICK_HALF := Vector3(0.75, 0.5, 0.75)
const PICK_BOX_BOTTOM := -0.2
const PICK_BOX_HEIGHT := 1.4

# 配置参数（_ready 时尝试用 Config 覆盖）
var _grid_n: int = 3
var _plot_size: float = 1.5
var _plot_gap: float = 0.3
var _plot_thick: float = 0.12
var _field_center: Vector3 = Vector3(0, 0, 4)
var _default_crop_id: String = "lingdao"
var _crop_table_path: String = "res://data/config/crops.json"

# 运行期数据
var _crops: Array[Dictionary] = []
var _plots: Array[Dictionary] = []

# 悬停 / 光标 / 事件去重
var _hover_index: int = -1
var _cursor_hand: bool = false
var _last_mul: float = -1.0
var _last_period: String = ""

# ----------------------------------------------------------------------------
# 作用：模块入口，读配置 → 载作物表 → 铺地块。
# 大白话：一进场就把九块田准备好，谁都不用再管初始化。
# 上游：装配器 add_child 本节点。
# 下游：_read_config / _load_crops / _build_plots。
# ----------------------------------------------------------------------------
func _ready() -> void:
	_read_config()
	_load_crops()
	_build_plots()
	set_process(true)
	Events.subscribe("mouse_click", _on_mouse_click, 40)
	Events.subscribe("interact", _on_interact, 40)

# ----------------------------------------------------------------------------
# 作用：从 Config("farm") 读取全部布局参数并做类型/范围校验。
# 大白话：装配文件里写什么，田就长什么样；写错就悄悄退回默认值。
# 上游：Config.param。
# 下游：_build_plots 与 _load_crops 使用这些字段。
# ----------------------------------------------------------------------------
func _read_config() -> void:
	_grid_n = clampi(_cfg_int("grid_n", _grid_n), 1, 9)
	_plot_size = clampf(_cfg_float("plot_size", _plot_size), 0.2, 8.0)
	_plot_gap = clampf(_cfg_float("plot_gap", _plot_gap), 0.0, 4.0)
	_plot_thick = clampf(_cfg_float("plot_thick", _plot_thick), 0.01, 2.0)
	_field_center = _cfg_vec3("field_center", _field_center)
	_default_crop_id = _cfg_string("default_crop", _default_crop_id)
	_crop_table_path = _cfg_string("crop_table", _crop_table_path)
	if _crop_table_path.strip_edges().is_empty():
		push_warning("[farm] crop_table 为空，使用默认路径")
		_crop_table_path = "res://data/config/crops.json"
	if _default_crop_id.strip_edges().is_empty():
		push_warning("[farm] default_crop 为空，使用 lingdao")
		_default_crop_id = "lingdao"
	# 位置只配 XZ，高度向地形服务要——换来换地形不用改配置
	_field_center.y = _snap_ground(_field_center.x, _field_center.z, _field_center.y)


# ----------------------------------------------------------------------------
# 作用：让农田中心贴合真实地形高度。
# 大白话：问地形要个高度，问不到就用配置里的原值。
# 上游：_read_config。
# 下游：_build_plots 使用 _field_center。
# ----------------------------------------------------------------------------
func _snap_ground(x: float, z: float, fallback: float) -> float:
	var terrain_svc: Object = Services.get_service("terrain")
	if terrain_svc != null and terrain_svc.has_method("sample_height"):
		return float(terrain_svc.call("sample_height", x, z))
	return fallback

# ----------------------------------------------------------------------------
# 作用：读一个整数配置，类型不对就警告并返回兜底。
# 大白话：配置写歪了也不崩，用默认值继续。
# 上游：Config.param。
# 下游：_read_config。
# ----------------------------------------------------------------------------
func _cfg_int(key: String, fallback: int) -> int:
	var v: Variant = Config.param("farm", key, fallback)
	if typeof(v) == TYPE_INT:
		return int(v)
	if typeof(v) == TYPE_FLOAT:
		push_warning("[farm] 配置 %s 应为整数，收到浮点，自动取整" % key)
		return int(v)
	push_warning("[farm] 配置 %s 类型异常，使用默认 %d" % [key, fallback])
	return fallback

# ----------------------------------------------------------------------------
# 作用：读一个浮点配置，类型不对就警告并返回兜底。
# 大白话：同上，只是数字可以是小数。
# 上游：Config.param。
# 下游：_read_config。
# ----------------------------------------------------------------------------
func _cfg_float(key: String, fallback: float) -> float:
	var v: Variant = Config.param("farm", key, fallback)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	push_warning("[farm] 配置 %s 类型异常，使用默认 %s" % [key, str(fallback)])
	return fallback

# ----------------------------------------------------------------------------
# 作用：读一个字符串配置，类型不对就警告并返回兜底。
# 大白话：配置里的文字项，读不到就用默认。
# 上游：Config.param。
# 下游：_read_config。
# ----------------------------------------------------------------------------
func _cfg_string(key: String, fallback: String) -> String:
	var v: Variant = Config.param("farm", key, fallback)
	if typeof(v) == TYPE_STRING:
		return String(v)
	push_warning("[farm] 配置 %s 类型异常，使用默认 %s" % [key, fallback])
	return fallback

# ----------------------------------------------------------------------------
# 作用：读一个 Vector3 配置（也兼容长度为 3 的数值数组）。
# 大白话：中心点写成数组也能认，认不出就用默认位置。
# 上游：Config.param。
# 下游：_read_config。
# ----------------------------------------------------------------------------
func _cfg_vec3(key: String, fallback: Vector3) -> Vector3:
	var v: Variant = Config.param("farm", key, fallback)
	if typeof(v) == TYPE_VECTOR3:
		return v
	if typeof(v) == TYPE_ARRAY:
		var arr: Array = v
		if arr.size() >= 3:
			var nums: Array[float] = []
			for i in 3:
				var x: Variant = arr[i]
				if typeof(x) == TYPE_FLOAT or typeof(x) == TYPE_INT:
					nums.append(float(x))
				else:
					nums.clear()
					break
			if nums.size() == 3:
				return Vector3(nums[0], nums[1], nums[2])
	push_warning("[farm] 配置 %s 不是 Vector3，使用默认 %s" % [key, str(fallback)])
	return fallback

# ----------------------------------------------------------------------------
# 作用：读 crops.json 并把每条作物归一化进 _crops，全错就用内置灵稻。
# 大白话：作物表是文件，文件坏了/缺了也照样能种地。
# 上游：_crop_table_path（来自 _read_config）。
# 下游：_crops、_default_crop、_build_plots 之后的全部逻辑。
# ----------------------------------------------------------------------------
func _load_crops() -> void:
	_crops.clear()
	var parsed: Variant = null
	if not FileAccess.file_exists(_crop_table_path):
		push_error("[farm] 作物表不存在：%s" % _crop_table_path)
	else:
		var f: FileAccess = FileAccess.open(_crop_table_path, FileAccess.READ)
		if f == null:
			push_error("[farm] 作物表打开失败：%s（错误码 %d）" % [_crop_table_path, FileAccess.get_open_error()])
		else:
			var text: String = f.get_as_text()
			f.close()
			parsed = JSON.parse_string(text)
			if parsed == null:
				push_error("[farm] 作物表 JSON 解析失败：%s" % _crop_table_path)
	if typeof(parsed) == TYPE_DICTIONARY:
		var data: Dictionary = parsed
		var list_v: Variant = data.get("crops", [])
		if typeof(list_v) == TYPE_ARRAY:
			var arr: Array = list_v
			for entry in arr:
				var c: Dictionary = _normalize_crop(entry)
				if not c.is_empty():
					_crops.append(c)
		else:
			push_warning("[farm] crops 字段不是数组，忽略")
	elif parsed != null:
		push_warning("[farm] 作物表根节点不是字典，忽略")
	if _crops.is_empty():
		push_warning("[farm] 作物表为空，启用内置灵稻兜底")
		_crops.append(_builtin_lingdao())

# ----------------------------------------------------------------------------
# 作用：把一条原始作物数据归一化成统一字典（缺字段补默认、类型错给警告）。
# 大白话：不管表里写得多残缺，进来一条就出去一条能用的；没 ID 的直接跳过。
# 上游：_load_crops / _builtin_lingdao。
# 下游：_apply_plant_visual、_hour_rate、_harvest 读取归一化后的键。
# ----------------------------------------------------------------------------
func _normalize_crop(entry: Variant) -> Dictionary:
	if typeof(entry) != TYPE_DICTIONARY:
		push_warning("[farm] 作物条目不是字典，跳过")
		return {}
	var d: Dictionary = entry

	# ---- id（必填，缺则跳过该条）----
	var id_v: Variant = _pick(d, ["ID", "id"])
	if typeof(id_v) != TYPE_STRING or String(id_v).strip_edges().is_empty():
		push_warning("[farm] 作物条目缺少有效 ID，跳过")
		return {}
	var id: String = String(id_v).strip_edges()

	# ---- name ----
	var crop_name: String = id
	var name_v: Variant = _pick(d, ["NAME", "name"])
	if typeof(name_v) == TYPE_STRING and not String(name_v).strip_edges().is_empty():
		crop_name = String(name_v)
	elif name_v != null:
		push_warning("[farm] 作物 %s 的 NAME 异常，改用 id" % id)

	# ---- grow_full ----
	var grow_full: float = 45.0
	var grow_v: Variant = _pick(d, ["GROW_FULL_SEC", "grow_full"])
	if typeof(grow_v) == TYPE_FLOAT or typeof(grow_v) == TYPE_INT:
		grow_full = maxf(float(grow_v), 0.001)
	elif grow_v != null:
		push_warning("[farm] 作物 %s 的 GROW_FULL_SEC 异常，用默认 45.0" % id)

	# ---- thresholds ----
	var thresholds: Array[float] = [0.0, 0.3, 0.6, 1.0]
	var th_v: Variant = _pick(d, ["STAGE_THRESHOLDS", "thresholds"])
	if typeof(th_v) == TYPE_ARRAY:
		var arr: Array = th_v
		var tmp: Array[float] = []
		var ok: bool = true
		for x in arr:
			if typeof(x) == TYPE_FLOAT or typeof(x) == TYPE_INT:
				tmp.append(float(x))
			else:
				ok = false
				break
		if ok and tmp.size() >= 2:
			thresholds = tmp
		else:
			push_warning("[farm] 作物 %s 的 STAGE_THRESHOLDS 无效，用默认" % id)
	elif th_v != null:
		push_warning("[farm] 作物 %s 的 STAGE_THRESHOLDS 类型异常，用默认" % id)

	# ---- stage_scales ----
	var stage_scales: Array[float] = [0.2, 0.45, 0.75, 1.0]
	var sc_v: Variant = _pick(d, ["STAGE_SCALES", "stage_scales"])
	if typeof(sc_v) == TYPE_ARRAY:
		var arr: Array = sc_v
		var tmp: Array[float] = []
		var ok: bool = true
		for x in arr:
			if typeof(x) == TYPE_FLOAT or typeof(x) == TYPE_INT:
				tmp.append(float(x))
			else:
				ok = false
				break
		if ok and not tmp.is_empty():
			stage_scales = tmp
		else:
			push_warning("[farm] 作物 %s 的 STAGE_SCALES 无效，用默认" % id)
	elif sc_v != null:
		push_warning("[farm] 作物 %s 的 STAGE_SCALES 类型异常，用默认" % id)

	# ---- stage_colors ----
	var stage_colors: Array[Color] = [
		Color(0.55, 0.76, 0.31, 1.0),
		Color(0.30, 0.69, 0.31, 1.0),
		Color(0.65, 0.73, 0.26, 1.0),
		Color(0.95, 0.78, 0.33, 1.0),
	]
	var col_v: Variant = _pick(d, ["STAGE_COLORS", "stage_colors"])
	if typeof(col_v) == TYPE_ARRAY:
		var arr: Array = col_v
		var tmp: Array[Color] = []
		var ok: bool = true
		for x in arr:
			var c: Variant = _parse_color(x)
			if c is Color:
				tmp.append(c)
			else:
				ok = false
				break
		if ok and not tmp.is_empty():
			stage_colors = tmp
		else:
			push_warning("[farm] 作物 %s 的 STAGE_COLORS 无效，用默认" % id)
	elif col_v != null:
		push_warning("[farm] 作物 %s 的 STAGE_COLORS 类型异常，用默认" % id)

	# ---- stage_names ----
	var stage_names: Array[String] = ["芽", "苗", "抽穗", "成熟"]
	var sn_v: Variant = _pick(d, ["STAGE_NAMES", "stage_names"])
	if typeof(sn_v) == TYPE_ARRAY:
		var arr: Array = sn_v
		var tmp: Array[String] = []
		for x in arr:
			if typeof(x) == TYPE_STRING:
				tmp.append(String(x))
		if not tmp.is_empty():
			stage_names = tmp
		else:
			push_warning("[farm] 作物 %s 的 STAGE_NAMES 无效，用默认" % id)
	elif sn_v != null:
		push_warning("[farm] 作物 %s 的 STAGE_NAMES 类型异常，用默认" % id)

	# ---- mature_emission ----
	var mature_emission: Color = Color(0.95, 0.78, 0.33, 1.0)
	var em_v: Variant = _pick(d, ["MATURE_EMISSION", "mature_emission"])
	if em_v != null:
		var em_c: Variant = _parse_color(em_v)
		if em_c is Color:
			mature_emission = em_c
		else:
			push_warning("[farm] 作物 %s 的 MATURE_EMISSION 无效，用默认" % id)

	# ---- mature_emission_energy ----
	var mature_energy: float = 0.15
	var me_v: Variant = _pick(d, ["MATURE_EMISSION_ENERGY", "mature_emission_energy"])
	if typeof(me_v) == TYPE_FLOAT or typeof(me_v) == TYPE_INT:
		mature_energy = maxf(float(me_v), 0.0)
	elif me_v != null:
		push_warning("[farm] 作物 %s 的 MATURE_EMISSION_ENERGY 异常，用默认 0.15" % id)

	# ---- yield ----
	var yield_i: int = 1
	var yd_v: Variant = _pick(d, ["HARVEST_YIELD", "yield"])
	if typeof(yd_v) == TYPE_INT:
		yield_i = maxi(int(yd_v), 0)
	elif typeof(yd_v) == TYPE_FLOAT:
		# JSON 数字一律解析成浮点：整值浮点视为合法整数，不告警
		var fv: float = float(yd_v)
		if not is_equal_approx(fv, roundf(fv)):
			push_warning("[farm] 作物 %s 的 HARVEST_YIELD 有小数，自动取整" % id)
		yield_i = maxi(int(roundf(fv)), 0)
	elif yd_v != null:
		push_warning("[farm] 作物 %s 的 HARVEST_YIELD 异常，用默认 1" % id)

	# ---- hour_base_mul / hour_base_name ----
	var hour_base_mul: float = 0.85
	var hb_v: Variant = _pick(d, ["HOUR_BASE_MUL", "hour_base_mul"])
	if typeof(hb_v) == TYPE_FLOAT or typeof(hb_v) == TYPE_INT:
		hour_base_mul = maxf(float(hb_v), 0.0)
	elif hb_v != null:
		push_warning("[farm] 作物 %s 的 HOUR_BASE_MUL 异常，用默认 0.85" % id)

	var hour_base_name: String = "平"
	var hn_v: Variant = _pick(d, ["HOUR_BASE_NAME", "hour_base_name"])
	if typeof(hn_v) == TYPE_STRING:
		hour_base_name = String(hn_v)
	elif hn_v != null:
		push_warning("[farm] 作物 %s 的 HOUR_BASE_NAME 异常，用默认 平" % id)

	# ---- hour_bonus ----
	var hour_bonus: Array[Dictionary] = []
	var hbo_v: Variant = _pick(d, ["HOUR_BONUS", "hour_bonus"])
	if typeof(hbo_v) == TYPE_ARRAY:
		var arr: Array = hbo_v
		for raw in arr:
			if typeof(raw) != TYPE_DICTIONARY:
				push_warning("[farm] 作物 %s 的 HOUR_BONUS 存在非字典条目，跳过" % id)
				continue
			var hd: Dictionary = raw
			var from_v: Variant = _pick(hd, ["FROM", "from"])
			var to_v: Variant = _pick(hd, ["TO", "to"])
			if not (typeof(from_v) == TYPE_FLOAT or typeof(from_v) == TYPE_INT):
				push_warning("[farm] 作物 %s 的 HOUR_BONUS 条目缺少 FROM，丢弃" % id)
				continue
			if not (typeof(to_v) == TYPE_FLOAT or typeof(to_v) == TYPE_INT):
				push_warning("[farm] 作物 %s 的 HOUR_BONUS 条目缺少 TO，丢弃" % id)
				continue
			var bidx_mul: float = 1.0
			var mul_v: Variant = _pick(hd, ["MUL", "mul"])
			if typeof(mul_v) == TYPE_FLOAT or typeof(mul_v) == TYPE_INT:
				bidx_mul = float(mul_v)
			else:
				push_warning("[farm] 作物 %s 的 HOUR_BONUS 条目 MUL 异常，用 1.0" % id)
			var bidx_name: String = ""
			var bn_v: Variant = _pick(hd, ["NAME", "name"])
			if typeof(bn_v) == TYPE_STRING:
				bidx_name = String(bn_v)
			hour_bonus.append({
				"from": float(from_v),
				"to": float(to_v),
				"mul": bidx_mul,
				"name": bidx_name,
			})
	elif hbo_v != null:
		push_warning("[farm] 作物 %s 的 HOUR_BONUS 类型异常，按空处理" % id)

	# ---- seed / product（种子物品 id / 收获产物物品 id）----
	var seed_id: String = ""
	var sd_v: Variant = _pick(d, ["SEED", "seed"])
	if typeof(sd_v) == TYPE_STRING:
		seed_id = String(sd_v)
	var product_id: String = "rice"
	var pd_v: Variant = _pick(d, ["PRODUCT", "product"])
	if typeof(pd_v) == TYPE_STRING and String(pd_v).strip_edges() != "":
		product_id = String(pd_v)

	return {
		"id": id,
		"name": crop_name,
		"seed": seed_id,
		"product": product_id,
		"grow_full": grow_full,
		"thresholds": thresholds,
		"stage_scales": stage_scales,
		"stage_colors": stage_colors,
		"stage_names": stage_names,
		"mature_emission": mature_emission,
		"mature_emission_energy": mature_energy,
		"yield": yield_i,
		"hour_base_mul": hour_base_mul,
		"hour_base_name": hour_base_name,
		"hour_bonus": hour_bonus,
	}

# ----------------------------------------------------------------------------
# 作用：大小写兼容地从字典里取第一个存在的键。
# 大白话：表里写 ID 还是 id 都认。
# 上游：_normalize_crop。
# 下游：归一化结果。
# ----------------------------------------------------------------------------
func _pick(d: Dictionary, keys: Array) -> Variant:
	for k in keys:
		if d.has(k):
			return d[k]
	return null

# ----------------------------------------------------------------------------
# 作用：把 3/4 长度数值数组或 "#RRGGBB" 字符串解析成 Color，失败返回 null。
# 大白话：颜色怎么写都尽量认，认不出就交给上层用默认色。
# 上游：_normalize_crop。
# 下游：stage_colors / mature_emission 归一化结果。
# ----------------------------------------------------------------------------
func _parse_color(v: Variant) -> Variant:
	if typeof(v) == TYPE_STRING:
		var s: String = String(v).strip_edges()
		if Color.html_is_valid(s):
			return Color.html(s)
		return null
	if typeof(v) == TYPE_ARRAY:
		var arr: Array = v
		if arr.size() == 3 or arr.size() == 4:
			var nums: Array[float] = []
			for x in arr:
				if typeof(x) == TYPE_FLOAT or typeof(x) == TYPE_INT:
					nums.append(float(x))
				else:
					return null
			if nums.size() == 3:
				return Color(nums[0], nums[1], nums[2], 1.0)
			return Color(nums[0], nums[1], nums[2], nums[3])
	return null

# ----------------------------------------------------------------------------
# 作用：构造内置灵稻定义（与 crops.json 第一项一致），用于文件缺失兜底。
# 大白话：表坏了也至少有灵稻能种。
# 上游：_load_crops 在 _crops 为空时调用。
# 下游：_crops[0]。
# ----------------------------------------------------------------------------
func _builtin_lingdao() -> Dictionary:
	var raw: Dictionary = {
		"ID": "lingdao",
		"NAME": "灵稻",
		"SEED": "lingdao_seed",
		"PRODUCT": "rice",
		"GROW_FULL_SEC": 45.0,
		"STAGE_THRESHOLDS": [0.0, 0.3, 0.6, 1.0],
		"STAGE_NAMES": ["芽", "苗", "抽穗", "成熟"],
		"STAGE_SCALES": [0.2, 0.45, 0.75, 1.0],
		"STAGE_COLORS": [
			[0.55, 0.76, 0.31, 1.0],
			[0.30, 0.69, 0.31, 1.0],
			[0.65, 0.73, 0.26, 1.0],
			[0.95, 0.78, 0.33, 1.0],
		],
		"MATURE_EMISSION": [0.95, 0.78, 0.33, 1.0],
		"MATURE_EMISSION_ENERGY": 0.15,
		"HARVEST_YIELD": 1,
		"HOUR_BASE_MUL": 0.85,
		"HOUR_BASE_NAME": "平",
		"HOUR_BONUS": [
			{"FROM": 5.0, "TO": 8.0, "MUL": 1.6, "NAME": "晨"},
			{"FROM": 11.0, "TO": 14.0, "MUL": 1.0, "NAME": "午"},
			{"FROM": 17.0, "TO": 20.0, "MUL": 0.7, "NAME": "昏"},
			{"FROM": 23.0, "TO": 24.0, "MUL": 0.5, "NAME": "夜"},
			{"FROM": 0.0, "TO": 5.0, "MUL": 0.5, "NAME": "夜"},
		],
	}
	var c: Dictionary = _normalize_crop(raw)
	if not c.is_empty():
		return c
	push_error("[farm] 内置灵稻归一化失败，启用极简兜底")
	var th: Array[float] = [0.0, 1.0]
	var sc: Array[float] = [0.2, 0.9]
	var cols: Array[Color] = [Color(0.55, 0.76, 0.31, 1.0), Color(0.95, 0.78, 0.33, 1.0)]
	var names: Array[String] = ["芽", "成熟"]
	var hb: Array[Dictionary] = []
	return {
		"id": "lingdao",
		"name": "灵稻",
		"grow_full": 45.0,
		"thresholds": th,
		"stage_scales": sc,
		"stage_colors": cols,
		"stage_names": names,
		"mature_emission": Color(0.95, 0.78, 0.33, 1.0),
		"mature_emission_energy": 0.15,
		"yield": 1,
		"hour_base_mul": 0.85,
		"hour_base_name": "平",
		"hour_bonus": hb,
	}

# ----------------------------------------------------------------------------
# 作用：按 _default_crop_id 取默认作物，找不到就用第一条。
# 大白话：配置写错作物名也不崩，随便给一种能种的。
# 上游：_crops / _default_crop_id。
# 下游：_plant / _hour_rate / _plot_crop。
# ----------------------------------------------------------------------------
func _default_crop() -> Dictionary:
	for c in _crops:
		if String(c.get("id", "")) == _default_crop_id:
			return c
	if _crops.is_empty():
		return {}
	return _crops[0]

# ----------------------------------------------------------------------------
# 作用：取某地块当前种的作物定义，没有就退回默认作物。
# 大白话：田里种了什么就用什么的数据。
# 上游：plot["crop"]。
# 下游：_stage_index / _apply_plant_visual / _advance_growth / _harvest。
# ----------------------------------------------------------------------------
func _plot_crop(plot: Dictionary) -> Dictionary:
	var c: Variant = plot.get("crop", null)
	if typeof(c) == TYPE_DICTIONARY:
		var cd: Dictionary = c
		if not cd.is_empty():
			return cd
	return _default_crop()

# ----------------------------------------------------------------------------
# 作用：取作物最大阶段下标（由 thresholds 长度决定）。
# 大白话：这作物一共几段。
# 上游：crop["thresholds"]。
# 下游：_stage_index / _apply_plant_visual。
# ----------------------------------------------------------------------------
func _max_stage(crop: Dictionary) -> int:
	var t_v: Variant = crop.get("thresholds", [])
	if typeof(t_v) == TYPE_ARRAY:
		var t: Array = t_v
		return maxi(t.size() - 1, 0)
	return 0

# ----------------------------------------------------------------------------
# 作用：按配置生成 _grid_n × _grid_n 地块，中心对齐 _field_center。
# 大白话：把九块土铺到广场上。
# 上游：_grid_n / _plot_size / _plot_gap / _plot_thick / _field_center。
# 下游：_plots（center/mesh/plant/progress/stage）。
# ----------------------------------------------------------------------------
func _build_plots() -> void:
	_plots.clear()
	_hover_index = -1
	var half: float = float(_grid_n - 1) * 0.5
	var step: float = _plot_size + _plot_gap
	for i in _grid_n:
		for j in _grid_n:
			var center: Vector3 = _field_center + Vector3(
				(float(i) - half) * step, 0.0, (float(j) - half) * step
			)
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.name = "Plot_%d_%d" % [i, j]
			var box: BoxMesh = BoxMesh.new()
			box.size = Vector3(_plot_size, _plot_thick, _plot_size)
			mi.mesh = box
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.albedo_color = PLOT_COLOR
			mat.roughness = 0.95
			mi.material_override = mat
			mi.position = center + Vector3(0.0, _plot_thick * 0.5, 0.0)
			add_child(mi)
			_plots.append({
				"center": center,
				"mesh": mi,
				"plant": null,
				"progress": 0.0,
				"stage": 0,
			})

# ----------------------------------------------------------------------------
# 作用：每帧算时段倍率 → 推进生长 → 广播倍率变化 → 更新悬停。
# 大白话：田里作物一直在偷偷长，鼠标指哪块就亮哪块。
# 上游：GameTime / GlobalParams / 鼠标与相机。
# 下游：_hour_rate / _advance_growth / Events / _update_hover。
# ----------------------------------------------------------------------------
func _process(delta: float) -> void:
	var rate: Dictionary = _hour_rate()
	var mul: float = float(rate.get("mul", 1.0))
	var period: String = String(rate.get("period", ""))
	_advance_growth(delta, mul)
	if absf(mul - _last_mul) > 0.01 or period != _last_period:
		_last_mul = mul
		_last_period = period
		Events.emit_event("farm_hour_rate", {"mul": mul, "period": period})
	_update_hover()

# ----------------------------------------------------------------------------
# 作用：用默认作物的 HOUR_BONUS 命中当前游戏小时，返回 {mul, period}。
# 大白话：现在几点，作物就按这个时段倍率长。
# 上游：_default_crop()、GameTime.GAME_HOUR。
# 下游：_process（生长倍率）、farm_hour_rate 事件。
# ----------------------------------------------------------------------------
func _hour_rate() -> Dictionary:
	var crop: Dictionary = _default_crop()
	var base_mul: float = float(crop.get("hour_base_mul", 0.85))
	var base_name: String = String(crop.get("hour_base_name", "平"))
	var hour: float = fposmod(float(GameTime.GAME_HOUR), 24.0)
	var bonus_v: Variant = crop.get("hour_bonus", [])
	if typeof(bonus_v) == TYPE_ARRAY:
		var arr: Array = bonus_v
		for b in arr:
			if typeof(b) != TYPE_DICTIONARY:
				continue
			var bd: Dictionary = b
			var from_h: float = float(bd.get("from", 0.0))
			var to_h: float = float(bd.get("to", 0.0))
			if hour >= from_h and hour < to_h:
				return {
					"mul": float(bd.get("mul", 1.0)),
					"period": String(bd.get("name", base_name)),
				}
	return {"mul": base_mul, "period": base_name}

# ----------------------------------------------------------------------------
# 作用：非暂停时按 delta / grow_full * 时段倍率 * 时间缩放推进地块进度。
# 大白话：作物慢慢长大，阶段变了就换个样子。
# 上游：_process 传入的 delta 与 mul、GameTime.IS_PAUSED、GlobalParams.TIME_SPEED_SCALE。
# 下游：plot["progress"] / plot["stage"] / _apply_plant_visual。
# ----------------------------------------------------------------------------
func _advance_growth(delta: float, hour_mul: float) -> void:
	if bool(GameTime.IS_PAUSED):
		return
	var speed: float = clampf(float(GlobalParams.TIME_SPEED_SCALE), 0.0, 20.0)
	if speed <= 0.0:
		return
	for i in _plots.size():
		var plot: Dictionary = _plots[i]
		if plot.get("plant") == null:
			continue
		var progress: float = float(plot.get("progress", 0.0))
		if progress >= 1.0:
			continue
		var crop: Dictionary = _plot_crop(plot)
		var grow_full: float = maxf(float(crop.get("grow_full", 45.0)), 0.001)
		progress = minf(progress + delta / grow_full * hour_mul * speed, 1.0)
		plot["progress"] = progress
		var new_stage: int = _stage_index(plot)
		if new_stage != int(plot.get("stage", 0)):
			plot["stage"] = new_stage
			_apply_plant_visual(plot)

# ----------------------------------------------------------------------------
# 作用：用地块进度与作物 thresholds 算出当前阶段下标。
# 大白话：现在长到第几段了。
# 上游：plot["progress"] / _plot_crop。
# 下游：_advance_growth / _apply_plant_visual。
# ----------------------------------------------------------------------------
func _stage_index(plot: Dictionary) -> int:
	var crop: Dictionary = _plot_crop(plot)
	var th_v: Variant = crop.get("thresholds", [])
	if typeof(th_v) != TYPE_ARRAY:
		return 0
	var th: Array = th_v
	if th.is_empty():
		return 0
	var progress: float = clampf(float(plot.get("progress", 0.0)), 0.0, 1.0)
	if progress >= 0.9999:
		return th.size() - 1
	var idx: int = 0
	for i in th.size():
		if progress >= float(th[i]):
			idx = i
		else:
			break
	return idx

# ----------------------------------------------------------------------------
# 作用：按阶段刷新植物竖直缩放、颜色、成熟自发光。
# 大白话：长到第几段就变多高、变什么颜色，成熟了会发光。
# 上游：plot["stage"] / _plot_crop。
# 下游：plant 的 MeshInstance3D 与 StandardMaterial3D。
# ----------------------------------------------------------------------------
func _apply_plant_visual(plot: Dictionary) -> void:
	var plant_v: Variant = plot.get("plant", null)
	if not (plant_v is MeshInstance3D):
		return
	var plant: MeshInstance3D = plant_v
	var crop: Dictionary = _plot_crop(plot)
	var max_stage: int = _max_stage(crop)
	var stage: int = clampi(int(plot.get("stage", 0)), 0, max_stage)

	# 竖直缩放（x/z 恒为 1）
	var scale_y: float = 1.0
	var scales_v: Variant = crop.get("stage_scales", [])
	if typeof(scales_v) == TYPE_ARRAY:
		var scales: Array = scales_v
		if not scales.is_empty():
			var sv: Variant = scales[clampi(stage, 0, scales.size() - 1)]
			if typeof(sv) == TYPE_FLOAT or typeof(sv) == TYPE_INT:
				scale_y = maxf(float(sv), 0.01)
	plant.scale = Vector3(1.0, scale_y, 1.0)
	# 网格以中心为原点缩放：把节点抬到「地块顶面 + 半高」，底部永远贴地
	var center: Vector3 = plot.get("center", Vector3.ZERO)
	plant.position = Vector3(center.x, _plot_thick + 0.5 * scale_y, center.z)

	# 颜色 + 成熟自发光
	var mat: StandardMaterial3D = _ensure_material(plant)
	var albedo: Color = Color(0.55, 0.76, 0.31, 1.0)
	var colors_v: Variant = crop.get("stage_colors", [])
	if typeof(colors_v) == TYPE_ARRAY:
		var cols: Array = colors_v
		if not cols.is_empty():
			var cv: Variant = cols[clampi(stage, 0, cols.size() - 1)]
			if cv is Color:
				albedo = cv
	mat.albedo_color = albedo
	mat.roughness = 0.8
	if stage >= max_stage:
		mat.emission_enabled = true
		var em_v: Variant = crop.get("mature_emission", Color(0.95, 0.78, 0.33, 1.0))
		if em_v is Color:
			mat.emission = em_v
		mat.emission_energy_multiplier = maxf(float(crop.get("mature_emission_energy", 0.15)), 0.0)
	else:
		mat.emission_enabled = false

# ----------------------------------------------------------------------------
# 作用：确保 MeshInstance3D 上有一个可改的 StandardMaterial3D。
# 大白话：没有材质就建一个，有就用现成的。
# 上游：_apply_plant_visual / _paint_plot。
# 下游：返回的材质实例。
# ----------------------------------------------------------------------------
func _ensure_material(mi: MeshInstance3D) -> StandardMaterial3D:
	var m: Material = mi.material_override
	if m is StandardMaterial3D:
		return m as StandardMaterial3D
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mi.material_override = mat
	return mat

# ----------------------------------------------------------------------------
# 作用：每帧做悬停拾取，UI 挡住时清空悬停。
# 大白话：鼠标指到哪块田，哪块就亮；鼠标在 UI 上就不亮。
# 上游：Viewport 的 hovered control / 当前相机 / 鼠标位置。
# 下游：_ray_pick / _set_hover。
# ----------------------------------------------------------------------------
func _update_hover() -> void:
	if _is_menu_open():
		_set_hover(-1)
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	if vp.gui_get_hovered_control() != null:
		_set_hover(-1)
		return
	var cam: Camera3D = vp.get_camera_3d()
	if cam == null:
		_set_hover(-1)
		return
	var mpos: Vector2 = vp.get_mouse_position()
	var origin: Vector3 = cam.project_ray_origin(mpos)
	var dir: Vector3 = cam.project_ray_normal(mpos)
	_set_hover(_ray_pick(origin, dir))

# ----------------------------------------------------------------------------
# 作用：射线与所有地块拾取 AABB 求最近命中，返回地块下标（-1 为无）。
# 大白话：从鼠标打进场景，看打中哪块田，取最近的那块。
# 上游：相机射线 origin/dir。
# 下游：_update_hover / _unhandled_input。
# ----------------------------------------------------------------------------
func _ray_pick(origin: Vector3, dir: Vector3) -> int:
	var best: int = -1
	var best_t: float = INF
	for i in _plots.size():
		var plot: Dictionary = _plots[i]
		var center: Vector3 = plot.get("center", Vector3.ZERO)
		var aabb: AABB = AABB(
			center + Vector3(-PICK_HALF.x, PICK_BOX_BOTTOM, -PICK_HALF.z),
			Vector3(PICK_HALF.x * 2.0, PICK_BOX_HEIGHT, PICK_HALF.z * 2.0)
		)
		var hit: Variant = aabb.intersects_ray(origin, dir)
		if hit != null:
			var t: float = origin.distance_to(hit as Vector3)
			if t < best_t:
				best_t = t
				best = i
	return best

# ----------------------------------------------------------------------------
# 作用：切换悬停地块，恢复旧地块本色、给新地块亮色，并更新光标。
# 大白话：鼠标走开旧田恢复，走到新田就亮起来。
# 上游：_update_hover。
# 下游：_paint_plot / _update_cursor。
# ----------------------------------------------------------------------------
func _set_hover(idx: int) -> void:
	if idx == _hover_index:
		return
	if _hover_index >= 0 and _hover_index < _plots.size():
		_paint_plot(_plots[_hover_index], false)
	_hover_index = idx
	if _hover_index >= 0 and _hover_index < _plots.size():
		_paint_plot(_plots[_hover_index], true)
	_update_cursor()

# ----------------------------------------------------------------------------
# 作用：给地块上色（悬停色 / 湿土色 / 普通土色）。
# 大白话：亮的就是鼠标指着，深的就是种了东西。
# 上游：_set_hover / _plant / _harvest。
# 下游：地块 mesh 的材质 albedo。
# ----------------------------------------------------------------------------
func _paint_plot(plot: Dictionary, hover: bool) -> void:
	var mesh_v: Variant = plot.get("mesh", null)
	if not (mesh_v is MeshInstance3D):
		return
	var mesh: MeshInstance3D = mesh_v
	var mat: StandardMaterial3D = _ensure_material(mesh)
	if hover:
		mat.albedo_color = PLOT_HOVER_COLOR
	elif plot.get("plant") != null:
		mat.albedo_color = PLOT_PLANTED_COLOR
	else:
		mat.albedo_color = PLOT_COLOR

# ----------------------------------------------------------------------------
# 作用：按悬停状态设置手型光标，只在自己设过时才恢复箭头。
# 大白话：指到田上变小手，离开变回箭头，别乱改别人设的光标。
# 上游：_set_hover。
# 下游：Input 默认光标形状。
# ----------------------------------------------------------------------------
func _update_cursor() -> void:
	var want_hand: bool = _hover_index >= 0
	if want_hand == _cursor_hand:
		return
	if want_hand:
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
		_cursor_hand = true
	else:
		if _cursor_hand:
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		_cursor_hand = false

# ----------------------------------------------------------------------------
# 作用：左键按下时拾取地块，命中才处理并消耗输入。
# 大白话：点田才有反应，点空地/UI 什么都不发生。
# 上游：输入系统。
# 下游：_on_plot_clicked / set_input_as_handled。
# ----------------------------------------------------------------------------
# 作用：收到输入路由器的鼠标点击，只处理右键（上下文交互）。
# 大白话：左键留给选择与 UI，种田收田一律右键点。
# 上游：Events("mouse_click")。下游：_ray_pick、_on_plot_clicked。
# ----------------------------------------------------------------------------
func _on_mouse_click(payload: Dictionary) -> void:
	if _is_menu_open():
		return
	if str(payload.get("button", "")) != "right":
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var cam: Camera3D = vp.get_camera_3d()
	if cam == null:
		return
	var pos: Vector2 = payload.get("position", Vector2.ZERO)
	var idx: int = _ray_pick(cam.project_ray_origin(pos), cam.project_ray_normal(pos))
	if idx >= 0:
		_on_plot_clicked(idx)

# ----------------------------------------------------------------------------
# 作用：收到独立交互键（F），对悬停地块执行动作。
# 大白话：懒得点右键时，指哪按 F 也行。
# 上游：Events("interact")。下游：_on_plot_clicked。
# ----------------------------------------------------------------------------
func _on_interact(_payload: Dictionary) -> void:
	if _is_menu_open():
		return
	if _hover_index >= 0:
		_on_plot_clicked(_hover_index)

# ----------------------------------------------------------------------------
# 作用：菜单或对话是否打开（拉模式查询）。
# 大白话：菜单或对话挡着就别种地。
# 上游：Services("menu"/"dialogue")。下游：本模块全部输入回调。
# ----------------------------------------------------------------------------
func _is_menu_open() -> bool:
	var menu: Node = Services.get_service("menu")
	if menu != null and menu.has_method("is_open") and bool(menu.call("is_open")):
		return true
	var dlg: Node = Services.get_service("dialogue")
	return dlg != null and dlg.has_method("is_open") and bool(dlg.call("is_open"))

# ----------------------------------------------------------------------------
func _on_plot_clicked(idx: int) -> void:
	if idx < 0 or idx >= _plots.size():
		return
	var plot: Dictionary = _plots[idx]
	if plot.get("plant") == null:
		_plant(idx)
		return
	if float(plot.get("progress", 0.0)) >= 0.9999:
		_harvest(idx)

# ----------------------------------------------------------------------------
# 作用：在指定地块播种（建植物 MeshInstance3D，进度归零并刷新视觉）。
# 大白话：空地插一根小苗，还是第一阶段的样子。
# 上游：_on_plot_clicked。
# 下游：plot 的 plant/crop/progress/stage + _apply_plant_visual。
# ----------------------------------------------------------------------------
func _plant(idx: int) -> void:
	if idx < 0 or idx >= _plots.size():
		return
	var plot: Dictionary = _plots[idx]
	# 交互校验：严格模式下只认快捷栏选中格，拿不到就拒绝，绝不改用别的格子
	var crop: Dictionary = _resolve_plant_crop()
	if crop.is_empty():
		return
	# 扣种子：只扣选中格，扣不到就拒绝
	var inv: Object = Services.get_service("inventory")
	if inv != null and inv.has_method("consume_selected"):
		if not bool(inv.call("consume_selected", 1)):
			_deny("种子不足")
			return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Plant_%d" % idx
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.22, 1.0, 0.22)
	mi.mesh = box
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.roughness = 0.8
	mi.material_override = mat
	var center: Vector3 = plot.get("center", Vector3.ZERO)
	mi.position = center + Vector3(0.0, _plot_thick, 0.0)
	add_child(mi)
	plot["plant"] = mi
	plot["crop"] = crop
	plot["progress"] = 0.0
	plot["stage"] = 0
	_apply_plant_visual(plot)
	_paint_plot(plot, _hover_index == idx)

## 作用：决定这次播种用哪个作物；严格模式下只认快捷栏选中格的物品。
## 大白话：手上拿着什么种子就种什么，没拿种子就别种。
## 上游：_plant()。下游：Services.get_service()、_global_flag()、_deny()。
func _resolve_plant_crop() -> Dictionary:
	var inv: Object = Services.get_service("inventory")
	if inv == null or not inv.has_method("selected_item"):
		return _default_crop()

	var sid: String = String(inv.call("selected_item"))
	if not _global_flag("INTERACT_REQUIRE_HELD_ITEM", true):
		# 旧宽松行为：有手持物就按它找作物，否则退回默认作物。
		if sid != "":
			for c in _crops:
				if String(c.get("seed", "")) == sid:
					return c
		return _default_crop()

	if sid == "":
		_deny("手上没有拿种子")
		return {}
	for c in _crops:
		if String(c.get("seed", "")) == sid:
			return c
	_deny("手里的东西不能种")
	return {}


## 作用：拒绝一次交互并给出提示（警告日志 + 可选左上角飘字）。
## 大白话：这事干不了，告诉玩家为什么。
## 上游：交互校验处。下游：push_warning()、toast.show_text()。
func _deny(reason: String) -> void:
	push_warning("[farm] 交互被拒绝：%s" % reason)
	if not _global_flag("INTERACT_TOAST_ON_DENY", true):
		return
	var toast: Object = Services.get_service("toast")
	if toast == null or not toast.has_method("show_text"):
		return
	toast.call("show_text", reason)


## 作用：从 /root/GlobalParams 读一个布尔开关；节点或属性缺失时返回 fallback。
## 大白话：去全局设置里翻开关，翻不到就按默认值来。
## 上游：_resolve_plant_crop()、_deny()。下游：get_node_or_null()。
func _global_flag(flag_name: String, fallback: bool) -> bool:
	var gp: Node = get_node_or_null("/root/GlobalParams")
	if gp == null:
		return fallback
	var raw: Variant = gp.get(flag_name)
	if raw == null:
		return fallback
	return bool(gp.get(flag_name))


# ----------------------------------------------------------------------------
# 作用：收获成熟作物，累加 _rice_count 并广播 rice_changed，地块复位。
# 大白话：成熟的作物收走，总稻谷数增加，田里恢复成湿土。
# 上游：_on_plot_clicked。
# 下游：Events.emit_event("rice_changed")、地块材质。
# ----------------------------------------------------------------------------
func _harvest(idx: int) -> void:
	if idx < 0 or idx >= _plots.size():
		return
	var plot: Dictionary = _plots[idx]
	var crop: Dictionary = _plot_crop(plot)
	var gain: int = maxi(int(crop.get("yield", 1)), 0)
	var plant_v: Variant = plot.get("plant", null)
	if plant_v is MeshInstance3D:
		var plant: MeshInstance3D = plant_v
		plant.queue_free()
	plot["plant"] = null
	plot["progress"] = 0.0
	plot["stage"] = 0
	var product_id: String = String(crop.get("product", "rice"))
	if product_id == "":
		product_id = "rice"
	var inv: Object = Services.get_service("inventory")
	if inv != null and inv.has_method("add"):
		inv.call("add", product_id, gain)
	var total: int = 0
	if inv != null and inv.has_method("count"):
		total = int(inv.call("count", "rice"))
	Events.emit_event("rice_changed", {"total": total})
	_paint_plot(plot, _hover_index == idx)

# ----------------------------------------------------------------------------
# 作用：节点退出时若自己设过手型光标，恢复箭头。
# 大白话：我走之前把光标还原，别留个手型给别人。
# 上游：场景树移除本节点。
# 下游：Input 默认光标形状。
# ----------------------------------------------------------------------------
func _exit_tree() -> void:
	if _cursor_hand:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		_cursor_hand = false
