# gdlint: disable=max-file-lines
extends CanvasLayer

## 功能链：inventory(数据) → bag_panel(显示) → Events / Services(跨模块通信)
## 上游：Services.get_service("inventory") 的 slots/hotbar/count 等接口，
##       Events 的 item_changed、hotbar_changed 信号
## 下游：其它模块通过 Services.get_service("bag") 调 is_open() / toggle()
## 大白话：屏幕底一条 8 格快捷栏永远在；按 B 弹出 20 格行囊，
##         鼠标一指就知道那格是什么、几阶、几个，按 1~8 直接换手上的东西。

const LAYOUT = preload("res://data/ui/ui_layout.gd")
const UIAnchor = preload("res://modules/ui/ui_anchor.gd")

const TAB_TEXTS: Array[String] = ["全部", "种子", "作物", "材料"]
const TAB_KEYS: Array[String] = ["all", "seed", "crop", "material"]

var _font: Font = null
var _panel: Panel = null

var _hotbar_mount: int = 0
var _hotbar_offset: Vector2 = Vector2.ZERO
var _hotbar_count: int = 0
var _hotbar_cell: Vector2 = Vector2.ZERO
var _hotbar_gap: float = 0.0

var _panel_mount: int = 0
var _panel_offset: Vector2 = Vector2.ZERO
var _panel_size: Vector2 = Vector2.ZERO

var _title_origin: Vector2 = Vector2.ZERO
var _title_size: Vector2 = Vector2.ZERO
var _title_font_size: int = 12

var _tabs_origin: Vector2 = Vector2.ZERO
var _tabs_size: Vector2 = Vector2.ZERO
var _tabs_gap_y: float = 0.0

var _grid_origin: Vector2 = Vector2.ZERO
var _grid_cols: int = 0
var _grid_rows: int = 0
var _grid_cell: Vector2 = Vector2.ZERO
var _grid_gap: float = 0.0

var _detail_origin: Vector2 = Vector2.ZERO
var _detail_size: Vector2 = Vector2.ZERO

var _footer_origin: Vector2 = Vector2.ZERO
var _footer_size: Vector2 = Vector2.ZERO

var _color_text: Color = Color.WHITE
var _color_line: Color = Color.WHITE
var _color_bg: Color = Color.WHITE
var _color_cell_bg: Color = Color.WHITE
var _color_dim: Color = Color.WHITE
var _color_outline: Color = Color.WHITE
var _rarity_map: Dictionary = {}

var _hotbar_root: Control = null
var _hotbar_cells: Array[Panel] = []
var _hotbar_blocks: Array[ColorRect] = []
var _hotbar_counts: Array[Label] = []

var _tab_buttons: Array[Button] = []
var _slot_cells: Array[Panel] = []
var _slot_blocks: Array[ColorRect] = []
var _slot_counts: Array[Label] = []

var _detail_label: Label = null
var _capacity_label: Label = null

var _filter: String = "all"
## 拖拽来源："" / "hotbar" / "slot"
## 格子内部间距（来自 BAG.hotbar/grid/detail）
var _hotbar_cell_inset: float = 3.0
var _hotbar_count_offset := Vector2(1.0, 8.0)
var _grid_cell_inset: float = 3.0
var _grid_count_offset := Vector2(1.0, 8.0)
var _detail_inset: float = 4.0
var _drag_kind: String = ""
## 拖拽来源下标
var _drag_index: int = -1
## 当前悬停的背包格下标（-1 = 无）
var _hover_slot: int = -1
var _slot_items: Array = []
var _item_cache: Dictionary = {}


## 作用：设置 CanvasLayer 层级与处理模式
## 大白话：背包和快捷栏永远画在最上层，游戏暂停时也照样能用
## 上游：Godot 引擎实例化本节点
## 下游：_ready()
func _init() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS


## 作用：初始化配置、字体、快捷栏、背包面板、信号订阅与服务注册
## 大白话：把整套界面搭起来，然后把自己挂到 Services 上给别人调用
## 上游：引擎进入场景树
## 下游：_read_layout() / _load_font() / _build_hotbar() / _build_panel()
func _ready() -> void:
	_read_layout()
	_load_font()
	_build_hotbar()
	_build_panel()
	_connect_events()
	Services.register("bag", self)
	_refresh_all()


## 作用：从 ui_layout.gd 读取背包与快捷栏的布局、颜色、字号配置
## 大白话：把配置表里的数字和颜色搬进成员变量，后面搭界面直接用
## 上游：LAYOUT.BAG / LAYOUT.COLORS / LAYOUT.RARITY_COLORS
## 下游：_build_hotbar() / _build_panel() / 各样式函数
func _read_layout() -> void:
	var bag: Dictionary = LAYOUT.BAG

	var hotbar: Dictionary = bag["hotbar"]
	_hotbar_mount = int(hotbar["mount"])
	_hotbar_offset = Vector2(hotbar["offset"])
	_hotbar_count = int(hotbar["count"])
	_hotbar_cell = Vector2(hotbar["cell"])
	_hotbar_gap = float(hotbar["gap"])
	_hotbar_cell_inset = float(hotbar["cell_inset"])
	_hotbar_count_offset = Vector2(hotbar["count_offset"])

	var panel: Dictionary = bag["panel"]
	_panel_mount = int(panel["mount"])
	_panel_offset = Vector2(panel["offset"])
	_panel_size = Vector2(panel["size"])

	var title: Dictionary = bag["title"]
	_title_origin = Vector2(title["origin"])
	_title_size = Vector2(title["size"])
	_title_font_size = int(title["font_size"])

	var tabs: Dictionary = bag["tabs"]
	_tabs_origin = Vector2(tabs["origin"])
	_tabs_size = Vector2(tabs["size"])
	_tabs_gap_y = float(tabs["gap_y"])

	var grid: Dictionary = bag["grid"]
	_grid_origin = Vector2(grid["origin"])
	_grid_cols = int(grid["cols"])
	_grid_rows = int(grid["rows"])
	_grid_cell = Vector2(grid["cell"])
	_grid_gap = float(grid["gap"])
	_grid_cell_inset = float(grid["cell_inset"])
	_grid_count_offset = Vector2(grid["count_offset"])

	var detail: Dictionary = bag["detail"]
	_detail_origin = Vector2(detail["origin"])
	_detail_size = Vector2(detail["size"])
	_detail_inset = float(detail["inset"])

	var footer: Dictionary = bag["footer"]
	_footer_origin = Vector2(footer["origin"])
	_footer_size = Vector2(footer["size"])

	var colors: Dictionary = LAYOUT.COLORS
	_color_text = _hex_color(String(colors["text"]))
	_color_line = _hex_color(String(colors["line"]))
	_color_bg = _hex_color(String(colors["bg"]))
	_color_cell_bg = _hex_color(String(colors["cell_bg"]))
	_color_dim = _hex_color(String(colors["dim"]))
	_color_outline = _hex_color(String(colors["outline"]))

	_rarity_map.clear()
	var rarities: Dictionary = LAYOUT.RARITY_COLORS
	for key in rarities:
		_rarity_map[String(key)] = _hex_color(String(rarities[key]))


## 作用：把十六进制颜色串转成 Color，非法串回落白色
## 大白话：配置表写 #RRGGBB 就按它来，写错了就先刷成白色
## 上游：LAYOUT.COLORS / LAYOUT.RARITY_COLORS 的字符串值
## 下游：_read_layout()
func _hex_color(s: String) -> Color:
	if s != "" and Color.html_is_valid(s):
		return Color(s)
	return Color.WHITE


## 作用：加载像素中文字体，文件不存在就保持 null 用引擎默认字体
## 大白话：有像素字体就用像素字体，没有就凑合看默认字体
## 上游：LAYOUT.FONT_PATH
## 下游：_apply_font()
func _load_font() -> void:
	if not ResourceLoader.exists(LAYOUT.FONT_PATH):
		return
	var res: Resource = ResourceLoader.load(LAYOUT.FONT_PATH)
	if res is Font:
		_font = res as Font


## 作用：给控件套上像素字体
## 大白话：让这个控件的字变成像素风
## 上游：_font
## 下游：各 Label / Button
func _apply_font(c: Control) -> void:
	if _font == null or c == null:
		return
	c.add_theme_font_override("font", _font)


## 作用：给格子 Panel 套上底色 + 指定颜色宽度的描边
## 大白话：给格子刷地板颜色，再描一圈边，边框粗细决定它是不是“选中”
## 上游：_color_cell_bg、传入的描边色与宽度
## 下游：快捷栏与背包格子刷新
func _style_cell(cell: Panel, border_color: Color, border_w: int) -> void:
	if cell == null:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = _color_cell_bg
	sb.border_color = border_color
	sb.set_border_width_all(border_w)
	cell.add_theme_stylebox_override("panel", sb)


## 作用：给页签按钮套上深色样式，避免默认灰白按钮破坏像素风
## 大白话：把按钮刷成深棕色，字用米白，按下去更亮一点
## 上游：_color_line / _color_text
## 下游：_build_tabs()
func _style_button(btn: Button) -> void:
	if btn == null:
		return
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#3A2C24")
	normal.border_color = _color_line
	normal.set_border_width_all(1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#4A3830")
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#5A453A")
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", _color_text)
	btn.add_theme_color_override("font_hover_color", _color_text)
	btn.add_theme_color_override("font_pressed_color", _color_text)


## 作用：生成底部快捷栏（色块 + 数量文字 + 点击/悬停）
## 大白话：屏幕最下面铺一排小格子，点一下就切到那一格
## 上游：_hotbar_* 成员 / UIAnchor
## 下游：_on_hotbar_gui_input() / _refresh_hotbar()
func _build_hotbar() -> void:
	_hotbar_root = Control.new()
	_hotbar_root.name = "HotbarRoot"
	var total_w: float = float(_hotbar_count) * _hotbar_cell.x
	total_w += float(_hotbar_count - 1) * _hotbar_gap
	var bar_size := Vector2(total_w, _hotbar_cell.y)
	var vp := UIAnchor.viewport_size(self)
	var rect := UIAnchor.resolve(_hotbar_mount, _hotbar_offset, bar_size, vp)
	_hotbar_root.position = rect.position
	_hotbar_root.size = rect.size
	_hotbar_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hotbar_root)
	for i in _hotbar_count:
		var cell := Panel.new()
		cell.name = "Hotbar_%d" % i
		cell.position = Vector2(float(i) * (_hotbar_cell.x + _hotbar_gap), 0.0)
		cell.size = _hotbar_cell
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		_style_cell(cell, _color_line, 1)
		_hotbar_root.add_child(cell)

		var block := ColorRect.new()
		block.name = "Block"
		block.position = Vector2(_hotbar_cell_inset, _hotbar_cell_inset)
		block.size = Vector2(_hotbar_cell.x - 6.0, _hotbar_cell.y - 6.0)
		block.color = Color(0, 0, 0, 0)
		block.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(block)

		var cnt := Label.new()
		cnt.name = "Count"
		cnt.position = _hotbar_count_offset
		cnt.size = Vector2(_hotbar_cell.x - 2.0, 14)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cnt.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		cnt.add_theme_font_size_override("font_size", LAYOUT.FONT_SIZE)
		cnt.add_theme_color_override("font_color", _color_text)
		cnt.add_theme_color_override("font_outline_color", _color_outline)
		cnt.add_theme_constant_override("outline_size", 2)
		cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_apply_font(cnt)
		cell.add_child(cnt)

		cell.gui_input.connect(_on_hotbar_gui_input.bind(i))
		_hotbar_cells.append(cell)
		_hotbar_blocks.append(block)
		_hotbar_counts.append(cnt)


## 作用：生成背包面板外壳（背景、描边、隐藏）
## 大白话：先做一块深色板子，默认藏起来，按 B 才露面
## 上游：_panel_* 成员 / UIAnchor
## 下游：_build_tabs() / _build_grid() / _build_detail() / _build_capacity_label()
func _build_panel() -> void:
	_panel = Panel.new()
	_panel.name = "BagPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var vp := UIAnchor.viewport_size(self)
	UIAnchor.place(_panel, _panel_mount, _panel_offset, _panel_size, vp)

	var bg := _color_bg
	bg.a = 0.9
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = _color_line
	sb.set_border_width_all(1)
	_panel.add_theme_stylebox_override("panel", sb)

	var title := Label.new()
	title.name = "Title"
	title.text = "行囊"
	title.position = _title_origin
	title.size = _title_size
	title.add_theme_font_size_override("font_size", _title_font_size)
	title.add_theme_color_override("font_color", _color_text)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(title)
	_panel.add_child(title)

	_build_tabs()
	_build_grid()
	_build_detail()
	_build_capacity_label()

	_panel.visible = false


## 作用：生成左侧 4 个页签按钮（全部/种子/作物/材料）
## 大白话：点一下“种子”就只看种子，点“全部”就全看
## 上游：TAB_TEXTS / TAB_KEYS / _tabs_* 成员
## 下游：_on_tab_pressed() / _refresh_tab_styles()
func _build_tabs() -> void:
	for i in TAB_TEXTS.size():
		var btn := Button.new()
		btn.name = "Tab_%d" % i
		btn.text = TAB_TEXTS[i]
		var y_offset: float = float(i) * (_tabs_size.y + _tabs_gap_y)
		btn.position = _tabs_origin + Vector2(0.0, y_offset)
		btn.size = _tabs_size
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		btn.add_theme_font_size_override("font_size", LAYOUT.FONT_SIZE)
		_style_button(btn)
		_apply_font(btn)
		btn.pressed.connect(_on_tab_pressed.bind(TAB_KEYS[i]))
		_panel.add_child(btn)
		_tab_buttons.append(btn)


## 作用：生成背包物品格
## 大白话：把行囊里的东西一格一格摆出来，一格一件
## 上游：_grid_* 成员
## 下游：_on_slot_hover() / _paint_slot()
func _build_grid() -> void:
	for row in _grid_rows:
		for col in _grid_cols:
			var cell := Panel.new()
			cell.name = "Slot_%d_%d" % [row, col]
			var px: float = _grid_origin.x + float(col) * (_grid_cell.x + _grid_gap)
			var py: float = _grid_origin.y + float(row) * (_grid_cell.y + _grid_gap)
			cell.position = Vector2(px, py)
			cell.size = _grid_cell
			cell.mouse_filter = Control.MOUSE_FILTER_STOP
			_style_cell(cell, _color_line, 1)
			_panel.add_child(cell)

			var block := ColorRect.new()
			block.name = "Block"
			block.position = Vector2(_hotbar_cell_inset, _hotbar_cell_inset)
			block.size = Vector2(_grid_cell.x - 6.0, _grid_cell.y - 6.0)
			block.color = Color(0, 0, 0, 0)
			block.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(block)

			var cnt := Label.new()
			cnt.name = "Count"
			cnt.position = _hotbar_count_offset
			cnt.size = Vector2(_grid_cell.x - 2.0, 14)
			cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			cnt.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			cnt.add_theme_font_size_override("font_size", LAYOUT.FONT_SIZE)
			cnt.add_theme_color_override("font_color", _color_text)
			cnt.add_theme_color_override("font_outline_color", _color_outline)
			cnt.add_theme_constant_override("outline_size", 2)
			cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_apply_font(cnt)
			cell.add_child(cnt)

			var idx: int = row * _grid_cols + col
			cell.mouse_entered.connect(_on_slot_hover.bind(idx))
			cell.mouse_exited.connect(_on_slot_exit.bind(idx))
			cell.gui_input.connect(_on_slot_gui_input.bind(idx))
			_slot_cells.append(cell)
			_slot_blocks.append(block)
			_slot_counts.append(cnt)


## 作用：生成右侧详情栏（外框 + 多行文本）
## 大白话：鼠标指哪格，右边就写清楚它叫啥、几阶、什么类、有几个
## 上游：_detail_* 成员
## 下游：_on_slot_hover()
func _build_detail() -> void:
	var box := Panel.new()
	box.name = "Detail"
	box.position = _detail_origin
	box.size = _detail_size
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.25)
	sb.border_color = Color("#3A2C24")
	sb.set_border_width_all(1)
	box.add_theme_stylebox_override("panel", sb)
	_panel.add_child(box)

	_detail_label = Label.new()
	_detail_label.name = "DetailText"
	_detail_label.position = Vector2(_detail_inset, _detail_inset)
	_detail_label.size = Vector2(_detail_size.x - 8.0, _detail_size.y - 8.0)
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.add_theme_font_size_override("font_size", LAYOUT.FONT_SIZE)
	_detail_label.add_theme_color_override("font_color", _color_text)
	_detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(_detail_label)
	box.add_child(_detail_label)


## 作用：生成底部“容量 N/20”文字
## 大白话：告诉你行囊用了几格、总共几格
## 上游：_footer_* 成员
## 下游：_refresh_capacity()
func _build_capacity_label() -> void:
	_capacity_label = Label.new()
	_capacity_label.name = "Capacity"
	_capacity_label.position = _footer_origin
	_capacity_label.size = _footer_size
	_capacity_label.add_theme_font_size_override("font_size", LAYOUT.FONT_SIZE)
	_capacity_label.add_theme_color_override("font_color", _color_text)
	_capacity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(_capacity_label)
	_panel.add_child(_capacity_label)


## 作用：订阅 Events 的物品/快捷栏变更信号
## 大白话：仓库一有风吹草动，界面立刻跟着刷新
## 上游：Events.item_changed / Events.hotbar_changed
## 下游：_on_inventory_changed()
func _connect_events() -> void:
	var bus: Node = get_node_or_null("/root/Events")
	if bus == null:
		return
	if not bus.has_method("subscribe"):
		return
	# 事件总线是 subscribe 方法，不是 Signal —— 不能用 has_signal/connect
	bus.call("subscribe", "item_changed", Callable(self, "_on_inventory_changed"), 60)
	bus.call("subscribe", "hotbar_changed", Callable(self, "_on_inventory_changed"), 60)


## 作用：信号回调，整面板刷新
## 大白话：东西一变，快捷栏和行囊一起重画
## 上游：Events.item_changed / Events.hotbar_changed
## 下游：_refresh_all()
func _on_inventory_changed(_a = null, _b = null) -> void:
	_refresh_all()


## 作用：统一刷新（背包 → 快捷栏 → 页签高亮）
## 大白话：先把仓库读一遍，再按结果把整块界面重画
## 上游：_ready() / toggle() / _on_inventory_changed()
## 下游：_refresh_bag() / _refresh_hotbar() / _refresh_tab_styles()
func _refresh_all() -> void:
	_refresh_bag()
	_refresh_hotbar()
	_refresh_tab_styles()


## 作用：拉取 slots() 数据，按页签过滤后填满物品格
## 大白话：把仓库里的东西按当前页签挑出来，摆进格子里
## 上游：inventory.slots() / slot_count() / capacity()
## 下游：_paint_slot() / _refresh_capacity()
func _refresh_bag() -> void:
	_item_cache.clear()
	var inv: Object = Services.get_service("inventory")
	var raw: Array = []
	if inv != null and inv.has_method("slots"):
		var got: Variant = inv.call("slots")
		if got is Array:
			raw = got

	var all_items: Array = []
	for it in raw:
		if not (it is Dictionary):
			continue
		var d: Dictionary = it
		var id_s: String = String(d.get("id", ""))
		if id_s == "":
			continue
		if int(d.get("count", 0)) <= 0:
			continue
		_item_cache[id_s] = d
		all_items.append(d)

	_slot_items.clear()
	for d in all_items:
		if _filter == "all" or String(d.get("type", "")) == _filter:
			_slot_items.append(d)

	for i in _slot_cells.size():
		_paint_slot(i)

	_refresh_capacity(inv, all_items.size())


## 作用：把第 i 个格子的色块、数量、品阶边框画出来
## 大白话：有东西就刷颜色写数量，没东西就清空
## 上游：_slot_items
## 下游：_item_color() / _rarity_color() / _style_cell()
func _paint_slot(i: int) -> void:
	if i < 0 or i >= _slot_cells.size():
		return
	var cell: Panel = _slot_cells[i]
	var block: ColorRect = _slot_blocks[i]
	var cnt: Label = _slot_counts[i]
	if i >= _slot_items.size():
		block.color = Color(0, 0, 0, 0)
		cnt.text = ""
		_style_cell(cell, _color_line, 1)
		return
	var it: Dictionary = _slot_items[i]
	block.color = _item_color(it)
	cnt.text = str(int(it.get("count", 0)))
	_style_cell(cell, _rarity_color(String(it.get("rarity", ""))), 1)


## 作用：刷新底部“容量 N/20”
## 大白话：告诉你仓库占了几格、上限几格
## 上游：inventory.slot_count() / capacity()
## 下游：_capacity_label
func _refresh_capacity(inv: Object, fallback_used: int) -> void:
	if _capacity_label == null:
		return
	var used: int = fallback_used
	var cap: int = _grid_cols * _grid_rows
	if inv != null:
		if inv.has_method("slot_count"):
			used = int(inv.call("slot_count"))
		if inv.has_method("capacity"):
			cap = int(inv.call("capacity"))
	_capacity_label.text = "容量 %d/%d" % [used, cap]


## 作用：刷新快捷栏格子的色块、数量与选中描边
## 大白话：选中那格描金边 2px，其它格描 1px 深色边
## 上游：inventory.hotbar_size() / hotbar_id(i) / hotbar_index() / count(id)
## 下游：_item_color() / _style_cell()
func _refresh_hotbar() -> void:
	var inv: Object = Services.get_service("inventory")
	var size: int = _hotbar_count
	var sel: int = -1
	if inv != null:
		if inv.has_method("hotbar_size"):
			size = int(inv.call("hotbar_size"))
		if inv.has_method("hotbar_index"):
			sel = int(inv.call("hotbar_index"))

	for i in _hotbar_cells.size():
		var cell: Panel = _hotbar_cells[i]
		var block: ColorRect = _hotbar_blocks[i]
		var cnt: Label = _hotbar_counts[i]

		var id_s: String = ""
		if inv != null and i < size and inv.has_method("hotbar_id"):
			id_s = String(inv.call("hotbar_id", i))

		if id_s == "":
			block.color = Color(0, 0, 0, 0)
			cnt.text = ""
		else:
			var it: Dictionary = _item_cache.get(id_s, {})
			block.color = _item_color(it)
			var n: int = 0
			if inv != null and inv.has_method("count"):
				n = int(inv.call("count", id_s))
			cnt.text = str(n) if n > 0 else ""

		var w: int = 2 if i == sel else 1
		var bc: Color = _color_text if i == sel else _color_line
		_style_cell(cell, bc, w)


## 作用：当前页签按钮高亮（文字变米白，其余变灰）
## 大白话：让你一眼看出现在看的是哪一类
## 上游：_filter
## 下游：_tab_buttons
func _refresh_tab_styles() -> void:
	for i in _tab_buttons.size():
		if i >= TAB_KEYS.size():
			continue
		var active: bool = TAB_KEYS[i] == _filter
		var c: Color = _color_text if active else _color_dim
		_tab_buttons[i].add_theme_color_override("font_color", c)


## 作用：物品色块颜色（优先 item.color，其次退回凡品色）
## 大白话：每件东西自己带颜色就照它画，没带就画成米黄色
## 上游：slots() 每项的 color 字段
## 下游：_paint_slot() / _refresh_hotbar()
func _item_color(it: Dictionary) -> Color:
	var c: Variant = it.get("color", null)
	if c is Color:
		return c as Color
	if c is String and String(c) != "":
		return Color(String(c))
	return _rarity_map["凡品"]


## 作用：品阶 → 边框色（未知一律按凡品）
## 大白话：东西几阶，边框就什么颜色，认不出来就当凡品
## 上游：slots() 每项的 rarity 字段
## 下游：_paint_slot()
func _rarity_color(rarity: String) -> Color:
	if _rarity_map.has(rarity):
		return _rarity_map[rarity]
	return _rarity_map["凡品"]


## 作用：type 英文值转中文显示
## 大白话：把 seed/crop/material 翻成种子/作物/材料
## 上游：slots() 每项的 type 字段
## 下游：_on_slot_hover()
func _type_text(t: String) -> String:
	if t == "seed":
		return "种子"
	if t == "crop":
		return "作物"
	if t == "material":
		return "材料"
	return "未知" if t == "" else t


## 作用：鼠标悬停某格时，把该格物品信息写进详情栏
## 大白话：鼠标指哪格，右边就写出它的名称/品阶/类型/数量
## 上游：_slot_items
## 下游：_detail_label
func _on_slot_hover(index: int) -> void:
	if _hover_slot >= 0 and _hover_slot < _slot_cells.size():
		var prev_cell: Panel = _slot_cells[_hover_slot]
		var prev_color: Color = _color_line
		if _hover_slot < _slot_items.size():
			var prev_it: Dictionary = _slot_items[_hover_slot]
			if not prev_it.is_empty():
				prev_color = _rarity_color(String(prev_it.get("rarity", "")))
		_style_cell(prev_cell, prev_color, 1)

	if index >= 0 and index < _slot_cells.size():
		_style_cell(_slot_cells[index], _color_text, 2)
	_hover_slot = index

	if _detail_label == null:
		return
	if index < 0 or index >= _slot_items.size():
		_detail_label.text = ""
		return
	var it: Dictionary = _slot_items[index]
	var item_name: String = String(it.get("name", ""))
	if item_name == "":
		item_name = String(it.get("id", "未知"))
	var rarity: String = String(it.get("rarity", ""))
	if rarity == "":
		rarity = "凡品"
	var type_s: String = _type_text(String(it.get("type", "")))
	var n: int = int(it.get("count", 0))
	_detail_label.text = "名称：%s\n品阶：%s\n类型：%s\n数量：%d" % [
		item_name, rarity, type_s, n,
	]


## 作用：处理背包格子上的鼠标输入（拖拽起点 / 右键塞进快捷栏）
## 大白话：按住背包格可以往快捷栏拖；右键直接丢进当前选中的快捷栏格
## 上游：_build_grid() 中每格的 gui_input
## 下游：_apply_drag() / inventory.hotbar_index() / inventory.set_hotbar()
func _on_slot_gui_input(event: InputEvent, index: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_drag_kind = "slot"
			_drag_index = index
		elif _drag_kind != "":
			_apply_drag("slot", index)
			_drag_kind = ""
			_drag_index = -1
	elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		if index >= 0 and index < _slot_items.size():
			var it: Dictionary = _slot_items[index]
			var id: String = String(it.get("id", ""))
			if id != "":
				var inv: Object = Services.get_service("inventory")
				var ok: bool = inv != null
				ok = ok and inv.has_method("hotbar_index")
				ok = ok and inv.has_method("set_hotbar")
				if ok:
					var hidx: int = int(inv.call("hotbar_index"))
					inv.call("set_hotbar", hidx, id)
					_refresh_all()
	get_viewport().set_input_as_handled()


## 作用：执行一次拖拽落点（快捷栏↔快捷栏交换 / 背包→快捷栏）
## 大白话：松手那一刻，看看刚才从哪、现在到哪，该怎么挪就怎么挪
## 上游：_on_hotbar_gui_input() / _on_slot_gui_input() 的鼠标松开
## 下游：inventory.hotbar_id() / inventory.set_hotbar() / inventory.select_hotbar()
func _apply_drag(target_kind: String, target_index: int) -> void:
	var src_kind: String = _drag_kind
	var src_index: int = _drag_index
	var inv: Object = Services.get_service("inventory")
	if inv == null:
		_drag_kind = ""
		_drag_index = -1
		return

	if src_kind == "hotbar" and target_kind == "hotbar":
		if src_index != target_index:
			var can: bool = inv.has_method("hotbar_id")
			can = can and inv.has_method("set_hotbar")
			if can:
				var a: String = String(inv.call("hotbar_id", src_index))
				var b: String = String(inv.call("hotbar_id", target_index))
				inv.call("set_hotbar", src_index, b)
				inv.call("set_hotbar", target_index, a)
	elif src_kind == "slot" and target_kind == "hotbar":
		if src_index >= 0 and src_index < _slot_items.size():
			var it: Dictionary = _slot_items[src_index]
			var id: String = String(it.get("id", ""))
			if id != "" and inv.has_method("set_hotbar"):
				inv.call("set_hotbar", target_index, id)
				if inv.has_method("select_hotbar"):
					inv.call("select_hotbar", target_index)
	# 源是 hotbar、目标是 slot：背包自动排布，忽略
	# 源是 slot、目标是 slot：忽略

	_refresh_all()
	_drag_kind = ""
	_drag_index = -1


## 作用：鼠标离开背包格时恢复边框并清空详情栏
## 大白话：鼠标一走，刚才的亮框褪回原样，右边的资料也擦掉
## 上游：_build_grid() 中每格的 mouse_exited
## 下游：_style_cell() / _rarity_color() / _detail_label
func _on_slot_exit(index: int) -> void:
	if index != _hover_slot:
		return
	if index >= 0 and index < _slot_cells.size():
		var color: Color = _color_line
		if index < _slot_items.size():
			var it2: Dictionary = _slot_items[index]
			if not it2.is_empty():
				color = _rarity_color(String(it2.get("rarity", "")))
		_style_cell(_slot_cells[index], color, 1)
	_hover_slot = -1
	if _detail_label != null:
		_detail_label.text = ""


## 作用：点击页签，切换筛选类别并重画格子
## 大白话：点了哪个页签就只看哪一类
## 上游：页签按钮 pressed
## 下游：_refresh_bag() / _refresh_tab_styles()
func _on_tab_pressed(key: String) -> void:
	_filter = key
	if _detail_label != null:
		_detail_label.text = ""
	_refresh_bag()
	_refresh_tab_styles()


## 作用：快捷栏格子被左键点击 → 切换选中
## 大白话：点一下那格，手上的东西就换成它
## 上游：快捷栏 Panel 的 gui_input
## 下游：_select_hotbar()
func _on_hotbar_gui_input(event: InputEvent, index: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_drag_kind = "hotbar"
			_drag_index = index
			_select_hotbar(index)
		elif _drag_kind != "":
			_apply_drag("hotbar", index)
			_drag_kind = ""
			_drag_index = -1
	elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		var inv: Object = Services.get_service("inventory")
		if inv != null and inv.has_method("set_hotbar"):
			inv.call("set_hotbar", index, "")
		_refresh_all()
	get_viewport().set_input_as_handled()


## 作用：调用仓库的 select_hotbar(i) 并刷新显示
## 大白话：告诉仓库“我要用第 i 格”，然后金边挪过去
## 上游：_on_hotbar_gui_input() / 数字键
## 下游：inventory.select_hotbar() / _refresh_hotbar()
func _select_hotbar(index: int) -> void:
	var inv: Object = Services.get_service("inventory")
	if inv != null and inv.has_method("select_hotbar"):
		inv.call("select_hotbar", index)
	_refresh_hotbar()


## 作用：把物理键码映射成快捷栏下标
## 大白话：按 1 就是第一格，按 8 就是第八格
## 上游：_unhandled_input()
## 下游：_select_hotbar()
func _hotbar_index_from_key(code: int) -> int:
	if code >= KEY_1 and code < KEY_1 + _hotbar_count:
		return code - KEY_1
	return -1


## 作用：处理 B 键开合面板、数字键切快捷栏
## 大白话：按 B 弹/收行囊，按数字键换手上的东西
## 上游：引擎输入事件
## 下游：toggle() / _select_hotbar()
func _unhandled_input(event: InputEvent) -> void:
	if InputMap.has_action("bag") and event.is_action_pressed("bag"):
		toggle()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			var idx: int = _hotbar_index_from_key(key.physical_keycode)
			if idx >= 0:
				_select_hotbar(idx)
				get_viewport().set_input_as_handled()


## 作用：开/关背包面板
## 大白话：按一下显示，不暂停游戏，再按一下收起，点世界照旧
## 上游：_unhandled_input() / 外部模块
## 下游：_refresh_all()
func toggle() -> void:
	if _panel == null:
		return
	_panel.visible = not _panel.visible
	if _panel.visible:
		_refresh_all()
	elif _detail_label != null:
		_detail_label.text = ""


## 作用：查询面板是否打开
## 大白话：问一句“行囊现在开着吗”
## 上游：外部模块经 Services.get_service("bag") 调用
## 下游：_panel.visible
func is_open() -> bool:
	return _panel != null and _panel.visible
