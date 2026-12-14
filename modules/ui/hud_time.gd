extends Label
## HUD 时间显示组件。
##
## 在功能链上的位置：纯消费者——只把时间模块里的当前时刻显示成 HH:MM。
## 上游：GameTime.GAME_HOUR（项目里唯一的权威时间源）。
## 下游：只改自己的 text，不写任何全局参数，也不再自己推进时间。
##
## 大白话：它就是一块挂在界面上的表盘，自己不掌握时间，只是去问「时间模块」现在几点，
##         然后照着显示出来。

## 上一次写进界面的文本，与当前值相同时就不重复赋值，省掉无谓的属性写入。
var _last_text: String = ""


## 作用：进入场景树时先把当前时刻显示出来，避免开局有一帧空白。
## 大白话：表盘一出现就先看一次时间并显示，不会先空一下再跳出来。
## 上游：引擎。下游：_format_time。
func _ready() -> void:
	_last_text = _format_time(GameTime.GAME_HOUR)
	text = _last_text


## 作用：每帧从时间模块取当前时刻并刷新显示。
## 大白话：每一帧问一次时间模块「现在几点」，数字变了才去改屏幕上的字。
## 上游：引擎每帧驱动。下游：_format_time 生成文本，仅当文本变化时才写 text。
## 说明：时间推进完全由 GameTime 负责，这里不参与计算，也不读 GlobalParams。
func _process(_delta: float) -> void:
	var shown: String = _format_time(GameTime.GAME_HOUR)
	if shown != _last_text:
		_last_text = shown
		text = shown


## 作用：把「小时数」格式化成 HH:MM 文本。
## 大白话：把「6.5 小时」这种数字翻译成「06:30」这种看得懂的写法。
## 上游：_ready 与 _process。下游：无（纯函数，不读全局状态、不写控件）。
## 单独拆出来的原因：格式化逻辑无副作用，必要时可以脱离节点单独验证。
func _format_time(hours_value: float) -> String:
	var total_minutes: int = int(floor(hours_value * 60.0))
	var hh: int = int(total_minutes / 60) % 24
	var mm: int = total_minutes % 60
	return "%02d:%02d" % [hh, mm]
