extends CanvasLayer
## HUD 根节点（CanvasLayer 屏幕覆盖层，永远画在 3D 画面之上）。
##
## 在功能链上的位置：HUD 的「装配者」。
## 上游：引擎在场景进入树后回调 _ready；摆放数据来自 data/ui/ui_layout.gd 的常量表。
## 下游：把表里每条记录套到同名子节点上完成摆位；把网格开关与间距输入框
##       接到 GlobalParams 上，供 hud_grid_overlay.gd 等消费者读取。
##
## 大白话：它就是界面的「包工头」——照着一张清单把各个小部件摆到屏幕对应位置，
##         再把开关接到总闸上。它自己不显示任何东西。

## UI 布局配置表。常量表不需要运行时加载，直接 preload 成编译期依赖。
const HUD_TABLE = preload("res://data/ui/ui_layout.gd")

## 统一锚点解析器，全项目唯一实现。
const UIAnchor = preload("res://modules/ui/ui_anchor.gd")

## 网格间距允许的最小值（像素）。只用于限制间距输入框的范围。
const CELL_MIN: float = 4.0

## 网格间距允许的最大值（像素）。只用于限制间距输入框的范围。
const CELL_MAX: float = 128.0


## 作用：节点进场景后的第一步装配，先摆位、再接线。
## 大白话：界面一登场，先照清单把东西摆好，再把开关接上线。
## 上游：引擎回调。下游：_place_all、_wire_grid_controls。
## 先摆位后接线的原因：摆位不需要参数初值，而接线要读 GlobalParams 的当前值。
func _ready() -> void:
	_place_all()
	_wire_grid_controls()
	_wire_time_controls()
	Events.subscribe("rice_changed", _on_rice_changed_event, 50)
	Events.subscribe("farm_hour_rate", _on_farm_hour_rate_event, 50)
	Events.subscribe("item_changed", _on_item_changed_event, 50)
	Events.subscribe("quest_accepted", _on_quest_accepted_event, 60)
	Events.subscribe("quest_progress", _on_quest_progress_event, 60)
	Events.subscribe("quest_ready", _on_quest_ready_event, 60)
	Events.subscribe("quest_completed", _on_quest_completed_event, 60)
	_set_quest_text("")


## 作用：每帧同步间距输入框的显示与隐藏。
## 大白话：每一帧瞄一眼网格开关，开着就让格距输入框露出来，关着就把它藏起来。
## 上游：引擎每帧驱动。下游：只改 GridCellSize 的 visible，不写任何参数。
## 之所以用轮询而不是信号：开关也可能被别的模块直接改 GlobalParams，轮询能一并覆盖。
func _process(_delta: float) -> void:
	var spin: SpinBox = get_node_or_null("GridCellSize") as SpinBox
	if spin != null:
		spin.visible = GlobalParams.HUD_GRID_ENABLED


## 作用：遍历配置表，把每条记录交给 _place 处理。
## 大白话：把清单从头读到尾，每一条都交给「摆位」那一步去做。
## 上游：_ready。下游：_place。表为空时不做事也不报错，空表是合法初始状态。
func _place_all() -> void:
	for record in HUD_TABLE.HUD_ENTRIES:
		_place(record)


## 作用：把一条表记录套用到同名子节点上，定矩形与缩放。
## 大白话：拿到一条「谁、贴哪一角、留多少空、放大多少倍」的记录，
##         真的把这一个控件挪过去、改成那么大。
## 上游：_place_all（测试时也会在运行时直接调用来验证不同摆放）。
## 下游：UIAnchor.place 完成位置、尺寸、pivot_offset、scale 的统一设置。
## 关键点：矩形尺寸取自控件的最小尺寸；若把 right/bottom 也写成位置值，控件尺寸会变成 0。
## 容错：找不到同名节点时只告警不抛错，避免表里写错一个 ID 就整块 HUD 不显示。
func _place(record: Dictionary) -> void:
	var widget_id: String = str(record.get("ID", ""))
	var widget: Control = get_node_or_null(NodePath(widget_id)) as Control
	if widget == null:
		push_warning("HUD 表条目 %s 找不到同名节点" % widget_id)
		return
	var mount: int = int(record.get("MOUNT", HUD_TABLE.MOUNT_TOP_LEFT))
	var pos_x: float = float(record.get("POS_X", 0.0))
	var pos_y: float = float(record.get("POS_Y", 0.0))
	var widget_scale: float = float(record.get("SCALE", 1.0))

	var min_size: Vector2 = widget.get_combined_minimum_size()
	if min_size.x <= 0.0 or min_size.y <= 0.0:
		min_size = widget.size
	if min_size.x <= 0.0 or min_size.y <= 0.0:
		min_size = Vector2(1.0, 1.0)

	UIAnchor.place(widget, mount, Vector2(pos_x, pos_y), min_size,
		UIAnchor.viewport_size(self), widget_scale)


## 作用：给网格控件接上回调，并把显示状态拉到与全局参数一致。
## 大白话：把开关和数字框接到总闸上，并且一上来就显示成总闸现在的状态，
##         不会出现「开关显示关着、实际网格开着」这种对不上的情况。
## 上游：_ready。下游：连 toggled 与 value_changed 两个信号，并读 GlobalParams 初始化。
## 注意：先设 button_pressed 再连 toggled，否则初始化会被当成一次用户点击而写参数。
func _wire_grid_controls() -> void:
	var toggle: CheckButton = get_node_or_null("GridToggle") as CheckButton
	if toggle != null:
		toggle.button_pressed = GlobalParams.HUD_GRID_ENABLED
		toggle.toggled.connect(_on_grid_toggled)
	var spin: SpinBox = get_node_or_null("GridCellSize") as SpinBox
	if spin != null:
		spin.min_value = CELL_MIN
		spin.max_value = CELL_MAX
		spin.step = 1.0
		spin.value = GlobalParams.HUD_GRID_CELL_SIZE
		spin.visible = GlobalParams.HUD_GRID_ENABLED
		spin.value_changed.connect(_on_cell_size_changed)


## 作用：勾选框回传，把勾选状态写进全局参数。
## 大白话：你点了开关，它就把「开还是关」记进总闸；网格和格距框下一帧就会跟着变。
## 上游：GridToggle 的 toggled 信号。
## 下游：GlobalParams.HUD_GRID_ENABLED 变化后，hud_grid_overlay.gd 下一帧重绘，
##       本节点的 _process 下一帧切换间距输入框的可见性。
func _on_grid_toggled(pressed: bool) -> void:
	GlobalParams.HUD_GRID_ENABLED = pressed


## 作用：间距输入框回传，把数值写进全局参数。
## 大白话：你改了格距数字，它就把这个数字记进总闸；网格下一帧就按新间距重画。
## 上游：GridCellSize 的 value_changed 信号。
## 下游：GlobalParams.HUD_GRID_CELL_SIZE 变化后，hud_grid_overlay.gd 下一帧按新间距重绘。
func _on_cell_size_changed(new_value: float) -> void:
	GlobalParams.HUD_GRID_CELL_SIZE = new_value


## 作用：接上「时间操控」三件套——开关、小时滑块、流速输入框。
## 大白话：把这三个调试控件接到时间模块上；开关关着时滑块和流速框先藏起来。
## 上游：_ready。
## 下游：连三个信号，并把初始可见性设好。
## 注意：启动时先给 slider 设范围再设值，否则值会被夹到 0。
func _wire_time_controls() -> void:
	var toggle: CheckButton = get_node_or_null("TimeControlToggle") as CheckButton
	if toggle != null:
		toggle.button_pressed = false
		toggle.toggled.connect(_on_time_control_toggled)
	var slider: HSlider = get_node_or_null("HourSlider") as HSlider
	if slider != null:
		slider.min_value = 0.0
		slider.max_value = 24.0
		slider.step = 0.1
		slider.value = GameTime.GAME_HOUR
		slider.value_changed.connect(_on_hour_changed)
	var speed: SpinBox = get_node_or_null("TimeSpeed") as SpinBox
	if speed != null:
		speed.min_value = 0.0
		speed.max_value = 20.0
		speed.step = 0.5
		speed.value = GlobalParams.TIME_SPEED_SCALE
		speed.value_changed.connect(_on_time_speed_changed)
	_apply_time_control_visibility(false)


## 作用：按开关状态显示或隐藏滑块与流速框。
## 大白话：开关打开就露出两个调节控件，关掉就收起来。
## 上游：_wire_time_controls、_on_time_control_toggled。
## 下游：只改两个控件的 visible。
func _apply_time_control_visibility(visible_now: bool) -> void:
	var slider: HSlider = get_node_or_null("HourSlider") as HSlider
	if slider != null:
		slider.visible = visible_now
	var speed: SpinBox = get_node_or_null("TimeSpeed") as SpinBox
	if speed != null:
		speed.visible = visible_now


## 作用：时间操控开关的回调。
## 大白话：打开时把滑块拨到当前时刻，免得一上来和真实时间对不上。
## 上游：TimeControlToggle 的 toggled 信号。
## 下游：_apply_time_control_visibility；打开时用 set_value_no_signal 同步滑块，避免误触发跳时。
func _on_time_control_toggled(pressed: bool) -> void:
	_apply_time_control_visibility(pressed)
	if pressed:
		var slider: HSlider = get_node_or_null("HourSlider") as HSlider
		if slider != null:
			slider.set_value_no_signal(GameTime.GAME_HOUR)


## 作用：小时滑块的回调，把游戏时间跳到指定小时。
## 大白话：你拖动滑块，太阳立刻跳到那个时刻对应的位置。
## 上游：HourSlider 的 value_changed 信号。
## 下游：GameTime.set_hour → 太阳轨迹模块下一帧按新角度重算。
func _on_hour_changed(new_value: float) -> void:
	GameTime.set_hour(new_value)


## 作用：流速输入框的回调，把倍率写进全局参数。
## 大白话：你改流速，游戏时间就按这个倍数往前走。
## 上游：TimeSpeed 的 value_changed 信号。
## 下游：GlobalParams.TIME_SPEED_SCALE → GameTime 下一帧按新倍率推进。
func _on_time_speed_changed(new_value: float) -> void:
	GlobalParams.TIME_SPEED_SCALE = new_value


## 作用：收到 rice_changed 事件，把总数写进右下角标签。
## 大白话：田里收了多少米，界面上就有多少。
## 上游：Events 事件总线（田地模块发出）。下游：RiceCount 的 text。
func _on_rice_changed_event(payload: Dictionary) -> void:
	var label: Label = get_node_or_null("RiceCount") as Label
	if label != null:
		label.text = "灵米 ×%d" % int(payload.get("total", 0))


## 作用：收到 farm_hour_rate 事件，显示时令倍率与时段名。
## 大白话：现在什么时辰、庄稼长得多快，一眼看到。
## 上游：Events 事件总线（田地模块发出）。下游：HourRate 的 text。
func _on_farm_hour_rate_event(payload: Dictionary) -> void:
	var label: Label = get_node_or_null("HourRate") as Label
	if label != null:
		label.text = "时令·%s ×%.1f" % [str(payload.get("period", "平")), float(payload.get("mul", 1.0))]


## 作用：收到 item_changed 事件，整条重建币种条（数据来自仓库服务的币种清单）。
## 大白话：任何一种币变动，右下角币种条整体刷新，按 HUD_PRIORITY 排序。
## 上游：Events 事件总线（仓库模块发出）。下游：CurrencyBar 的 text、inventory 服务。
func _on_item_changed_event(payload: Dictionary) -> void:
	# 灵米不是货币，但也要跟着仓库走（卖出、交付都会让它变化）
	if String(payload.get("id", "")) == "rice":
		var rice_label: Label = get_node_or_null("RiceCount") as Label
		if rice_label != null:
			rice_label.text = "灵米 ×%d" % int(payload.get("count", 0))
	var label: Label = get_node_or_null("CurrencyBar") as Label
	if label == null:
		return
	var inv: Node = Services.get_service("inventory")
	if inv == null:
		return
	var lines: Array[String] = []
	var primary := String(inv.call("primary_currency"))
	for cid in inv.call("currency_ids"):
		var id := String(cid)
		var bal := int(inv.call("balance", id))
		var role := String(inv.call("role_of", id))
		# 凡俗币（通宝）与修行币（法箓）常显，哪怕为 0；其余（渊尘/声望）有余额才显示
		var always := id == primary or role == "coin" or role == "cast"
		if bal <= 0 and not always:
			continue
		var cap := int(inv.call("item_def", id).get("cap", 0))
		if cap > 0:
			lines.append("%s ×%d/%d" % [String(inv.call("item_name", id)), bal, cap])
		else:
			lines.append("%s ×%d" % [String(inv.call("item_name", id)), bal])
	label.text = "\n".join(lines)


## 作用：收到 quest_accepted，追踪器显示新任务。
## 大白话：接了任务，右边列表挂出来。
## 上游：Events（任务模块）。下游：QuestText。
func _on_quest_accepted_event(payload: Dictionary) -> void:
	_set_quest_text("【%s】\n进度 0/%d" % [str(payload.get("title", "")), int(payload.get("count", 1))])


## 作用：收到 quest_progress，刷新进度。
## 大白话：收一份米，数字跳一下。
## 上游：Events（任务模块）。下游：QuestText。
func _on_quest_progress_event(payload: Dictionary) -> void:
	_set_quest_text("【%s】\n进度 %d/%d" % [
		str(payload.get("title", "")),
		int(payload.get("cur", 0)),
		int(payload.get("count", 1)),
	])


## 作用：收到 quest_ready，提示回去交付。
## 大白话：目标够了，叫玩家回去找老修士。
## 上游：Events（任务模块）。下游：QuestText。
func _on_quest_ready_event(payload: Dictionary) -> void:
	_set_quest_text("【%s】\n已完成——回去交任务" % str(payload.get("title", "")))


## 作用：收到 quest_completed，显示完成与奖励。
## 大白话：交完任务，记一笔奖励。
## 上游：Events（任务模块）。下游：QuestText。
func _on_quest_completed_event(payload: Dictionary) -> void:
	_set_quest_text("【%s】\n完成（%s）" % [str(payload.get("title", "")), str(payload.get("reward", ""))])


## 作用：写追踪器文本，空串隐藏面板。
## 大白话：有活就亮，没活就藏。
## 上游：四个任务事件回调。下游：QuestTracker / QuestText。
func _set_quest_text(text: String) -> void:
	var tracker: PanelContainer = get_node_or_null("QuestTracker") as PanelContainer
	var label: Label = get_node_or_null("QuestTracker/QuestList/QuestText") as Label
	if tracker != null:
		tracker.visible = not text.is_empty()
	if label != null:
		label.text = text
