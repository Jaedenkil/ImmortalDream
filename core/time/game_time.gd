extends Node
## 时间模块（autoload 名 GameTime）——项目里唯一的权威时间源。
##
## 同时记录两套时间：
##   现实时间：REAL_ELAPSED_SEC（游戏跑了多久，单调递增，不受系统改时间影响）
##             REAL_UNIX_TIME（真实世界的当前时间戳，来自系统时钟）
##   游戏时间：GAME_SECONDS（内部真身，存秒避免浮点误差累积）→ 换算成 GAME_HOUR / GAME_DAY
##
## 在功能链上的位置：时间的「生产者」。
## 上游：配置来自 GlobalParams（TIME_START_HOUR / TIME_DAY_LENGTH_SEC / TIME_SPEED_SCALE）。
## 下游：modules/ui/hud_time.gd 读 GAME_HOUR 显示；后续的太阳光照模块也读 GAME_HOUR 算角度。
##
## 大白话：它就是游戏里的那口钟。谁想知道「现在几点、第几天、这局玩了多久」，都来问它。
##
## TODO（占位，暂不实现）：等需要「时间到了就触发某事」时再加信号：
##   signal hour_changed(hour: float)   # 游戏内整点变化
##   signal day_passed(day: int)        # 跨天
## 现在消费者每帧读一次就够，先不加，避免做了没人用。

## 一小时多少秒。换算常量，不要改。
const SECONDS_PER_HOUR: float = 3600.0
## 一天多少小时。换算常量，不要改。
const HOURS_PER_DAY: float = 24.0
## 一天多少秒，等于 HOURS_PER_DAY × SECONDS_PER_HOUR。
const SECONDS_PER_DAY: float = 86400.0

## 游戏已经运行了多少现实秒。单调递增，暂停也照常增长（对应「暂停时现实时间继续走」）。
var REAL_ELAPSED_SEC: float = 0.0

## 真实世界的当前时间戳（Unix 秒），每帧从系统时钟刷新。
## 用途：需要显示真实日期、或按现实日期做活动时读取。
var REAL_UNIX_TIME: float = 0.0

## 游戏内累计秒数，是游戏时间的内部真身；对外请用 GAME_HOUR / GAME_DAY。
var GAME_SECONDS: float = 0.0

## 游戏内当前时刻，单位小时，范围 0 到 24。消费者读这个。
var GAME_HOUR: float = 0.0

## 游戏内第几天，从 1 开始计数。
var GAME_DAY: int = 1

## 是否暂停。暂停只停游戏时间；现实时间照常走。
var IS_PAUSED: bool = false


## 作用：初始化时钟——设好不被暂停影响的处理模式，并把游戏时间拨到配置的起始时刻。
## 大白话：钟刚开机，先保证「哪怕游戏暂停了它也不停」，然后把指针拨到设定的起点（比如早上 6 点）。
## 上游：引擎在 autoload 挂载时调用一次，早于主场景。
## 下游：_refresh_derived 算出 GAME_HOUR / GAME_DAY。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	REAL_UNIX_TIME = Time.get_unix_time_from_system()
	GAME_SECONDS = fmod(float(GlobalParams.TIME_START_HOUR), HOURS_PER_DAY) * SECONDS_PER_HOUR
	if GAME_SECONDS < 0.0:
		GAME_SECONDS += SECONDS_PER_DAY
	_refresh_derived()


## 作用：每帧推进两套时间，并在未暂停时推进游戏时间。
## 大白话：每一帧给「玩了多久」和「真实世界现在几点」都记一笔；如果没暂停，再按设定的
##         一天长度和倍速把游戏时间往前拨一点。
## 上游：引擎每帧驱动（process_mode 是 ALWAYS，所以游戏暂停时本函数仍会被调用）。
## 下游：_refresh_derived 把秒数换算成小时与天数。
## 保护：一天的现实秒数必须为正，否则跳过游戏时间推进，避免除零。
func _process(delta: float) -> void:
	REAL_ELAPSED_SEC += delta
	REAL_UNIX_TIME = Time.get_unix_time_from_system()
	if IS_PAUSED:
		return
	var day_length: float = GlobalParams.TIME_DAY_LENGTH_SEC
	if day_length > 0.0:
		GAME_SECONDS += delta * (SECONDS_PER_DAY / day_length) * GlobalParams.TIME_SPEED_SCALE
	_refresh_derived()


## 作用：把累计秒数换算成「第几天」和「当前小时」。
## 大白话：内部记的是秒，这里把它翻译成人看得懂的「第 3 天 14:25」。
## 上游：_ready 与 _process。
## 下游：只写 GAME_DAY / GAME_HOUR 两个对外字段，供消费者读取。
func _refresh_derived() -> void:
	GAME_DAY = int(floor(GAME_SECONDS / SECONDS_PER_DAY)) + 1
	GAME_HOUR = fmod(GAME_SECONDS, SECONDS_PER_DAY) / SECONDS_PER_HOUR


## 作用：把游戏时间直接跳到当天的指定小时（调试或剧情跳转用）。
## 大白话：把钟的指针直接拨到今天某个整点，天数不变。
## 上游：HUD 的时间操控滑块会调用它。
## 下游：改完立刻 _refresh_derived，消费者下一帧就能看到新时刻。
func set_hour(hour_value: float) -> void:
	var day_index: float = floor(GAME_SECONDS / SECONDS_PER_DAY)
	var clamped: float = clampf(hour_value, 0.0, HOURS_PER_DAY - 0.001)
	GAME_SECONDS = day_index * SECONDS_PER_DAY + clamped * SECONDS_PER_HOUR
	_refresh_derived()


## 作用：暂停或恢复游戏时间。
## 大白话：按下暂停键——游戏时间停住，但「这局玩了多久」和真实世界时间照常走。
## 上游：将来的暂停菜单、过场动画会调用。
## 下游：只改 IS_PAUSED，_process 下一帧据此决定要不要推进游戏时间。
func set_paused(paused: bool) -> void:
	IS_PAUSED = paused
