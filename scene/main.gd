extends Node
## 功能链：读 modules.json 清单 → 按 world 档案实例化驱动 → 挂到 Main/Modules → requires 校验 → 注册到 Services
## 上游：Config（世界档案）、res://data/config/modules.json
## 下游：各模块驱动、Services
## 大白话：装配工人，照着清单把模块一个个造出来、挂上去、登记好；菜单「重载档案」会触发重开。

const MODULES_PATH := "res://data/config/modules.json"
const DEFAULT_PROFILE := "res://data/config/world/default.json"
const CONTAINER_NAME := "Modules"

## module_id -> modules.json 条目
var _registry: Dictionary = {}
## 本装配器登记过的服务 id（重建时只注销这些，不碰 menu 等场景装置的登记）
var _mounted_ids: Array = []


## 作用：读模块清单并装配一次。
## 大白话：开工前先看图纸，然后立刻装配。
## 上游：MODULES_PATH
## 下游：assemble
func _ready() -> void:
	_registry = _read_json(MODULES_PATH)
	Services.register("assembler", self)
	assemble()


## 作用：清空旧容器 → 应用皮肤 → 按清单装配 → 二遍目标连线。
## 大白话：重开世界；先把旧的拆了，再按档案把新模块一个个挂好、登记好、连好线。
## 上游：_ready、Services（assembler.reload_default）
## 下游：_create_module、Services
func assemble() -> void:
	# 1) 清空旧容器（结构重载 = 重开世界）；只注销本装配器登记过的模块，
	#    不能 Services.clear()——那会把 menu 等场景装置的登记一起抹掉
	var old: Node = get_node_or_null(CONTAINER_NAME)
	if old != null:
		remove_child(old)
		old.queue_free()
	for old_id in _mounted_ids:
		Services.unregister(str(old_id))
	_mounted_ids.clear()
	var container: Node3D = Node3D.new()
	container.name = CONTAINER_NAME
	add_child(container)
	# 2) 应用档案的皮肤（先于模块挂载）
	var profile: Dictionary = Config.world()
	Config.set_skin(str(profile.get("skin", "tai_jie")))
	# 3) 按清单装配
	var ids: Array = profile.get("modules", [])
	var mounted: Dictionary = {}   # module_id -> Node
	for raw_id in ids:
		var id: String = str(raw_id)
		var entry: Dictionary = _registry.get(id, {})
		if entry.is_empty():
			push_warning("装配器：modules.json 里没有模块 %s" % id)
			continue
		for dep in entry.get("requires", []):
			if not mounted.has(str(dep)):
				push_warning("装配器：模块 %s 依赖 %s 未装配" % [id, str(dep)])
		var node: Node = _create_module(id, entry)
		if node == null:
			continue
		container.add_child(node)
		if entry.has("position"):
			var pos_raw: Variant = entry.get("position")
			if pos_raw is Array and (pos_raw as Array).size() >= 3:
				var pa: Array = pos_raw
				node.set("position", Vector3(float(pa[0]), float(pa[1]), float(pa[2])))
		Services.register(id, node)
		_mounted_ids.append(id)
		mounted[id] = node
	# 4) 二遍：目标连线（如相机指向玩家）
	for raw_id in ids:
		var id: String = str(raw_id)
		var entry: Dictionary = _registry.get(id, {})
		var target_id: String = str(entry.get("target", ""))
		if target_id == "":
			continue
		if not mounted.has(id) or not mounted.has(target_id):
			continue
		var node: Node = mounted[id]
		# Camera3D 特判：只有相机才认 target_path，避免对普通 Node 误 set 报错
		if node is Camera3D:
			(node as Camera3D).set("target_path", NodePath("../" + (mounted[target_id] as Node).name))
	print("装配器：已装配 %d 个模块（档案 %s）" % [mounted.size(), str(profile.get("id", "?"))])


## 作用：按条目实例化一个模块节点（scene 优先，否则 driver + node_type）。
## 大白话：有现成场景就用场景，没有就自己造节点挂脚本。
## 上游：assemble
## 下游：container.add_child、Services.register
func _create_module(id: String, entry: Dictionary) -> Node:
	var scene_path: String = str(entry.get("scene", ""))
	if scene_path != "":
		var ps: PackedScene = load(scene_path)
		if ps != null:
			return ps.instantiate()
		push_warning("装配器：场景加载失败 %s" % scene_path)
		return null
	var driver: String = str(entry.get("driver", ""))
	if driver == "":
		push_warning("装配器：模块 %s 既无 scene 也无 driver" % id)
		return null
	var script: Script = load(driver)
	if script == null:
		push_warning("装配器：脚本加载失败 %s" % driver)
		return null
	var node: Node = null
	match str(entry.get("node_type", "Node3D")):
		"CharacterBody3D":
			node = CharacterBody3D.new()
		"Camera3D":
			node = Camera3D.new()
		"Node":
			node = Node.new()
		_:
			node = Node3D.new()
	node.set_script(script)
	node.name = str(entry.get("name", id))
	return node


## 作用：重载默认档案并重构世界（供菜单等服务拉取调用）。
## 大白话：菜单点「重载档案」，世界按档案重新装配。
## 上游：Services 拉取（menu_controller）。下游：Config.load_profile、assemble。
func reload_default() -> void:
	if Config.load_profile(DEFAULT_PROFILE):
		assemble()


## 作用：读一份 JSON 为 Dictionary。
## 大白话：读文件 + 解析，坏了就报错返回空表。
## 上游：MODULES_PATH
## 下游：_ready
func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("装配器：找不到 %s" % path)
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if data is Dictionary:
		return data as Dictionary
	push_error("装配器：%s 不是合法 JSON" % path)
	return {}
