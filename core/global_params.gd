extends Node
## 全局变量总表（单独的执行文件）。
##
## 项目里所有跨模块共享的全局变量都声明在这个文件里，运行时由 autoload 常驻，
## 相关模块直接读写，例如：GlobalParams.TIME_DAY_LENGTH_SEC = 600.0
##
## 约定：调整只影响「之后」的推进方式，不重算已经过去的时间。
##
## 读写关系（功能链）：
##   写入方：modules/ui/hud.gd 的两个回调，写 HUD_GRID_ENABLED 与 HUD_GRID_CELL_SIZE。
##   读取方：core/time/game_time.gd 读三个 TIME_* 参数推进游戏时间；
##          modules/inventory/inventory_module.gd 读三个 ECO_ 参数决定兑换比率；
##          modules/ui/hud_grid_overlay.gd 读两个 HUD_GRID_* 参数决定画不画、格子多大；
##          modules/ui/hud.gd 的 _process 读 HUD_GRID_ENABLED 决定间距输入框显隐；
##          modules/farm/farm_field.gd 读三个 INTERACT_ 参数决定交互校验与提示；
##          天气参数已迁入 Config 的 weather 段（modules/weather/celestial_bodies.gd 读取）。
##   注意：modules/ui/hud_time.gd 已不再直接读本文件，它改为读 GameTime.GAME_HOUR。
## 本文件没有函数，只有变量声明。
##
## 大白话：这里是游戏的总控面板，时间快慢、网格开关、格子大小这些「旋钮」全放这儿；
##         谁想读或改，都到这个文件里找对应名字的旋钮。

# ---- 时间 ----

## 时间参数的总开关：是否允许在运行中动态调整下面这些时间参数。
## true 允许调整；false 禁止调整。
var TIME_ALLOW_DYNAMIC_ADJUST: bool = true

## 一个游戏日等于多少现实秒。数值越小，一天过得越快。
var TIME_DAY_LENGTH_SEC: float = 1200.0

## 时间系统的计算间隔，单位现实秒。数值越小推进越精确，但每秒计算次数越多。
var TIME_TICK_SEC: float = 0.1

## 开局时刻，单位小时，范围 0 到 24。0 与 24 都表示午夜零点。
var TIME_START_HOUR: float = 6.0

## 全局时间倍速。1.0 为正常速度，大于 1 更快，小于 1 更慢，用于调试与加速。
var TIME_SPEED_SCALE: float = 1.0

# ---- HUD ----

## HUD 网格开关。true 显示 HUD 网格，false 隐藏。用于界面布局时的对齐参考。
var HUD_GRID_ENABLED: bool = false

## HUD 网格的格子边长，单位像素。可运行时调整：改完网格立即按新间距重绘。
var HUD_GRID_CELL_SIZE: float = 16.0

# ---- 经济 ----

## 法箓的面值，以通宝计。这是主干汇率（法箓 ↔ 通宝）的**唯一基准**：
## 卖价与买价都由它派生，只改这一个数，两个方向会一起动。
var ECO_FALU_BASE_TONGBAO: float = 100.0

## 卖出折扣：把法箓卖给钱庄换通宝时，只能拿到面值的这么多。0.9 = 钱庄抽一成。
var ECO_EXCHANGE_SELL_RATIO: float = 0.9

## 买入溢价：想用通宝换法箓时，要付面值的这么多倍。10.0 = 十倍面值。
## 与 ECO_EXCHANGE_SELL_RATIO 的比值就是双向兑换的价差，决定了无法套利。
var ECO_EXCHANGE_BUY_RATIO: float = 10.0


# ---- 交互 ----

## 交互是否强制「手持物」语义。
## true：点田地等交互只用快捷栏当前选中格里的物品；选中格为空就拒绝交互，
##       绝不会自动改用其它格子或默认作物。
## false：退回旧的宽松行为（拿不到手持物就用默认作物），仅供调试。
var INTERACT_REQUIRE_HELD_ITEM: bool = true

## 选中格物品耗尽后，是否自动跳到下一个有物品的格子。
## 默认 false —— 玩家没主动换格，就不许替他换。
var INTERACT_AUTO_SWITCH_ON_EMPTY: bool = false

## 交互被拒绝时，是否在左上角飘字提示原因。
var INTERACT_TOAST_ON_DENY: bool = true
