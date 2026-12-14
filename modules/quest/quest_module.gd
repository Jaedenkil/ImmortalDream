extends Node3D

# 功能链：Config 读任务/NPC 配置 -> 代码搭 NPC 与任务表 -> 订阅交互/rice_changed -> 任务状态机与光标浮标。
# 上游：Main/Modules 装配器挂载；Config、Services、Events 为 autoload。
# 下游：发 quest_accepted/quest_progress/quest_ready/quest_completed；改 NPC Marker 与鼠标光标。
# 大白话：广场上放一个老修士，右键/交互接任务，收灵米推进，够了再回去交任务。

enum State { AVAILABLE, ACTIVE, READY, COMPLETED }

const FONT_PATH := "res://assets/fonts/ark-pixel-12px-proportional-zh_hans.ttf"

var npc_pos: Vector3 = Vector3(4.0, 0.0, 9.0)
var table_path: String = "res://data/config/quests.json"
var interact_range: float = 5.0
var dialogue_path: String = "res://data/dialogue/lao_xiu_shi.dialogue"

var _quest: Dictionary = {}
var _state: State = State.AVAILABLE
var _progress: int = 0
var _baseline_total: int = 0
var _last_total: int = 0

var _npc: Node3D
var _marker: Label3D
var _npc_aabb: AABB
var _hover_hand: bool = false
var _font: Font


# 作用：模块启动入口，读配置、建 NPC、载任务、订阅事件。
# 大白话：老修士和任务表准备好，开始监听玩家操作。
# 上游：Godot 生命周期调用。
# 下游：_read_config_vector3()、_create_npc()、_load_quest()、Events.subscribe()。
func _ready() -> void:
	npc_pos = _read_config_vector3("npc_pos", Vector3(4.0, 0.0, 9.0))
	table_path = String(Config.param("quest", "table_path", table_path))
	interact_range = float(Config.param("quest", "interact_range", 5.0))
	dialogue_path = String(Config.param("quest", "dialogue_path", dialogue_path))
	_font = _load_font_if_exists()
	_create_npc()
	_quest = _load_quest()
	_state = State.AVAILABLE
	_refresh_marker()
	# 对话表达式通过 Engine 单例名 QuestBridge 访问本模块（Dialogue Manager 会解析 Engine 单例）
	if Engine.has_singleton("QuestBridge"):
		Engine.unregister_singleton("QuestBridge")
	Engine.register_singleton("QuestBridge", self)
	Events.subscribe("mouse_click", _on_mouse_click, 40)
	Events.subscribe("interact", _on_interact, 40)
	Events.subscribe("rice_changed", _on_rice_changed, 45)


# 作用：模块被拆除（重载档案/换世界）时注销 QuestBridge 单例。
# 大白话：人走了，把挂在名牌上的电话撤了，别让旧模块接新电话。
# 上游：Godot 生命周期（结构重载 queue_free）。
# 下游：Engine.unregister_singleton。
func _exit_tree() -> void:
	if Engine.has_singleton("QuestBridge") and Engine.get_singleton("QuestBridge") == self:
		Engine.unregister_singleton("QuestBridge")


# 作用：查询 NPC 所在 xz 的地面高度。
# 大白话：老修士要站在山顶院子里的地上。
# 上游：_create_npc。
# 下游：Services("terrain").sample_height。
func _ground_at(x: float, z: float) -> float:
	var terrain_svc: Object = Services.get_service("terrain")
	if terrain_svc != null and terrain_svc.has_method("sample_height"):
		return float(terrain_svc.call("sample_height", x, z))
	return npc_pos.y

# 作用：把 Config 里的 Vector3/Array/Dictionary 归一化成 Vector3。
# 大白话：配置写成数组也能认出坐标。
# 上游：_ready 读 npc_pos。
# 下游：返回 Vector3 给 _create_npc。
func _read_config_vector3(key: String, fallback: Vector3) -> Vector3:
	var value: Variant = Config.param("quest", key, fallback)
	if value is Vector3:
		return value
	if value is Array:
		var arr: Array = value
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if value is Dictionary:
		var dict: Dictionary = value
		return Vector3(
			float(dict.get("x", fallback.x)),
			float(dict.get("y", fallback.y)),
			float(dict.get("z", fallback.z))
		)
	return fallback


# 作用：字体存在才载入。
# 大白话：没有字体文件就用引擎默认字。
# 上游：_ready 调一次。
# 下游：给 Name/Marker Label3D 设置 font。
func _load_font_if_exists() -> Font:
	if not ResourceLoader.exists(FONT_PATH):
		return null
	var loaded: Variant = load(FONT_PATH)
	if loaded is Font:
		return loaded
	return null


# 作用：代码创建老修士、身体、名字、任务浮标与 AABB。
# 大白话：NPC 不靠场景文件，模块自己搭出来。
# 上游：_ready。
# 下游：_refresh_marker()、射线拾取、距离判断。
func _create_npc() -> void:
	_npc = Node3D.new()
	_npc.name = "Npc"
	add_child(_npc)
	_npc.global_position = Vector3(npc_pos.x, _ground_at(npc_pos.x, npc_pos.z), npc_pos.z)

	var body := MeshInstance3D.new()
	body.name = "Body"
	var box := BoxMesh.new()
	box.size = Vector3(0.7, 1.6, 0.7)
	body.mesh = box
	body.position = Vector3(0, 0.8, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.50, 0.45)
	body.material_override = mat
	_npc.add_child(body)

	var name_label := Label3D.new()
	name_label.name = "Name"
	name_label.text = "老修士"
	name_label.font_size = 64
	name_label.pixel_size = 0.005
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.position = Vector3(0, 2.0, 0)
	name_label.modulate = Color(0.95, 0.90, 0.75)
	if _font != null:
		name_label.font = _font
	_npc.add_child(name_label)

	_marker = Label3D.new()
	_marker.name = "Marker"
	_marker.font_size = 96
	_marker.pixel_size = 0.006
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.position = Vector3(0, 2.5, 0)
	_marker.outline_size = 12
	_marker.outline_modulate = Color(0.14, 0.10, 0.09, 1.0)
	if _font != null:
		_marker.font = _font
	_marker.visible = false
	_npc.add_child(_marker)

	var half := Vector3(0.6, 1.1, 0.6)
	var center := _npc.global_position + Vector3(0, 0.9, 0)
	_npc_aabb = AABB(center - half, half * 2.0)


# 作用：读取并归一化任务表，空表/坏数据不建任务。
# 大白话：只取第一条合法任务，缺 ID 就跳过。
# 上游：_ready。
# 下游：_quest 供状态机、浮标、交互读取。
func _load_quest() -> Dictionary:
	if not FileAccess.file_exists(table_path):
		return {}
	var text := FileAccess.get_file_as_string(table_path)
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	var data: Dictionary = parsed
	var raw_quests: Variant = data.get("quests", [])
	if not (raw_quests is Array):
		return {}
	var quests: Array = raw_quests
	for raw in quests:
		if not (raw is Dictionary):
			continue
		var raw_dict: Dictionary = raw
		var id := String(raw_dict.get("ID", raw_dict.get("id", ""))).strip_edges()
		if id.is_empty():
			continue
		var title := String(raw_dict.get("TITLE", raw_dict.get("title", id)))
		if title.is_empty():
			title = id
		var desc := String(raw_dict.get("DESC", raw_dict.get("desc", "")))
		var item := String(raw_dict.get("ITEM", raw_dict.get("item", "rice")))
		if item.is_empty():
			item = "rice"
		var count := 1
		var count_raw: Variant = raw_dict.get("COUNT", raw_dict.get("count", 1))
		if count_raw is int or count_raw is float:
			count = int(count_raw)
		elif count_raw is String:
			count = int(String(count_raw))
		if count < 1:
			count = 1
		# 奖励：REWARD 支持字典（多币种/多物品）；REWARD 字符串=仅显示；REWARD_MONEY=int 旧别名并入主币种
		var reward_dict: Dictionary = {}
		var reward_text := ""
		var raw_reward: Variant = raw_dict.get("REWARD", raw_dict.get("reward", null))
		if raw_reward is Dictionary:
			var rd: Dictionary = raw_reward
			for k in rd:
				var kv: Variant = rd[k]
				if (kv is int or kv is float) and int(kv) > 0:
					reward_dict[String(k)] = int(kv)
		elif raw_reward is String:
			reward_text = String(raw_reward)
		var rm_raw: Variant = raw_dict.get("REWARD_MONEY", raw_dict.get("reward_money", 0))
		var reward_money := 0
		if rm_raw is int or rm_raw is float:
			reward_money = int(rm_raw)
		elif rm_raw is String:
			reward_money = int(String(rm_raw))
		if reward_money > 0:
			var primary := "tongbao"
			var inv0: Node = Services.get_service("inventory")
			if inv0 != null and inv0.has_method("primary_currency"):
				primary = String(inv0.call("primary_currency"))
			reward_dict[primary] = int(reward_dict.get(primary, 0)) + reward_money
		var dialogue := String(raw_dict.get("DIALOGUE", raw_dict.get("dialogue", "")))
		return {
			"id": id,
			"title": title,
			"desc": desc,
			"item": item,
			"count": count,
			"reward": reward_text,
			"reward_dict": reward_dict,
			"dialogue": dialogue
		}
	return {}


# 作用：按状态刷新任务浮标。
# 大白话：可接显示“！”，可交显示“？”，其它隐藏。
# 上游：_ready、接取、完成、进度达标。
# 下游：改 Marker 可见性/文本/颜色。
func _refresh_marker() -> void:
	if _marker == null:
		return
	if _quest.is_empty():
		_marker.visible = false
		return
	match _state:
		State.AVAILABLE:
			_marker.visible = true
			_marker.text = "！"
			_marker.modulate = Color(0.95, 0.78, 0.33)
		State.READY:
			_marker.visible = true
			_marker.text = "？"
			_marker.modulate = Color(0.55, 0.85, 0.75)
		_:
			_marker.visible = false


# 作用：处理右键点击 NPC。
# 大白话：右键点中老修士且在 5 米内就交互。
# 上游：Events 的 mouse_click（order 40）。
# 下游：_ray_hit_npc()、_player_in_range()、_interact_npc()。
func _on_mouse_click(payload: Dictionary) -> void:
	if _quest.is_empty():
		return
	if _is_ui_blocking():
		return
	if String(payload.get("button", "")) != "right":
		return
	if not _player_in_range():
		return
	var screen_pos: Vector2 = payload.get("position", Vector2.ZERO)
	if _ray_hit_npc(screen_pos):
		_interact_npc()


# 作用：处理交互事件。
# 大白话：范围内直接算瞄准老修士，不强制朝向。
# 上游：Events 的 interact（order 40）。
# 下游：_player_in_range()、_interact_npc()。
func _on_interact(_payload: Dictionary) -> void:
	if _quest.is_empty():
		return
	if _is_ui_blocking():
		return
	if _player_in_range():
		_interact_npc()


# 作用：灵米总量变化时推进任务。
# 大白话：先记住最新总量，再接任务后的增长才算进度。
# 上游：Events 的 rice_changed（order 45）。
# 下游：发 quest_progress/quest_ready，刷新 Marker。
func _on_rice_changed(payload: Dictionary) -> void:
	var total := int(payload.get("total", _last_total))
	var delta := total - _last_total
	_last_total = total
	if _quest.is_empty():
		return
	if _state != State.ACTIVE or delta <= 0:
		return
	var need := int(_quest.get("count", 1))
	_progress = mini(_progress + delta, need)
	var qid := String(_quest.get("id", ""))
	var qtitle := String(_quest.get("title", qid))
	Events.emit_event("quest_progress", {
		"id": qid,
		"title": qtitle,
		"cur": _progress,
		"count": need
	})
	if _progress >= need:
		_state = State.READY
		_refresh_marker()
		Events.emit_event("quest_ready", {"id": qid, "title": qtitle})


# 作用：任务状态机处理交互入口。
# 大白话：走近老修士点他，先开对话；对话里选"接受/交付"才真正改状态。
# 上游：_on_mouse_click()、_on_interact()。
# 下游：_try_open_dialogue()、accept()、deliver()（对话模块缺失时的兜底）。
func _interact_npc() -> void:
	if _quest.is_empty():
		return
	if _try_open_dialogue():
		return
	# 兜底：没有对话模块时保留 v0 直接交互
	var qid := String(_quest.get("id", ""))
	match _state:
		State.AVAILABLE:
			accept(qid)
		State.READY:
			deliver(qid)


# 作用：经对话服务打开本 NPC 的对话。
# 大白话：把任务 ID 对应的对话文件交给对话模块播放。
# 上游：_interact_npc()。
# 下游：Services.get_service("dialogue").open_dialogue。
# 返回：是否成功打开（false 时走兜底路径）。
func _try_open_dialogue() -> bool:
	var dlg: Node = Services.get_service("dialogue")
	if dlg == null or not dlg.has_method("open_dialogue"):
		return false
	var path := String(_quest.get("dialogue", dialogue_path))
	if path.is_empty():
		path = dialogue_path
	if path.is_empty():
		return false
	return bool(dlg.call("open_dialogue", path, ""))


# 作用：对话桥接口——查询任务状态（供 .dialogue 表达式调用）。
# 大白话：对话里问"任务现在啥状态"，回一个英文状态名。
# 上游：QuestBridge.state_of()（Dialogue Manager 表达式）。
# 下游：无。
# 返回：AVAILABLE / ACTIVE / READY / COMPLETED / NONE。
func state_of(id: String = "") -> String:
	if not _matches_quest(id) or _quest.is_empty():
		return "NONE"
	return String(State.keys()[int(_state)])


# 作用：对话桥接口——接受任务（仅 AVAILABLE 生效）。
# 大白话：对话里点了"我去看看"，就把任务接到手。
# 上游：QuestBridge.accept()（do 变更）。
# 下游：Events("quest_accepted")、_refresh_marker。
# 返回：是否接受成功。
func accept(id: String = "") -> bool:
	if not _matches_quest(id) or _quest.is_empty() or _state != State.AVAILABLE:
		return false
	var qid := String(_quest.get("id", ""))
	var qtitle := String(_quest.get("title", qid))
	_state = State.ACTIVE
	_progress = 0
	_baseline_total = _last_total
	_refresh_marker()
	Events.emit_event("quest_accepted", {
		"id": qid,
		"title": qtitle,
		"desc": String(_quest.get("desc", "")),
		"count": int(_quest.get("count", 1))
	})
	return true


# 作用：对话桥接口——交付任务（仅 READY 生效）。
# 大白话：对话里点了"交付灵米"，任务完成、奖励兑现。
# 上游：QuestBridge.deliver()（do 变更）。
# 下游：Events("quest_completed")、_refresh_marker。
# 返回：是否交付成功。
func can_deliver() -> bool:
	if _state != State.READY:
		return false
	var inv0: Node = Services.get_service("inventory")
	if inv0 == null:
		return true
	var item0 := String(_quest.get("item", "rice"))
	return int(inv0.call("count", item0)) >= need_count()


# 作用：当前任务需要的交付数量。
# 大白话：这活要几份材料。
# 上游：对话脚本、UI。下游：无。
# 返回：需求数量，无任务时为 0。
func need_count() -> int:
	if _quest.is_empty():
		return 0
	return int(_quest.get("count", 0))


func deliver(id: String = "") -> bool:
	if not _matches_quest(id) or _quest.is_empty() or _state != State.READY:
		return false
	var qid := String(_quest.get("id", ""))
	var qtitle := String(_quest.get("title", qid))
	# 交米扣账：仓库存在且支持 spend 时，数量不足直接失败（不改状态、不发事件）
	var inv: Node = Services.get_service("inventory")
	if inv != null and inv.has_method("spend"):
		var item_id := String(_quest.get("item", "rice"))
		if not bool(inv.call("spend", item_id, need_count())):
			push_warning("[quest] 交付失败：%s 不足" % item_id)
			return false
	_state = State.COMPLETED
	_refresh_marker()
	# 奖励入账：按 reward_dict 逐项发放（无仓库模块时仅播报兜底）
	var reward_dict: Dictionary = _quest.get("reward_dict", {})
	if not reward_dict.is_empty() and inv != null and inv.has_method("add"):
		for rid in reward_dict:
			inv.call("add", String(rid), int(reward_dict[rid]))
	# 显示用文本：档案没写 REWARD 字符串时，按实际奖励拼一条
	var reward_text := String(_quest.get("reward", ""))
	if reward_text.is_empty() and not reward_dict.is_empty() and inv != null:
		var parts: Array[String] = []
		for rid in reward_dict:
			parts.append("%s ×%d" % [String(inv.call("item_name", String(rid))), int(reward_dict[rid])])
		reward_text = "、".join(parts)
	Events.emit_event("quest_completed", {
		"id": qid,
		"title": qtitle,
		"reward": reward_text
	})
	return true


# 作用：桥接口的任务 ID 校验（空 ID = 认领当前任务）。
# 大白话：对话没报 ID 就默认是这个 NPC 的任务。
# 上游：state_of / accept / deliver。
# 下游：无。
func _matches_quest(id: String) -> bool:
	return id == "" or id == String(_quest.get("id", ""))


# 作用：屏幕坐标射线是否命中 NPC AABB。
# 大白话：看鼠标是不是点在老修士盒子上。
# 上游：_on_mouse_click()、_process()。
# 下游：返回 bool 给交互/悬停判断。
func _ray_hit_npc(screen_pos: Vector2) -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	var origin := camera.project_ray_origin(screen_pos)
	var normal := camera.project_ray_normal(screen_pos)
	return _npc_aabb.intersects_ray(origin, normal) != null


# 作用：玩家是否在 NPC 交互范围内。
# 大白话：5 米内才能接/交任务。
# 上游：点击、交互、悬停。
# 下游：返回 bool。
func _player_in_range() -> bool:
	var player := Services.get_service("player")
	if player == null or not (player is Node3D):
		return false
	if _npc == null:
		return false
	var player_node := player as Node3D
	return player_node.global_position.distance_to(_npc.global_position) <= interact_range


# 作用：菜单或对话是否打开。
# 大白话：菜单开着、或者正在说话，都冻结世界交互与悬停光标。
# 上游：点击、交互、_process。
# 下游：返回 bool。
func _is_ui_blocking() -> bool:
	if _is_menu_open():
		return true
	var dlg := Services.get_service("dialogue")
	if dlg == null:
		return false
	if dlg.has_method("is_open"):
		return bool(dlg.call("is_open"))
	return false


# 作用：菜单是否打开。
# 大白话：菜单开着就冻结世界输入。
# 上游：_is_ui_blocking。
# 下游：返回 bool。
func _is_menu_open() -> bool:
	var menu := Services.get_service("menu")
	if menu == null:
		return false
	if menu.has_method("is_open"):
		return bool(menu.call("is_open"))
	return false


# 作用：每帧维护 NPC 悬停手型光标。
# 大白话：只在自家设过手型时恢复箭头，避免和田地每帧抢光标。
# 上游：Godot 生命周期调用。
# 下游：Input.set_default_cursor_shape()、_ray_hit_npc()。
func _process(_delta: float) -> void:
	if _is_ui_blocking():
		if _hover_hand:
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			_hover_hand = false
		return

	var hover := false
	if not _quest.is_empty() and _player_in_range():
		var mouse_pos := get_viewport().get_mouse_position()
		hover = _ray_hit_npc(mouse_pos)

	if hover:
		if not _hover_hand:
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
			_hover_hand = true
	else:
		if _hover_hand:
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			_hover_hand = false
