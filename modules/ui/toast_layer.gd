extends CanvasLayer

## 作用：全局「获得物品」飘字层，位置与尺寸由 data/ui/ui_layout.gd 的 TOAST 配置。
## 大白话：捡到东西时按配置位置冒一行小字，一会儿自己淡出消失
## 上游：Events 总线的 item_changed、Services 注册 "toast"
## 下游：外部任意模块可调 show_text() 打一条飘字

## UI 布局配置表（只读，禁止在本文件修改它）。
const UI_LAYOUT = preload("res://data/ui/ui_layout.gd")

## 统一锚点解析器，全项目唯一实现。
const UIAnchor = preload("res://modules/ui/ui_anchor.gd")

var _list: VBoxContainer
var _toasts: Array[Label] = []


## 作用：初始化层参数与飘字容器，注册服务并订阅物品变化
## 大白话：先把那条竖排列表按配置搭好，再挂上「有人捡东西」的监听
## 上游：场景树进入
## 下游：_on_item_changed() / show_text()
func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS

	var viewport: Vector2 = UIAnchor.viewport_size(self)
	var container_size := Vector2(float(UI_LAYOUT.TOAST.width), 0.0)
	var rect: Rect2 = UIAnchor.resolve(
		int(UI_LAYOUT.TOAST.mount),
		UI_LAYOUT.TOAST.offset,
		container_size,
		viewport)

	_list = VBoxContainer.new()
	_list.name = "ToastList"
	_list.position = rect.position
	_list.custom_minimum_size = container_size
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_list)

	Services.register("toast", self)

	var bus: Object = Events
	if is_instance_valid(bus) and bus.has_method("subscribe"):
		bus.call("subscribe", "item_changed",
			Callable(self, "_on_item_changed"), 70)


## 作用：收到 item_changed 后判断是否新增物品，是则弹一条飘字
## 大白话：只有「加了」才播报，「减了 / 用了」一律不吭声
## 上游：Events 总线 item_changed
## 下游：show_text()
func _on_item_changed(payload: Dictionary) -> void:
	var delta: int = int(payload.get("delta", 0))
	if delta <= 0:
		return
	var item_id: String = String(payload.get("id", ""))
	var item_name: String = String(payload.get("name", ""))
	if item_name == "":
		var inv: Object = Services.get_service("inventory")
		if inv != null and inv.has_method("item_name"):
			item_name = String(inv.call("item_name", item_id))
	if item_name == "":
		item_name = item_id
	show_text("%s ×%d" % [item_name, delta])


## 作用：往飘字容器里插一条并安排淡出销毁
## 大白话：写一行字，停留一会儿，再淡出化掉；条数超限先挤掉最旧的
## 上游：_on_item_changed() / 外部调用
## 下游：_free_toast()
func show_text(text: String) -> void:
	if _list == null:
		return
	var max_toasts: int = int(UI_LAYOUT.TOAST.max_count)
	while _toasts.size() >= max_toasts:
		var old: Label = _toasts.pop_front()
		if is_instance_valid(old):
			old.queue_free()

	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", int(UI_LAYOUT.FONT_SIZE))
	lbl.add_theme_color_override("font_color", UI_LAYOUT.COLORS.text)
	lbl.add_theme_color_override("font_outline_color", UI_LAYOUT.COLORS.outline)
	lbl.add_theme_constant_override("outline_size", 2)
	if ResourceLoader.exists(UI_LAYOUT.FONT_PATH):
		var f := load(UI_LAYOUT.FONT_PATH) as Font
		if f != null:
			lbl.add_theme_font_override("font", f)
	_list.add_child(lbl)
	_toasts.append(lbl)

	var tw := lbl.create_tween()
	tw.tween_interval(float(UI_LAYOUT.TOAST.hold_time))
	tw.tween_property(lbl, "modulate:a", 0.0, float(UI_LAYOUT.TOAST.fade_time))
	tw.tween_callback(Callable(self, "_free_toast").bind(lbl))


## 作用：从记录表里移除并释放一条已淡出的飘字
## 大白话：字化没了就把它从名单上划掉、顺手清掉节点
## 上游：show_text() 的补间回调
## 下游：无
func _free_toast(lbl: Label) -> void:
	_toasts.erase(lbl)
	if is_instance_valid(lbl):
		lbl.queue_free()
