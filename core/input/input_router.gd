extends Node
## 功能链：鼠标/键盘原始输入 → 分类（点击/拖拽/滚轮/interact）→ Events 广播
## 上游：Godot 输入系统（_unhandled_input）；Services（menu.is_open）
## 下游：Events("mouse_click"/"mouse_drag"/"mouse_wheel"/"interact") → player_camera / player
## 大白话：把鼠标乱糟糟的「按下 / 移动 / 松开」整理成「点击」「拖拽」「滚轮」，自己绝不解读用途。

const CLICK_MAX_MOTION: float = 6.0
const CLICK_MAX_SEC: float = 0.35

var _press_pos: Dictionary = {}    # 按键 -> 按下坐标
var _press_time: Dictionary = {}   # 按键 -> 按下时刻（秒）
var _moved: Dictionary = {}        # 按键 -> 累计像素位移
var _dragging: Dictionary = {}     # 按键 -> 是否已经转为拖拽
var _held: Dictionary = {}         # 按键 -> 当前是否按住


## 作用：初始化两个鼠标键的状态槽
## 大白话：先把 left/right 的记录本子铺好，免得后面到处判空
## 上游：引擎启动时 _ready
## 下游：_unhandled_input / _process 读这些键
func _ready() -> void:
	_init_key(MOUSE_BUTTON_LEFT)
	_init_key(MOUSE_BUTTON_RIGHT)


## 作用：初始化单个键状态
## 大白话：给某个键写一份空白记录
## 上游：_ready
## 下游：状态字典
func _init_key(idx: int) -> void:
	_press_pos[idx] = Vector2.ZERO
	_press_time[idx] = 0.0
	_moved[idx] = 0.0
	_dragging[idx] = false
	_held[idx] = false


## 作用：按钮枚举转字符串（契约里 payload 用 "left"/"right"）
## 大白话：把鼠标按钮翻译成人话
## 上游：_handle_* 内部调用
## 下游：Events payload
func _key_name(idx: int) -> String:
	return "left" if idx == MOUSE_BUTTON_LEFT else "right"


## 作用：懒查询菜单或对话是否占用输入（避免缓存导致时序问题）
## 大白话：问一下菜单或对话气泡是不是挡住了世界
## 上游：Services.get_service("menu") / Services.get_service("dialogue")
## 下游：_unhandled_input 决定是否冻结
func _is_menu_open() -> bool:
	if not Services.has_method("get_service"):
		return false
	var menu: Object = Services.get_service("menu")
	if menu != null and menu.has_method("is_open") and bool(menu.call("is_open")):
		return true
	var dlg: Object = Services.get_service("dialogue")
	if dlg != null and dlg.has_method("is_open") and bool(dlg.call("is_open")):
		return true
	return false


## 作用：复位某键状态
## 大白话：把某个键的记录擦干净
## 上游：松开事件 / _process 兜底
## 下游：状态字典
func _reset_key(idx: int) -> void:
	_press_pos[idx] = Vector2.ZERO
	_press_time[idx] = 0.0
	_moved[idx] = 0.0
	_dragging[idx] = false
	_held[idx] = false


## 作用：全键复位
## 大白话：菜单打开时把左右键都擦干净
## 上游：_unhandled_input
## 下游：_reset_key
func _reset_all() -> void:
	_reset_key(MOUSE_BUTTON_LEFT)
	_reset_key(MOUSE_BUTTON_RIGHT)


## 作用：当前时刻（秒）
## 大白话：量一下现在几点
## 上游：无
## 下游：点击时长判定
func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## 作用：输入总入口，按「菜单 → 鼠标按键 → 鼠标移动 → 键盘 interact」的顺序分派
## 大白话：先把菜单挡在前面；剩下的一类一类甩出去
## 上游：Godot 事件系统
## 下游：_handle_mouse_button / _handle_mouse_motion / Events.emit_event("interact")
func _unhandled_input(event: InputEvent) -> void:
	if _is_menu_open():
		_reset_all()
		return

	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
		return
	if event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
		return

	if event.is_action_pressed("interact"):
		Events.emit_event("interact", {})
		get_viewport().set_input_as_handled()


## 作用：处理鼠标按键（左/右按下记录、松开判点击、滚轮广播）
## 大白话：按下先记账；松开时看记的账判断是「点击」还是「拖拽」；滚轮直接报
## 上游：_unhandled_input
## 下游：Events.emit_event("mouse_click"/"mouse_wheel")
func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	var idx: int = mb.button_index
	if idx == MOUSE_BUTTON_LEFT or idx == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			_held[idx] = true
			_press_pos[idx] = mb.position
			_press_time[idx] = _now()
			_moved[idx] = 0.0
			_dragging[idx] = false
		else:
			if bool(_held.get(idx, false)):
				var elapsed: float = _now() - float(_press_time.get(idx, 0.0))
				var moved: float = float(_moved.get(idx, 0.0))
				if moved <= CLICK_MAX_MOTION and elapsed <= CLICK_MAX_SEC:
					Events.emit_event("mouse_click", {
						"button": _key_name(idx),
						"position": mb.position,
					})
				_reset_key(idx)
		get_viewport().set_input_as_handled()
		return

	if idx == MOUSE_BUTTON_WHEEL_UP or idx == MOUSE_BUTTON_WHEEL_DOWN:
		if mb.pressed:
			var delta: float = 1.0 if idx == MOUSE_BUTTON_WHEEL_UP else -1.0
			Events.emit_event("mouse_wheel", {"delta": delta})
		get_viewport().set_input_as_handled()


## 作用：处理鼠标移动——对每个「已按下」的键累计位移并广播拖拽
## 大白话：鼠标一动就算走了多远，超过阈值就当「拖拽」喊出去
## 上游：_unhandled_input
## 下游：Events.emit_event("mouse_drag")
func _handle_mouse_motion(motion: InputEventMouseMotion) -> void:
	for idx in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if not bool(_held.get(idx, false)):
			continue
		_moved[idx] = float(_moved.get(idx, 0.0)) + motion.relative.length()
		if not bool(_dragging.get(idx, false)) and float(_moved[idx]) > CLICK_MAX_MOTION:
			_dragging[idx] = true
		if bool(_dragging.get(idx, false)):
			Events.emit_event("mouse_drag", {
				"button": _key_name(idx),
				"relative": motion.relative,
			})


## 作用：兜底——物理上已松开但状态没复位（窗口失焦等）时清理
## 大白话：死盯着左右键，发现按状态和现实不符就擦记录
## 上游：引擎每帧
## 下游：_reset_key
func _process(_delta: float) -> void:
	for idx in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if bool(_held.get(idx, false)) and not Input.is_mouse_button_pressed(idx):
			_reset_key(idx)
