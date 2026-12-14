extends Node
## 功能链：events.json 事件定义 → 订阅登记 → 按 order 升序分发通知
## 上游：res://data/config/events.json、各模块 subscribe
## 下游：各模块回调
## 大白话：广播站。谁想听什么就登记，事件发生时按顺序喊一遍。
## 铁律：事件只做通知，禁止请求-响应（不要在事件里等返回值/改状态求结果）。

## 事件名 -> 定义（来自 events.json）
var _known: Dictionary = {}
## 事件名 -> Array[{cb: Callable, order: int}]
var _handlers: Dictionary = {}


## 作用：载入事件定义表（失败只警告，空表可用）。
## 大白话：先把“有哪些合法事件”的清单读进来。
## 上游：res://data/config/events.json
## 下游：无（初始化）
func _ready() -> void:
	var path: String = "res://data/config/events.json"
	if not FileAccess.file_exists(path):
		push_warning("Events：找不到 %s，事件表为空" % path)
		return
	var text: String = FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if data is Dictionary:
		_known = data
	else:
		push_warning("Events：%s 不是合法 JSON，事件表为空" % path)


## 作用：订阅事件。
## 大白话：登记“这个事件发生时喊我一下”，order 小的先喊。
## 上游：各模块驱动 _ready
## 下游：emit_event
func subscribe(event_name: String, cb: Callable, order: int = 100) -> void:
	if event_name == "":
		push_warning("Events：订阅事件名为空，忽略")
		return
	var list: Array = _handlers.get(event_name, [])
	list.append({"cb": cb, "order": order})
	_handlers[event_name] = list


## 作用：分发事件（未知事件警告但照常分发）。
## 大白话：按 order 从小到大依次通知，谁的回调失效就跳过。
## 上游：各模块驱动
## 下游：订阅者回调
func emit_event(event_name: String, payload: Dictionary = {}) -> void:
	if not _known.has(event_name):
		push_warning("Events：未知事件 %s（照常分发）" % event_name)
	if not _handlers.has(event_name):
		return
	var list: Array = _handlers[event_name]
	list.sort_custom(func(a, b): return int(a.get("order", 100)) < int(b.get("order", 100)))
	for item in list:
		if not (item is Dictionary):
			continue
		var cb: Callable = (item as Dictionary).get("cb", Callable())
		if cb.is_valid():
			cb.call(payload)
