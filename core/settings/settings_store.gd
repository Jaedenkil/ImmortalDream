extends Node

# ============================================================
# 功能链：settings_defaults.gd（默认值基线） → Settings（校验 / 生效 / 落盘） → InputMap / DisplayServer / AudioServer / Config
# 上游：res://data/config/base/settings_defaults.gd（只读，不改）
# 下游：modules/ui/menu_controller.gd（设置面板 / 改键）；任意业务读 Settings.get_value()
# 大白话：全项目设置的“唯一真相”。谁改设置都走这里，它负责兜底校验 → 立刻生效 → 存盘。
# ============================================================

signal setting_changed(id: String, value: Variant)
signal action_rebound(action: String, key: int)
signal settings_reset()

const DEFAULTS = preload("res://data/config/base/settings_defaults.gd")
const CFG_PATH := "user://settings.cfg"

var _values: Dictionary = {}      # item id -> 值
var _binds: Dictionary = {}       # action -> 物理键码 int
var _cfg: ConfigFile = null       # 落盘句柄

# ------------------------------------------------------------
# 作用：启动流程：填默认 → 读盘覆盖 → 建 InputMap → 全部生效
# 大白话：先把出厂设置摆好，再看用户存过啥，最后一股脑应用到引擎。
# 上游：DEFAULTS
# 下游：整个项目启动后的输入 / 显示 / 音量状态
# ------------------------------------------------------------
func _ready() -> void:
	_fill_defaults()
	_load_cfg()
	_build_input_map()
	_ensure_content_scale()
	_apply_all()
	_apply_item("window_mode", _values.get("window_mode", "窗口"))


# ------------------------------------------------------------
# 作用：把所有设置项与键位先填成基线默认值（不落盘、不生效）
# 大白话：先把“出厂设置”摆好，后面读盘读到啥再覆盖。
# 上游：DEFAULTS.ITEMS / DEFAULTS.ACTIONS
# 下游：_ready / restore_all_defaults
# ------------------------------------------------------------
func _fill_defaults() -> void:
	_values.clear()
	_binds.clear()
	var defs := _items_map()
	for id in defs.keys():
		var def: Dictionary = defs[id]
		if String(def.get("type", "")) == "keybinds":
			continue
		_values[String(id)] = _default_of(def)
	for a in DEFAULTS.ACTIONS.keys():
		_binds[String(a)] = int(DEFAULTS.ACTIONS[a])


# ------------------------------------------------------------
# 作用：把 DEFAULTS.ITEMS 归一化成 id -> 定义字典
# 大白话：不管基线表是字典还是数组，这里都转成好查的样子。
# 上游：DEFAULTS.ITEMS
# 下游：_fill_defaults / item_def / items_in_group
# ------------------------------------------------------------
func _items_map() -> Dictionary:
	var src = DEFAULTS.ITEMS
	if src is Dictionary:
		return src
	var out: Dictionary = {}
	if src is Array:
		for e in src:
			if e is Dictionary and e.has("id"):
				out[String(e["id"])] = e
	return out


# ------------------------------------------------------------
# 作用：取某个 item 定义的默认值（没写 default 就按类型兜一个）
# 大白话：基线表偷懒没给默认值时，这里替它补一个安全值。
# 上游：DEFAULTS
# 下游：_fill_defaults / _sanitize
# ------------------------------------------------------------
func _default_of(def: Dictionary) -> Variant:
	if def.has("default"):
		return def["default"]
	match String(def.get("type", "")):
		"choice":
			var opts: Array = def.get("options", [])
			return opts[0] if opts.size() > 0 else ""
		"slider":
			return def.get("min", 0.0)
		"toggle":
			return false
	return null


# ------------------------------------------------------------
# 作用：读设置值
# 大白话：要设置值就喊我，没存过给你 null。
# 上游：调用方
# 下游：无
# ------------------------------------------------------------
func get_value(id: String) -> Variant:
	return _values.get(id, null)


# ------------------------------------------------------------
# 作用：设置一项值：校验 → 存 → 生效 → 落盘 → 发信号
# 大白话：改设置只走这一条路，改完立刻起作用并且马上存盘。
# 上游：menu_controller 设置面板 / 业务代码
# 下游：_apply_item / _save_cfg / setting_changed
# ------------------------------------------------------------
func set_value(id: String, value: Variant) -> void:
	var def := item_def(id)
	if def.is_empty():
		push_warning("[Settings] 未知设置项：%s" % id)
		return
	var res := _sanitize(id, value)
	if not bool(res.get("ok", false)):
		push_warning("[Settings] 设置项 %s 的值非法，已忽略：%s" % [id, str(value)])
		return
	var v = res.get("value")
	_values[id] = v
	_apply_item(id, v)
	_save_cfg()
	setting_changed.emit(id, v)


# ------------------------------------------------------------
# 作用：取某个 item 的定义字典
# 大白话：想看这项是啥类型、有啥选项，问这里。
# 上游：DEFAULTS.ITEMS
# 下游：set_value / menu_controller
# ------------------------------------------------------------
func item_def(id: String) -> Dictionary:
	var defs := _items_map()
	if defs.has(id):
		var d = defs[id]
		if d is Dictionary:
			return d
	return {}


# ------------------------------------------------------------
# 作用：返回全部分组定义
# 大白话：设置面板左边那一列分组，就是从这儿来的。
# 上游：DEFAULTS.GROUPS
# 下游：menu_controller
# ------------------------------------------------------------
func groups() -> Array:
	var g = DEFAULTS.GROUPS
	if g is Array:
		return g
	return []


# ------------------------------------------------------------
# 作用：返回某分组下的 item id 列表
# 大白话：点了哪个分组，就列出那个分组里的设置项。
# 上游：DEFAULTS.ITEMS
# 下游：menu_controller._build_rows
# ------------------------------------------------------------
func items_in_group(group_id: String) -> Array:
	var out: Array = []
	var defs := _items_map()
	for id in defs.keys():
		var def: Dictionary = defs[id]
		if String(def.get("group", "")) == group_id:
			out.append(String(id))
	return out


# ------------------------------------------------------------
# 作用：返回所有可重绑的动作名
# 大白话：键位页要列哪些动作，就从这儿拿。
# 上游：DEFAULTS.ACTIONS
# 下游：menu_controller._make_keybind_rows
# ------------------------------------------------------------
func action_list() -> Array:
	return DEFAULTS.ACTIONS.keys()


# ------------------------------------------------------------
# 作用：动作的显示名
# 大白话：把 action 翻译成人话给玩家看。
# 上游：DEFAULTS.ACTION_LABELS
# 下游：menu_controller / rebind_action 冲突提示
# ------------------------------------------------------------
func action_label(action: String) -> String:
	var labels = DEFAULTS.ACTION_LABELS
	if labels is Dictionary:
		return String(labels.get(action, action))
	return action


# ------------------------------------------------------------
# 作用：取动作当前绑定的物理键码
# 大白话：这个动作用哪个键？问这里。
# 上游：_binds
# 下游：menu_controller 键名显示
# ------------------------------------------------------------
func get_action_key(action: String) -> int:
	return int(_binds.get(action, 0))


# ------------------------------------------------------------
# 作用：重绑动作；挤占别人时按 swap 决定是拒绝还是交换
# 大白话：改键。撞车了，swap=false 就告诉你被谁占了；swap=true 就把俩键对调。
# 上游：menu_controller._complete_capture / _on_swap_pressed
# 下游：_apply_action / _save_cfg / action_rebound
# ------------------------------------------------------------
func rebind_action(action: String, key: int, swap: bool) -> String:
	if not DEFAULTS.ACTIONS.has(action):
		push_warning("[Settings] 未知动作：%s" % action)
		return ""
	if action == "ui_cancel":
		return ""  # 菜单键锁定，不可重绑
	if key <= 0:
		return ""

	var occupant := ""
	for a in _binds.keys():
		if String(a) == action:
			continue
		if int(_binds[a]) == key:
			occupant = String(a)
			break

	if occupant != "":
		if not swap:
			return action_label(occupant)
		# 交换：对方拿走本动作的旧键，绑定总数守恒
		var old_key := int(_binds.get(action, 0))
		_binds[occupant] = old_key
		_apply_action(occupant)
		action_rebound.emit(occupant, old_key)

	_binds[action] = key
	_apply_action(action)
	_save_cfg()
	action_rebound.emit(action, key)
	return ""


# ------------------------------------------------------------
# 作用：键位回到基线默认
# 大白话：改键改崩了？一键全恢复。
# 上游：menu_controller
# 下游：_build_input_map / _save_cfg / settings_reset
# ------------------------------------------------------------
func reset_keybinds() -> void:
	_binds.clear()
	for a in DEFAULTS.ACTIONS.keys():
		_binds[String(a)] = int(DEFAULTS.ACTIONS[a])
	_build_input_map()
	_save_cfg()
	settings_reset.emit()


# ------------------------------------------------------------
# 作用：值与键位全部回到默认，并全部应用
# 大白话：整个设置盘回出厂设置。
# 上游：menu_controller「恢复默认」
# 下游：_fill_defaults / _build_input_map / _apply_all / _save_cfg / settings_reset
# ------------------------------------------------------------
func restore_all_defaults() -> void:
	_fill_defaults()
	_build_input_map()
	_apply_all()
	_save_cfg()
	settings_reset.emit()


# ------------------------------------------------------------
# 作用：把值校验成“合法可存”的样子
# 大白话：不管外面塞进来啥脏数据，这里都会洗成能用的。
# 上游：set_value / _load_cfg
# 下游：无
# ------------------------------------------------------------
func _sanitize(id: String, value: Variant) -> Dictionary:
	var def := item_def(id)
	if def.is_empty():
		return {"ok": false, "value": null}
	var fallback = _default_of(def)
	match String(def.get("type", "")):
		"choice":
			var opts: Array = def.get("values", def.get("options", []))
			for o in opts:
				if o == value:
					return {"ok": true, "value": o}
			# 字符串数字之类的宽松匹配
			var sv := str(value)
			for o in opts:
				if str(o) == sv:
					return {"ok": true, "value": o}
			return {"ok": false, "value": fallback}
		"slider":
			var mn := float(def.get("min", 0.0))
			var mx := float(def.get("max", 100.0))
			var numeric: bool = (value is int) or (value is float) or (value is String and String(value).is_valid_float())
			var f := clampf(_as_float(value if numeric else fallback), mn, mx)
			if fallback is int:
				return {"ok": true, "value": int(roundf(f))}
			return {"ok": true, "value": f}
		"toggle":
			if value is bool:
				return {"ok": true, "value": value}
			if value is int or value is float:
				return {"ok": true, "value": float(value) != 0.0}
			if value is String:
				var s := String(value).to_lower()
				if s == "true" or s == "1":
					return {"ok": true, "value": true}
				if s == "false" or s == "0":
					return {"ok": true, "value": false}
			return {"ok": true, "value": bool(fallback)}
		_:
			return {"ok": true, "value": value}


# ------------------------------------------------------------
# 作用：宽松转 float
# 大白话：数字、数字字符串都能转，转不了给 0。
# 上游：_sanitize
# 下游：无
# ------------------------------------------------------------
func _as_float(v: Variant) -> float:
	if v is int or v is float:
		return float(v)
	if v is String and String(v).is_valid_float():
		return String(v).to_float()
	return 0.0


# ------------------------------------------------------------
# 作用：宽松转键码 int（非正数视为无效）
# 大白话：存盘里读出来的键码，怎么扭曲都给你掰成 int。
# 上游：_load_cfg
# 下游：无
# ------------------------------------------------------------
func _as_key(v: Variant) -> int:
	if v is int:
		return int(v)
	if v is float:
		return int(v)
	if v is String and String(v).is_valid_int():
		return String(v).to_int()
	return 0


# ------------------------------------------------------------
# 作用：让单个设置项在引擎里真正生效
# 大白话：改完值以后，真正去动显示模式 / 缩放 / 音量 / 皮肤。
# 上游：set_value / _apply_all
# 下游：DisplayServer / AudioServer / Config
# ------------------------------------------------------------
# 作用：锁定逻辑分辨率 640×360 与视口缩放架构（启动时一次）。
# 大白话：不管屏幕多大，世界和 UI 都按 360p 画，再由显示层放大——像素不随分辨率漂移。
# 上游：_ready
# 下游：Window.content_scale_*（拉伸方式由 pixel_stretch 设置控制）
# ------------------------------------------------------------
func _ensure_content_scale() -> void:
	var win := get_window()
	if win == null:
		return
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_size = Vector2i(640, 360)
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_factor = 1.0


# ------------------------------------------------------------
# 作用：让单个设置项在引擎里真正生效。
# 大白话：改完值以后，真正去动显示模式 / 分辨率 / 像素适配 / 音量 / 皮肤。
# 上游：set_value / _apply_all
# 下游：DisplayServer / Window / AudioServer / Config
# ------------------------------------------------------------
func _apply_item(id: String, value: Variant) -> void:
	match id:
		"window_mode":
			var s := String(value)
			# 编辑器嵌入式运行（Game Embed）被引擎锁死只允许窗口模式，提前拦截避免报错刷屏
			var win_emb := get_window()
			var embedded: bool = false
			if win_emb != null and win_emb.has_method("is_embedded"):
				embedded = bool(win_emb.call("is_embedded"))
			if embedded and not _token_match(s, ["窗口", "windowed"]):
				push_warning("[Settings] 嵌入式运行不支持全屏（Godot 限制）：请关闭编辑器游戏面板的「嵌入」后重试，或独立运行")
				return
			if _token_match(s, ["独占", "exclusive"]):
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
			elif _token_match(s, ["全屏", "fullscreen"]):
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			else:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				_apply_resolution(str(_values.get("resolution", "1280×720")))
		"resolution":
			_apply_resolution(str(value))
		"pixel_stretch":
			var win := get_window()
			if win == null:
				return
			var ps := String(value)
			if _token_match(ps, ["填充", "fractional"]):
				# 拉伸铺满：无视宽高比铺满窗口（比例不合时轻微变形）
				win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_FRACTIONAL
				win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
			elif _token_match(ps, ["扩展", "expand"]):
				# 扩展：无黑边、不变形，视野沿较长边扩展（像素仍为整数倍）
				win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
				win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
			else:
				# 整数：像素完美，非 16:9 窗口会有黑边
				win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
				win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		"fps_limit":
			var s := String(value)
			if s == "无限制" or s.to_lower().contains("unlimit"):
				Engine.max_fps = 0
			else:
				Engine.max_fps = maxi(s.to_int(), 0)
		"master_volume":
			_apply_bus_volume("Master", value)
		"music_volume":
			_apply_bus_volume("Music", value)
		"sfx_volume":
			_apply_bus_volume("SFX", value)
		"dev_overlay":
			pass  # 仅存值，无副作用
		"skin_debug":
			if Config != null:
				Config.set_skin(str(value))
		_:
			pass


# ------------------------------------------------------------
# 作用：按分辨率选项设置窗口大小并居中（仅窗口模式生效；全屏交给显示器原生分辨率）。
# 大白话：窗口模式选分辨率，窗口居中弹出来；全屏时自动铺满显示器。
# 上游：_apply_item（window_mode / resolution）
# 下游：DisplayServer
# ------------------------------------------------------------
func _apply_resolution(label: String) -> void:
	# 编辑器嵌入式运行不允许改窗口大小/位置（引擎限制），静默跳过避免刷日志
	var win := get_window()
	if win != null and win.has_method("is_embedded") and bool(win.call("is_embedded")):
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	var target := Vector2i(1280, 720)
	if _token_match(label, ["原生", "native", "screen"]):
		target = DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	else:
		var parts := label.split("×")
		if parts.size() == 2:
			var w := parts[0].strip_edges().to_int()
			var h := parts[1].strip_edges().to_int()
			if w > 0 and h > 0:
				target = Vector2i(w, h)
	DisplayServer.window_set_size(target)
	var screen := DisplayServer.window_get_current_screen()
	var screen_pos := DisplayServer.screen_get_position(screen)
	var screen_size := DisplayServer.screen_get_size(screen)
	DisplayServer.window_set_position(screen_pos + (screen_size - target) / 2)


# ------------------------------------------------------------
# 作用：把一个总线音量（0~100）转成 dB 设进去
# 大白话：百分比转分贝，总线不存在就安静跳过。
# 上游：_apply_item
# 下游：AudioServer
# ------------------------------------------------------------
func _apply_bus_volume(bus_name: String, value: Variant) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var lin := clampf(_as_float(value) / 100.0, 0.0001, 1.0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(lin))


# ------------------------------------------------------------
# 作用：字符串里是否命中任一 token
# 大白话：中英文、数字写法都认，宽松匹配用。
# 上游：_apply_item
# 下游：无
# ------------------------------------------------------------
func _token_match(s: String, tokens: Array) -> bool:
	var low := s.to_lower()
	for t in tokens:
		var ts := String(t)
		if ts == "":
			continue
		if s == ts or low == ts.to_lower() or s.contains(ts):
			return true
	return false


# ------------------------------------------------------------
# 作用：取字符串里第一个数字字符
# 大白话："×3" → 3；"auto" → -1。
# 上游：_apply_item(pixel_scale)
# 下游：无
# ------------------------------------------------------------
func _first_digit(s: String) -> int:
	for i in s.length():
		var c := s[i]
		if c >= "0" and c <= "9":
			return int(c)
	return -1


# ------------------------------------------------------------
# 作用：按 _binds 重建所有动作的 InputMap
# 大白话：把内存里的键位表整个刷进引擎输入映射。
# 上游：_binds
# 下游：_ready / reset_keybinds / restore_all_defaults
# ------------------------------------------------------------
func _build_input_map() -> void:
	for a in _binds.keys():
		_apply_action(String(a))


# ------------------------------------------------------------
# 作用：把单个动作刷进 InputMap
# 大白话：清掉旧事件，塞一个物理键进去。
# 上游：_build_input_map / rebind_action
# 下游：InputMap
# ------------------------------------------------------------
func _apply_action(action: String) -> void:
	if action == "ui_cancel":
		return  # 菜单键锁定，保持项目原有绑定
	var key := int(_binds.get(action, 0))
	if key <= 0:
		return
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


# ------------------------------------------------------------
# 作用：把当前所有值应用一遍
# 大白话：读盘完、恢复默认后，统一刷一次引擎状态。
# 上游：_ready / restore_all_defaults
# 下游：_apply_item
# ------------------------------------------------------------
func _apply_all() -> void:
	for id in _values.keys():
		_apply_item(String(id), _values[id])


# ------------------------------------------------------------
# 作用：把值与键位写进 user://settings.cfg
# 大白话：存盘。存不下就吼一声，但绝不崩。
# 上游：set_value / rebind_action / reset_keybinds / restore_all_defaults
# 下游：ConfigFile
# ------------------------------------------------------------
func _save_cfg() -> void:
	if _cfg == null:
		_cfg = ConfigFile.new()
	_cfg.clear()
	_cfg.set_value("meta", "version", int(DEFAULTS.VERSION))
	for id in _values.keys():
		_cfg.set_value("items", String(id), _values[id])
	for a in _binds.keys():
		_cfg.set_value("keybinds", String(a), int(_binds[a]))
	var err := _cfg.save(CFG_PATH)
	if err != OK:
		push_warning("[Settings] 保存失败：%s" % str(err))


# ------------------------------------------------------------
# 作用：读盘并逐项校验覆盖默认值
# 大白话：有存档就读，读坏了就退回默认，绝不崩。
# 上游：user://settings.cfg
# 下游：_ready
# ------------------------------------------------------------
func _load_cfg() -> void:
	_cfg = ConfigFile.new()
	if not FileAccess.file_exists(CFG_PATH):
		return
	var err := _cfg.load(CFG_PATH)
	if err != OK:
		push_warning("[Settings] 配置文件损坏，改用默认值：%s" % str(err))
		_cfg = ConfigFile.new()
		return

	var ver := int(_cfg.get_value("meta", "version", -1))
	if ver != int(DEFAULTS.VERSION):
		push_warning("[Settings] 配置版本不符（%d ≠ %d），全部改用默认值" % [ver, int(DEFAULTS.VERSION)])
		_cfg = ConfigFile.new()
		return

	if _cfg.has_section("items"):
		for key in _cfg.get_section_keys("items"):
			var id := String(key)
			if not _values.has(id):
				continue
			var raw = _cfg.get_value("items", key)
			var res := _sanitize(id, raw)
			if bool(res.get("ok", true)):
				_values[id] = res.get("value")
			else:
				push_warning("[Settings] 设置项 %s 的存盘值非法，回默认" % id)

	if _cfg.has_section("keybinds"):
		for key in _cfg.get_section_keys("keybinds"):
			var a := String(key)
			if not _binds.has(a):
				continue
			var k := _as_key(_cfg.get_value("keybinds", key))
			if k > 0:
				_binds[a] = k
			else:
				push_warning("[Settings] 动作 %s 的存盘键码非法，回默认" % a)
