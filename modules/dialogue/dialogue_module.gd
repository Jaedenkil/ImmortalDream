extends Node
## 功能链：业务模块 open_dialogue(路径, 起播点) → DialogueManager 气泡（播完自毁）→ is_open() 供守卫查询
## 上游：quest 等模块经 Services 拉取 "dialogue"；DialogueManager autoload（addons/dialogue_manager）
## 下游：注册服务 "dialogue"；经 Events 广播 dialogue_started / dialogue_ended；
##       InputRouter / player / farm / menu 的守卫读取 is_open()。
## 大白话：对话的开关和记账。谁想说话就调 open_dialogue，说完自动登记"关了"；世界不暂停（WoW 式），
##         靠各处守卫冻结交互与移动，避免气泡背后世界还在动。
## 说明：气泡用 Dialogue Manager 自带 example balloon（layer 100，盖住菜单层 10，播完 queue_free）。

## 当前是否有一场对话在进行（open 即置位，防连点开两个气泡）
var _open: bool = false
## 当前对话文件路径（给事件 payload 用）
var _current_path: String = ""


## 作用：注册服务、连接 DialogueManager 的两个生命周期信号。
## 大白话：把耳朵贴到对话系统上，开始/结束都喊一嗓子记下来。
## 上游：装配器挂载。下游：open_dialogue / is_open。
func _ready() -> void:
	Services.register("dialogue", self)
	var dm: Node = get_node_or_null("/root/DialogueManager")
	if dm == null:
		push_warning("对话模块：找不到 DialogueManager autoload，对话将不可用")
		return
	dm.connect("dialogue_started", _on_dm_started)
	dm.connect("dialogue_ended", _on_dm_ended)


## 作用：打开一场对话。
## 大白话：读对话文件，弹出气泡，从指定节点开始播。
## 上游：quest 模块交互（Services 拉取）。下游：DialogueManager.show_example_dialogue_balloon。
## 返回：是否成功打开。
func open_dialogue(path: String, cue: String = "") -> bool:
	if _open:
		return false
	var dm: Node = get_node_or_null("/root/DialogueManager")
	if dm == null:
		return false
	if not ResourceLoader.exists(path):
		push_warning("对话模块：对话文件不存在 %s" % path)
		return false
	var res: Variant = load(path)
	if res == null:
		push_warning("对话模块：对话文件加载失败 %s" % path)
		return false
	_current_path = path
	# 立即置位：show 是延迟启动的，防玩家两帧内连点开出两个气泡
	_open = true
	dm.call("show_example_dialogue_balloon", res, cue)
	return true


## 作用：对话是否进行中。
## 大白话：外面问一下现在有没有人在说话。
## 上游：各输入守卫。下游：无。
func is_open() -> bool:
	return _open


## 作用：对话系统报告开始时广播事件。
## 大白话：开始说话了，通知各方。
## 上游：DialogueManager.dialogue_started。下游：Events("dialogue_started")。
func _on_dm_started(_resource: Variant) -> void:
	Events.emit_event("dialogue_started", {"file": _current_path})


## 作用：对话系统报告结束时复位状态并广播事件。
## 大白话：说完了，记账清零，通知各方。
## 上游：DialogueManager.dialogue_ended。下游：Events("dialogue_ended")。
func _on_dm_ended(_resource: Variant) -> void:
	if not _open:
		return
	_open = false
	Events.emit_event("dialogue_ended", {"file": _current_path})
