extends RefCounted
## 用户设置基线表（默认值 + 面板 schema）。
##
## 在功能链上的位置：被 core/settings/settings_store.gd preload；面板按此表生成。
## 上游：无。下游：Settings autoload 读取；user://settings.cfg 覆盖此表。
##
## 大白话：设置面板长什么样、每个开关的默认值是多少，全在这张表里；加一项设置只需要加一条。

## 设置文件版本号（将来格式变化时用于迁移）。
const VERSION: int = 1

## 可重绑动作与默认物理键码。
const ACTIONS := {
	"move_forward": KEY_W,
	"move_back": KEY_S,
	"move_left": KEY_A,
	"move_right": KEY_D,
	"run": KEY_SHIFT,
	"jump": KEY_SPACE,
	"interact": KEY_F,
	"bag": KEY_B,
}

## 动作的中文显示名。
const ACTION_LABELS := {
	"move_forward": "前进",
	"move_back": "后退",
	"move_left": "左移",
	"move_right": "右移",
	"run": "奔跑",
	"jump": "跳跃",
	"interact": "交互",
	"bag": "行囊",
}

## 设置面板分组。
const GROUPS := [
	{"id": "video", "label": "画面"},
	{"id": "audio", "label": "音频"},
	{"id": "controls", "label": "操作"},
	{"id": "debug", "label": "调试"},
]

## 设置项定义。type: choice / slider / toggle / keybinds
## choice 的 options 是显示名；values（可选）是实际存储值，缺省存显示名本身。
const ITEMS := [
	{"id": "window_mode", "group": "video", "label": "窗口模式", "type": "choice", "options": ["窗口", "全屏（窗口化）", "全屏（独占）"], "default": "窗口"},
	{"id": "resolution", "group": "video", "label": "分辨率", "type": "choice", "options": ["屏幕原生", "1920×1080", "1600×900", "1280×720"], "default": "1280×720"},
	{"id": "pixel_stretch", "group": "video", "label": "像素适配", "type": "choice", "options": ["扩展（无黑边）", "整数（像素完美）", "填充（拉伸铺满）"], "default": "扩展（无黑边）"},
	{"id": "fps_limit", "group": "video", "label": "帧率上限", "type": "choice", "options": ["无限制", "60", "120"], "default": "60"},
	{"id": "master_volume", "group": "audio", "label": "主音量", "type": "slider", "min": 0, "max": 100, "default": 80},
	{"id": "music_volume", "group": "audio", "label": "音乐", "type": "slider", "min": 0, "max": 100, "default": 70},
	{"id": "sfx_volume", "group": "audio", "label": "音效", "type": "slider", "min": 0, "max": 100, "default": 80},
	{"id": "keybinds", "group": "controls", "label": "键位", "type": "keybinds"},
	{"id": "dev_overlay", "group": "debug", "label": "开发信息角", "type": "toggle", "default": true},
	{"id": "skin_debug", "group": "debug", "label": "皮肤（调试）", "type": "choice", "options": ["太极界", "虚渊"], "values": ["tai_jie", "xu_yuan"], "default": "tai_jie"},
]
