extends CanvasLayer

## UI 布局配置表（几何数值唯一来源）。
const LAYOUT = preload("res://data/ui/ui_layout.gd")

# ============================================================
# 功能链：ui_cancel(ESC) → 层栈（世界 → 暂停 → 设置） → Settings / GameTime / Config
# 上游：autoload Settings、Config、Services、Events、GameTime
# 下游：tscn 的 Menu 节点（layer=10）；本脚本自建的暂停面板 / 设置面板
# 大白话：按 ESC 弹菜单。太极界会真暂停，虚渊界不暂停只盖个半透明板。设置面板和改键都在这儿长出来。
# ============================================================

var _open: bool = false
var _current_group: String = ""

var _pause_panel: PanelContainer = null
var _settings_panel: PanelContainer = null
var _dev_label: Label = null

var _group_col: VBoxContainer = null
var _rows_box: VBoxContainer = null
var _tip_label: Label = null
var _swap_btn: Button = null
var _swap_cancel_btn: Button = null

var _capturing: bool = false
var _capture_action: String = ""
var _capture_btn: Button = null
var _pending: Dictionary = {}


# ------------------------------------------------------------
# 作用：初始化面板、注册服务、选定默认分组
# 大白话：菜单一进场景就把两张面板都造好，但先藏着。
# 上游：tscn 挂载
# 下游：_build_pause_panel / _build_settings_panel
# ------------------------------------------------------------
func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_pause_panel()
	_build_settings_panel()
	if Services != null:
		Services.register("menu", self)
	if _pause_panel != null:
		_pause_panel.hide()
	if _settings_panel != null:
		_settings_panel.hide()
	_open = false
	_current_group = _first_group_id()


# ------------------------------------------------------------
# 作用：菜单是否处于打开状态
# 大白话：外面想知道现在有没有被 ESC 挡住，问这个。
# 上游：外部模块
# 下游：无
# ------------------------------------------------------------
func is_open() -> bool:
	return _open


# ------------------------------------------------------------
# 作用：取第一个分组的 id
# 大白话：设置面板默认停在哪一页。
# 上游：Settings.groups()
# 下游：_show_settings
# ------------------------------------------------------------
func _first_group_id() -> String:
	var gs: Array = Settings.groups()
	if gs.size() == 0:
		return ""
	var g = gs[0]
	if g is Dictionary:
		return String(g.get("id", ""))
	return String(g)


# ------------------------------------------------------------
# 作用：ESC 层栈 + 改键捕获输入
# 大白话：捕获中就吃键；否则 ESC 退一层：设置 → 暂停 → 世界。
# 上游：玩家键盘
# 下游：_open_menu / _close / _show_settings / _complete_capture / _cancel_capture
# ------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if _capturing and event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		if event.is_action_pressed("ui_cancel"):
			_cancel_capture()
		else:
			_complete_capture(int(event.physical_keycode))
		return

	if not event.is_action_pressed("ui_cancel"):
		return
	# 对话进行中：ESC 不算数（气泡自己吃点击，菜单不许叠上来）
	if _is_dialogue_open() and not _open:
		get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	if _settings_panel != null and _settings_panel.visible:
		_show_settings(false)
	elif _open:
		_close()
	else:
		_open_menu()


# ------------------------------------------------------------
# 作用：打开暂停菜单
# 大白话：ESC 的第一层，先把设置藏起来、暂停板亮出来。
# 上游：_unhandled_input
# 下游：_apply_pause_rule
# ------------------------------------------------------------
func _open_menu() -> void:
	_open = true
	_clear_capture()
	if _settings_panel != null:
		_settings_panel.hide()
	if _pause_panel != null:
		_pause_panel.show()
	_apply_pause_rule()


# ------------------------------------------------------------
# 作用：整层关闭，恢复世界运行
# 大白话：ESC 全退，世界继续跑。
# 上游：_unhandled_input / 继续按钮 / 重载按钮
# 下游：_apply_pause_rule
# ------------------------------------------------------------
func _close() -> void:
	_open = false
	_clear_capture()
	if _settings_panel != null:
		_settings_panel.hide()
	if _pause_panel != null:
		_pause_panel.hide()
		_pause_panel.modulate.a = 1.0
	_apply_pause_rule()
	if _pause_panel != null:
		_pause_panel.modulate.a = 1.0
	if _dev_label != null:
		_dev_label.text = ""


# ------------------------------------------------------------
# 作用：只显示所有值
# 大白话：窗口 / 缩放 / 音量 / 皮肤都在这里翻转。
# 上游：_apply_item / _show_settings
# 下游：无
# ------------------------------------------------------------
func _show_settings(show_it: bool) -> void:
	_open = true
	_clear_capture()
	if show_it:
		if _current_group == "":
			_current_group = _first_group_id()
		_build_group_buttons()
		_build_rows(_current_group)
		_set_tip("")
		if _pause_panel != null:
			_pause_panel.hide()
		if _settings_panel != null:
			_settings_panel.show()
	else:
		if _settings_panel != null:
			_settings_panel.hide()
		if _pause_panel != null and _open:
			_pause_panel.show()
	_apply_pause_rule()


# ------------------------------------------------------------
# 作用：按皮肤 pausable 决定暂停与面板透明度
# 大白话：太极界真暂停+实心板；虚渊界不暂停+半透明板。
# 上游：Config.skin() / Services / GameTime
# 下游：GameTime.set_paused / player.set_physics_process
# ------------------------------------------------------------
func _apply_pause_rule() -> void:
	var pausable := true
	if Config != null:
		var s = Config.skin()
		if s is Dictionary:
			pausable = bool(s.get("pausable", true))

	if GameTime != null:
		GameTime.set_paused(_open and pausable)

	if Services != null:
		var player = Services.get_service("player")
		if player != null and is_instance_valid(player):
			player.set_physics_process(not _open)

	if _pause_panel != null:
		_pause_panel.modulate.a = 1.0 if pausable else 0.85


# ------------------------------------------------------------
# 作用：每帧刷新左下角开发信息
# 大白话：开了 dev_overlay 才显示 FPS / 档案 / 皮肤 / 模块数 / 游戏时。
# 上游：Settings / Config / Services / GameTime
# 下游：_dev_label
# ------------------------------------------------------------
func _process(_delta: float) -> void:
	if _dev_label == null:
		return
	if not _open:
		_dev_label.text = ""
		return
	var on := false
	if Settings != null:
		on = bool(Settings.get_value("dev_overlay"))
	if not on:
		_dev_label.text = ""
		return

	var world_id := "?"
	if Config != null:
		var w = Config.world()
		if w is Dictionary:
			world_id = str(w.get("id", "?"))

	var skin_label := "?"
	if Config != null:
		var s = Config.skin()
		if s is Dictionary:
			skin_label = str(s.get("label", "?"))

	var mod_count := 0
	if Services != null:
		mod_count = int(Services.count())

	var tstr := "00:00"
	if GameTime != null:
		var gh := float(GameTime.GAME_HOUR)
		var hh := int(floor(gh)) % 24
		var mm := int(floor((gh - floor(gh)) * 60.0))
		tstr = "%02d:%02d" % [hh, mm]

	_dev_label.text = "FPS %d｜档案 %s｜皮肤 %s｜模块 %d｜时 %s" % [
		Engine.get_frames_per_second(), world_id, skin_label, mod_count, tstr
	]


# ------------------------------------------------------------
# 作用：造暂停面板（240×170 居中）
# 大白话：标题「歇息」+ 四个按钮 + 底部小字。
# 上游：_ready
# 下游：无
# ------------------------------------------------------------
func _build_pause_panel() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.name = "PausePanel"
	_layout_center(_pause_panel, LAYOUT.MENU.pause_size)
	_pause_panel.hide()
	add_child(_pause_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_pause_panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	var title := Label.new()
	title.text = "歇息"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	col.add_child(title)

	var btn_col := VBoxContainer.new()
	btn_col.add_theme_constant_override("separation", 4)
	col.add_child(btn_col)

	var b_resume := Button.new()
	b_resume.text = "继续"
	b_resume.pressed.connect(_on_resume_pressed)
	btn_col.add_child(b_resume)

	var b_set := Button.new()
	b_set.text = "设置"
	b_set.pressed.connect(_on_settings_pressed)
	btn_col.add_child(b_set)

	var b_reload := Button.new()
	b_reload.text = "重载档案"
	b_reload.pressed.connect(_on_reload_pressed)
	btn_col.add_child(b_reload)

	var b_quit := Button.new()
	b_quit.text = "退出"
	b_quit.pressed.connect(_on_quit_pressed)
	btn_col.add_child(b_quit)

	_dev_label = Label.new()
	_dev_label.text = ""
	_dev_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dev_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dev_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_dev_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dev_label.add_theme_font_size_override("font_size", 8)
	col.add_child(_dev_label)


# ------------------------------------------------------------
# 作用：造设置面板（580×330 居中）
# 大白话：左边分组、右边滚动行、底部提示与按钮。
# 上游：_ready
# 下游：_build_group_buttons / _build_rows
# ------------------------------------------------------------
func _build_settings_panel() -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.name = "SettingsPanel"
	_layout_center(_settings_panel, LAYOUT.MENU.settings_size)
	_settings_panel.hide()
	add_child(_settings_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_settings_panel.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	margin.add_child(root)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	root.add_child(body)

	_group_col = VBoxContainer.new()
	_group_col.custom_minimum_size = Vector2(LAYOUT.MENU.group_col_width, 0)
	_group_col.add_theme_constant_override("separation", 4)
	body.add_child(_group_col)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_rows_box)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 6)
	root.add_child(footer)

	_tip_label = Label.new()
	_tip_label.text = ""
	_tip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tip_label.clip_text = true
	footer.add_child(_tip_label)

	_swap_btn = Button.new()
	_swap_btn.text = "交换"
	_swap_btn.visible = false
	_swap_btn.pressed.connect(_on_swap_pressed)
	footer.add_child(_swap_btn)

	_swap_cancel_btn = Button.new()
	_swap_cancel_btn.text = "取消"
	_swap_cancel_btn.visible = false
	_swap_cancel_btn.pressed.connect(_on_swap_cancel_pressed)
	footer.add_child(_swap_cancel_btn)

	var b_reset := Button.new()
	b_reset.text = "恢复默认"
	b_reset.pressed.connect(_on_restore_defaults_pressed)
	footer.add_child(b_reset)

	var b_back := Button.new()
	b_back.text = "返回"
	b_back.pressed.connect(_on_back_pressed)
	footer.add_child(b_back)


# ------------------------------------------------------------
# 作用：把控件按固定尺寸居中对齐到屏幕中心
# 大白话：不管窗口多大，面板永远在正中间。
# 上游：_build_pause_panel / _build_settings_panel
# 下游：Control 锚点
# ------------------------------------------------------------
func _layout_center(c: Control, sz: Vector2) -> void:
	c.custom_minimum_size = sz
	c.anchor_left = 0.5
	c.anchor_top = 0.5
	c.anchor_right = 0.5
	c.anchor_bottom = 0.5
	c.offset_left = -sz.x * 0.5
	c.offset_top = -sz.y * 0.5
	c.offset_right = sz.x * 0.5
	c.offset_bottom = sz.y * 0.5


# ------------------------------------------------------------
# 作用：重建左侧分组按钮列
# 大白话：当前分组按钮禁用当“选中态”。
# 上游：Settings.groups()
# 下游：_build_rows
# ------------------------------------------------------------
func _build_group_buttons() -> void:
	if _group_col == null:
		return
	for c in _group_col.get_children():
		_group_col.remove_child(c)
		c.queue_free()

	for g in Settings.groups():
		var gid := ""
		var glabel := ""
		if g is Dictionary:
			gid = String(g.get("id", ""))
			glabel = String(g.get("label", gid))
		else:
			gid = String(g)
			glabel = gid
		var b := Button.new()
		b.text = glabel
		b.custom_minimum_size = Vector2(LAYOUT.MENU.group_col_width, 0)
		b.disabled = (gid == _current_group)
		b.pressed.connect(_on_group_pressed.bind(gid))
		_group_col.add_child(b)


# ------------------------------------------------------------
# 作用：清空并重建当前分组的设置行
# 大白话：刷新最省事的方式就是全拆了重盖。
# 上游：_show_settings / 改键成功 / 恢复默认 / 换皮肤
# 下游：_make_*_row
# ------------------------------------------------------------
func _build_rows(group_id: String) -> void:
	if _rows_box == null:
		return
	for c in _rows_box.get_children():
		_rows_box.remove_child(c)
		c.queue_free()

	for id in Settings.items_in_group(group_id):
		var sid := String(id)
		var def := Settings.item_def(sid)
		if def.is_empty():
			continue
		match String(def.get("type", "")):
			"choice":
				_make_choice_row(sid, def)
			"slider":
				_make_slider_row(sid, def)
			"toggle":
				_make_toggle_row(sid, def)
			"keybinds":
				_make_keybind_rows()


# ------------------------------------------------------------
# 作用：生成一行 choice（下拉）
# 大白话：Label + OptionButton，选了就立刻生效。
# 上游：_build_rows
# 下游：Settings.set_value
# ------------------------------------------------------------
func _make_choice_row(id: String, def: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lab := Label.new()
	lab.text = String(def.get("label", id))
	lab.custom_minimum_size = Vector2(LAYOUT.MENU.row_label_width, 0)
	row.add_child(lab)

	var opt := OptionButton.new()
	var options: Array = def.get("options", [])
	var values: Array = def.get("values", [])
	for i in options.size():
		opt.add_item(String(options[i]), i)

	var cur = Settings.get_value(id)
	var sel := 0
	for i in options.size():
		var v = values[i] if i < values.size() else options[i]
		if v == cur:
			sel = i
			break
	if opt.item_count > 0:
		opt.select(sel)
	opt.item_selected.connect(_on_choice_selected.bind(id, def, opt))
	row.add_child(opt)

	_rows_box.add_child(row)


# ------------------------------------------------------------
# 作用：生成一行 slider
# 大白话：Label + 滑条 + 数值，拖一下立刻生效。
# 上游：_build_rows
# 下游：Settings.set_value
# ------------------------------------------------------------
func _make_slider_row(id: String, def: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lab := Label.new()
	lab.text = String(def.get("label", id))
	lab.custom_minimum_size = Vector2(LAYOUT.MENU.row_label_width, 0)
	row.add_child(lab)

	var mn := float(def.get("min", 0.0))
	var mx := float(def.get("max", 100.0))
	var step := float(def.get("step", 1.0))

	var bar := HSlider.new()
	bar.min_value = mn
	bar.max_value = mx
	bar.step = step
	bar.custom_minimum_size = Vector2(LAYOUT.MENU.bar_width, 16)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.value = clampf(float(Settings.get_value(id)), mn, mx)
	row.add_child(bar)

	var vlab := Label.new()
	vlab.custom_minimum_size = Vector2(LAYOUT.MENU.value_label_width, 0)
	vlab.text = _num_text(bar.value, step)
	row.add_child(vlab)

	bar.value_changed.connect(_on_slider_changed.bind(id, vlab, step))
	_rows_box.add_child(row)


# ------------------------------------------------------------
# 作用：生成一行 toggle
# 大白话：Label + 开关。
# 上游：_build_rows
# 下游：Settings.set_value
# ------------------------------------------------------------
func _make_toggle_row(id: String, def: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lab := Label.new()
	lab.text = String(def.get("label", id))
	lab.custom_minimum_size = Vector2(LAYOUT.MENU.row_label_width, 0)
	row.add_child(lab)

	var cb := CheckButton.new()
	cb.button_pressed = bool(Settings.get_value(id))
	cb.toggled.connect(_on_toggled.bind(id))
	row.add_child(cb)

	_rows_box.add_child(row)


# ------------------------------------------------------------
# 作用：生成整个键位页（每动作一行 + 固定菜单行）
# 大白话：点按钮就进入“按任意键”捕获。
# 上游：Settings.action_list / action_label / get_action_key
# 下游：_begin_capture
# ------------------------------------------------------------
func _make_keybind_rows() -> void:
	for a in Settings.action_list():
		var action := String(a)
		if action == "ui_cancel":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var lab := Label.new()
		lab.text = Settings.action_label(action)
		lab.custom_minimum_size = Vector2(LAYOUT.MENU.row_label_width, 0)
		row.add_child(lab)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(LAYOUT.MENU.key_button_width, 0)
		btn.text = _key_text(Settings.get_action_key(action))
		btn.pressed.connect(_begin_capture.bind(action, btn))
		row.add_child(btn)

		_rows_box.add_child(row)

	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 6)
	var mlab := Label.new()
	mlab.text = "菜单"
	mlab.custom_minimum_size = Vector2(LAYOUT.MENU.row_label_width, 0)
	mrow.add_child(mlab)
	var mval := Label.new()
	mval.text = "ESC（固定）"
	mval.modulate = Color(1, 1, 1, 0.55)
	mrow.add_child(mval)
	_rows_box.add_child(mrow)


# ------------------------------------------------------------
# 作用：物理键码转人类可读键名
# 大白话：键码 → "W"、"Shift" 这种；转不出来给 "?"。
# 上游：Settings.get_action_key
# 下游：键位按钮文字
# ------------------------------------------------------------
func _key_text(key: int) -> String:
	if key <= 0:
		return "?"
	var kc := DisplayServer.keyboard_get_keycode_from_physical(key)
	if kc == 0:
		kc = key
	var s := OS.get_keycode_string(kc)
	if s == "":
		return "?"
	return s


# ------------------------------------------------------------
# 作用：数值转显示字符串
# 大白话：整数步长就显示整数，否则保留一位小数。
# 上游：_make_slider_row / _on_slider_changed
# 下游：无
# ------------------------------------------------------------
func _num_text(v: float, step: float) -> String:
	if step >= 1.0 and is_equal_approx(step, roundf(step)):
		return str(int(roundf(v)))
	return str(snappedf(v, 0.1))


# ------------------------------------------------------------
# 作用：进入按键捕获态
# 大白话：按钮变「按任意键…」，提示条提醒怎么取消。
# 上游：键位按钮 pressed
# 下游：_complete_capture
# ------------------------------------------------------------
func _begin_capture(action: String, btn: Button) -> void:
	if _capturing:
		return
	_capturing = true
	_capture_action = action
	_capture_btn = btn
	_pending = {}
	_hide_swap_buttons()
	if btn != null:
		btn.text = "按任意键…"
	_set_tip("按下新键（ESC 取消）")


# ------------------------------------------------------------
# 作用：捕获完成：先试直绑，撞车就转待定冲突态
# 大白话：能绑就绑；不能绑就问你要不要交换。
# 上游：_unhandled_input
# 下游：Settings.rebind_action / _on_swap_pressed
# ------------------------------------------------------------
func _complete_capture(key: int) -> void:
	if _capture_action == "":
		_clear_capture()
		return
	if key <= 0:
		_set_tip("无效按键，请再按一次")
		return

	var conflict := Settings.rebind_action(_capture_action, key, false)
	if conflict == "":
		_clear_capture()
		_build_rows(_current_group)
		_set_tip("已绑定")
		return

	_pending = {"action": _capture_action, "key": key}
	_capturing = false
	_set_tip("该键已被『%s』使用" % conflict)
	_show_swap_buttons()


# ------------------------------------------------------------
# 作用：取消捕获
# 大白话：ESC 一按，捕获清空、行重建。
# 上游：_unhandled_input / 取消按钮
# 下游：_clear_capture / _build_rows
# ------------------------------------------------------------
func _cancel_capture() -> void:
	_clear_capture()
	_build_rows(_current_group)


# ------------------------------------------------------------
# 作用：清空捕获与待定冲突状态
# 大白话：把“正在按键”“等你选交换”这些临时状态一扫光。
# 上游：_cancel_capture / _close / _show_settings / _open_menu
# 下游：_hide_swap_buttons / _set_tip
# ------------------------------------------------------------
func _clear_capture() -> void:
	_capturing = false
	_capture_action = ""
	_capture_btn = null
	_pending = {}
	_hide_swap_buttons()
	_set_tip("")


# ------------------------------------------------------------
# 作用：显示「交换 / 取消」两个冲突按钮
# 大白话：撞车了才冒出来。
# 上游：_complete_capture
# 下游：无
# ------------------------------------------------------------
func _show_swap_buttons() -> void:
	if _swap_btn != null:
		_swap_btn.visible = true
	if _swap_cancel_btn != null:
		_swap_cancel_btn.visible = true


# ------------------------------------------------------------
# 作用：隐藏冲突按钮
# 大白话：不撞车就收起来。
# 上游：_clear_capture
# 下游：无
# ------------------------------------------------------------
func _hide_swap_buttons() -> void:
	if _swap_btn != null:
		_swap_btn.visible = false
	if _swap_cancel_btn != null:
		_swap_cancel_btn.visible = false


# ------------------------------------------------------------
# 作用：设置提示条文字
# 大白话：底部那行小字说啥，全走这里。
# 上游：各处
# 下游：_tip_label
# ------------------------------------------------------------
func _set_tip(text: String) -> void:
	if _tip_label != null:
		_tip_label.text = text


# ------------------------------------------------------------
# 作用：切换分组
# 大白话：左列点哪页，右边就重建哪页。
# 上游：分组按钮 pressed
# 下游：_build_group_buttons / _build_rows
# ------------------------------------------------------------
func _on_group_pressed(gid: String) -> void:
	_current_group = gid
	_build_group_buttons()
	_build_rows(gid)


# ------------------------------------------------------------
# 作用：choice 选中回调
# 大白话：取存储值（有 values 用 values）写回 Settings。
# 上游：OptionButton.item_selected
# 下游：Settings.set_value
# ------------------------------------------------------------
func _on_choice_selected(idx: int, id: String, def: Dictionary, _opt: OptionButton) -> void:
	var options: Array = def.get("options", [])
	var values: Array = def.get("values", [])
	var v = null
	if idx >= 0 and idx < values.size():
		v = values[idx]
	elif idx >= 0 and idx < options.size():
		v = options[idx]
	if v == null:
		return
	Settings.set_value(id, v)
	if id == "skin_debug":
		_apply_pause_rule()
		_build_rows(_current_group)


# ------------------------------------------------------------
# 作用：slider 拖动回调
# 大白话：实时改值、实时刷新数字。
# 上游：HSlider.value_changed
# 下游：Settings.set_value
# ------------------------------------------------------------
func _on_slider_changed(value: float, id: String, vlab: Label, step: float) -> void:
	if vlab != null:
		vlab.text = _num_text(value, step)
	Settings.set_value(id, value)


# ------------------------------------------------------------
# 作用：toggle 回调
# 大白话：开了关了就写回 Settings；换皮肤顺手刷新页面。
# 上游：CheckButton.toggled
# 下游：Settings.set_value
# ------------------------------------------------------------
func _on_toggled(pressed: bool, id: String) -> void:
	Settings.set_value(id, pressed)
	if id == "skin_debug":
		_apply_pause_rule()
		_build_rows(_current_group)


# ------------------------------------------------------------
# 作用：确认交换键位
# 大白话：对方拿走我的旧键，两边都对调完再刷新。
# 上游：交换按钮
# 下游：Settings.rebind_action(swap=true) / _build_rows
# ------------------------------------------------------------
func _on_swap_pressed() -> void:
	if _pending.is_empty():
		return
	var a := String(_pending.get("action", ""))
	var k := int(_pending.get("key", 0))
	if a != "" and k > 0:
		Settings.rebind_action(a, k, true)
	_clear_capture()
	_build_rows(_current_group)
	_set_tip("已交换绑定")


# ------------------------------------------------------------
# 作用：放弃交换
# 大白话：算了，键位不动。
# 上游：取消按钮
# 下游：_cancel_capture
# ------------------------------------------------------------
func _on_swap_cancel_pressed() -> void:
	_cancel_capture()


# ------------------------------------------------------------
# 作用：恢复全部默认
# 大白话：一键把设置和键位全推回出厂状态。
# 上游：恢复默认按钮
# 下游：Settings.restore_all_defaults
# ------------------------------------------------------------
func _on_restore_defaults_pressed() -> void:
	Settings.restore_all_defaults()
	_build_rows(_current_group)
	_apply_pause_rule()
	_set_tip("已恢复默认")


# ------------------------------------------------------------
# 作用：返回上一层（等同 ESC 退一层）
# 大白话：不按 ESC 也能退。
# 上游：返回按钮
# 下游：_show_settings(false)
# ------------------------------------------------------------
func _on_back_pressed() -> void:
	_show_settings(false)


# ------------------------------------------------------------
# 作用：继续游戏
# 大白话：关菜单。
# 上游：继续按钮
# 下游：_close
# ------------------------------------------------------------
func _on_resume_pressed() -> void:
	_close()


# ------------------------------------------------------------
# 作用：打开设置页
# 大白话：从暂停板跳到设置板。
# 上游：设置按钮
# 下游：_show_settings(true)
# ------------------------------------------------------------
func _on_settings_pressed() -> void:
	_show_settings(true)


# ------------------------------------------------------------
# 作用：重载档案
# 大白话：发个事件让世界重来，然后关菜单。
# 上游：重载按钮
# 下游：Events.emit_event / _close
# ------------------------------------------------------------
func _on_reload_pressed() -> void:
	var asm: Node = Services.get_service("assembler")
	if asm != null and asm.has_method("reload_default"):
		asm.call("reload_default")
	_close()


# ------------------------------------------------------------
# 作用：退出游戏
# 大白话：点一下就真退。
# 上游：退出按钮
# 下游：SceneTree.quit
# ------------------------------------------------------------
func _on_quit_pressed() -> void:
	get_tree().quit()


# ------------------------------------------------------------
# 作用：对话是否进行中
# 大白话：正在跟 NPC 说话时，ESC 不开菜单
# 上游：_unhandled_input
# 下游：返回 bool
# ------------------------------------------------------------
func _is_dialogue_open() -> bool:
	var dlg: Node = Services.get_service("dialogue")
	if dlg == null:
		return false
	if dlg.has_method("is_open"):
		return bool(dlg.call("is_open"))
	return false
