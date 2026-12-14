extends Control
## HUD 网格覆盖层（铺满全屏、鼠标穿透，不阻挡 3D 操作）。
##
## 在功能链上的位置：纯消费者。只读全局参数，既不写参数也不管任何 UI 控件。
## 上游：GlobalParams.HUD_GRID_ENABLED（画不画）与 HUD_GRID_CELL_SIZE（格子多大），
##       这两个值由 modules/ui/hud.gd 上的开关和输入框写入。
## 下游：_draw 画出网格线，叠加在 3D 画面之上。
##
## 大白话：它是一张透明的方格纸，盖在画面上；总闸说「显示」它就画格线，
##         说「不显示」它就一片空白。

## 网格线颜色：半透明白，避免完全遮住 3D 画面。
const LINE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.18)

## 上一次已知的开关状态，用于和当前参数值比对，判断是否需要重绘。
var _enabled: bool = false
## 上一次已知的格子边长，同上。
var _cell: float = 0.0


## 作用：进入场景树时记下当前参数作为基准。
## 大白话：方格纸刚铺上来，先把「现在开没开、格子多大」记在心里，作为对照的起点。
## 上游：引擎。下游：只读 GlobalParams，不调任何绘制。
## 避免第一帧因为「初值不同」而白重绘一次。
func _ready() -> void:
	_enabled = GlobalParams.HUD_GRID_ENABLED
	_cell = GlobalParams.HUD_GRID_CELL_SIZE


## 作用：每帧比对开关与边长，任一变化就请求重绘。
## 大白话：每一帧瞄一眼总闸有没有被改；改了才重画一次，没改就什么都不做，省性能。
## 上游：引擎每帧驱动。下游：queue_redraw 触发 _draw。
## 之所以不在信号里重绘：参数可能被任意模块直接改，轮询能覆盖所有写入路径。
func _process(_delta: float) -> void:
	var now_enabled: bool = GlobalParams.HUD_GRID_ENABLED
	var now_cell: float = GlobalParams.HUD_GRID_CELL_SIZE
	if now_enabled != _enabled or now_cell != _cell:
		_enabled = now_enabled
		_cell = now_cell
		queue_redraw()


## 作用：按当前格子边长铺满横竖线。
## 大白话：真正画线的那一步——横着画一排、竖着画一排，间距就是设定的格子大小；
##         关着的时候一条都不画。
## 上游：引擎重绘时调用（由 _process 的 queue_redraw 触发）。
## 下游：只调用 draw_line，不改任何状态。
## 保护：关闭状态或边长非正数时直接返回，避免死循环。
func _draw() -> void:
	if not _enabled or _cell <= 0.0:
		return
	var area: Vector2 = size
	var x: float = 0.0
	while x <= area.x:
		draw_line(Vector2(x, 0.0), Vector2(x, area.y), LINE_COLOR, 1.0)
		x += _cell
	var y: float = 0.0
	while y <= area.y:
		draw_line(Vector2(0.0, y), Vector2(area.x, y), LINE_COLOR, 1.0)
		y += _cell
