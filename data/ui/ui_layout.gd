extends RefCounted
## UI 布局总表（全项目唯一的界面几何来源）。
##
## 在功能链上的位置：被 modules/ui/*.gd 通过 preload 引用；改这里就是改界面长相。
## 上游：无（纯常量）。下游：hud.gd / bag_panel.gd / toast_layer.gd / menu_controller.gd。
##
## 大白话：所有界面部件贴哪儿、多大、什么颜色、用什么字，全在这一个文件里。
##         脚本里不许再出现写死的坐标——想挪位置就改这张表。
##
## 约定：
##   1. 全部用**绝对像素**，基准是逻辑分辨率 640×360（见 project.godot 的 display 段）。
##   2. 锚点语义见 MOUNT_* 与 modules/ui/ui_anchor.gd 的 resolve()。
##   3. 本文件没有函数，只有常量数据。

# ---- 锚点方式 ----
const MOUNT_CENTER: int = 0
const MOUNT_TOP_LEFT: int = 1
const MOUNT_TOP_RIGHT: int = 2
const MOUNT_BOTTOM_LEFT: int = 3
const MOUNT_BOTTOM_RIGHT: int = 4
const MOUNT_TOP_CENTER: int = 5
const MOUNT_BOTTOM_CENTER: int = 6

## 逻辑分辨率基准（与 project.godot 的 display 段保持一致）。
const BASE_SIZE := Vector2(640.0, 360.0)

# ---- HUD ----
## 一行描述一个 HUD 组件：
##   ID      组件标识，必须与 HUD 节点下的子节点名一致
##   MOUNT   锚点方式（上面的 MOUNT_*）
##   POS_X   距该锚点的向内缩进（像素）
##   POS_Y   距该锚点的向内缩进（像素）
##   SCALE   组件缩放倍率，以该锚点为中心
const HUD_ENTRIES: Array[Dictionary] = [
	{"ID": "time", "MOUNT": 3, "POS_X": 16.0, "POS_Y": 16.0, "SCALE": 2.0},
	{"ID": "TimeControlToggle", "MOUNT": 2, "POS_X": 8.0, "POS_Y": 84.0, "SCALE": 1.0},
	{"ID": "HourSlider", "MOUNT": 2, "POS_X": 8.0, "POS_Y": 124.0, "SCALE": 1.0},
	{"ID": "TimeSpeed", "MOUNT": 2, "POS_X": 8.0, "POS_Y": 160.0, "SCALE": 1.0},
	{"ID": "RiceCount", "MOUNT": 4, "POS_X": 16.0, "POS_Y": 16.0, "SCALE": 2.0},
	{"ID": "CurrencyBar", "MOUNT": 4, "POS_X": 16.0, "POS_Y": 48.0, "SCALE": 1.5},
	{"ID": "HourRate", "MOUNT": 4, "POS_X": 16.0, "POS_Y": 80.0, "SCALE": 1.5},
	{"ID": "QuestTracker", "MOUNT": 2, "POS_X": 16.0, "POS_Y": 200.0, "SCALE": 1.0},
]

# ---- 行囊（快捷栏 + 背包面板）----
## hotbar  快捷栏：贴底居中，offset 为距底缩进
## panel   背包面板：贴屏幕正中
## 其余字段（title/tabs/grid/detail/footer）的 origin 都是**面板内局部坐标**
const BAG := {
	"hotbar": {
		"mount": MOUNT_BOTTOM_CENTER,
		"offset": Vector2(0.0, 8.0),
		"count": 8,
		"cell": Vector2(24.0, 24.0),
		"gap": 4.0,
		"cell_inset": 3.0,
		"count_offset": Vector2(1.0, 8.0),
	},
	"panel": {
		"mount": MOUNT_CENTER,
		"offset": Vector2(0.0, 0.0),
		"size": Vector2(340.0, 220.0),
	},
	"title": {"origin": Vector2(8.0, 4.0), "size": Vector2(324.0, 16.0), "font_size": 16},
	"tabs": {"origin": Vector2(8.0, 26.0), "size": Vector2(52.0, 20.0), "gap_y": 2.0},
	"grid": {
		"origin": Vector2(68.0, 26.0),
		"cols": 5,
		"rows": 4,
		"cell": Vector2(24.0, 24.0),
		"gap": 4.0,
		"cell_inset": 3.0,
		"count_offset": Vector2(1.0, 8.0),
	},
	"detail": {"origin": Vector2(212.0, 26.0), "size": Vector2(120.0, 160.0), "inset": 4.0},
	"footer": {"origin": Vector2(8.0, 198.0), "size": Vector2(324.0, 16.0)},
}

# ---- 获得物品飘字 ----
const TOAST := {
	"mount": MOUNT_TOP_LEFT,
	"offset": Vector2(16.0, 16.0),
	"width": 220.0,
	"max_count": 5,
	"hold_time": 1.2,
	"fade_time": 0.4,
	"font_size": 12,
	"outline_size": 2,
}

# ---- 菜单 ----
const MENU := {
	"pause_size": Vector2(240.0, 170.0),
	"settings_size": Vector2(580.0, 330.0),
	"group_col_width": 88.0,
	"row_label_width": 120.0,
	"bar_width": 160.0,
	"value_label_width": 36.0,
	"key_button_width": 110.0,
}

# ---- 配色 ----
const COLORS := {
	"text": "#E5DFD0",
	"line": "#241A15",
	"bg": "#241A15",
	"cell_bg": "#1A1310",
	"dim": "#9A8A78",
	"outline": "#000000",
}

## 品阶边框色。键是 items.json 里 RARITY 的取值。
const RARITY_COLORS := {
	"凡品": "#D8C9A3",
	"下品": "#8FB061",
	"中品": "#527E8E",
	"上品": "#7A4E86",
	"极品": "#E07B3E",
}

## 全局像素字体。
const FONT_PATH := "res://assets/fonts/ark-pixel-12px-proportional-zh_hans.ttf"
const FONT_SIZE := 12
