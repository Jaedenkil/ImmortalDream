extends Node
## 功能链：Config 皮肤 → 环境/太阳/各模块 apply_skin/幽灵山 → 事件广播
## 上游：Config（skin_changed）、Events
## 下游：Services 里的 terrain/water/vegetation
## 大白话：世界墨水师。按 F 换肤，把颜色、雾、太阳、水面、幽灵山一次性刷成新皮肤。

## 环境节点（Main/Environment）
var _env: WorldEnvironment = null
## 场景根（Main）：用于找 Environment / Weather 装置。
var _root: Node = null
## 幽灵山网格实例
var _ghosts: Array[MeshInstance3D] = []


## 作用：抓环境/太阳节点、造幽灵山、连皮肤信号并先刷一次。
## 大白话：先把要改的对象都找齐，再把当前皮肤应用上去。
## 上游：Main 场景结构、Config
## 下游：_apply、_on_skin_changed
func _ready() -> void:
	# 本模块由装配器挂在 Main/Modules 下，Environment/Sun 在场景根（Main）上
	var root: Node = get_tree().current_scene
	if root == null:
		root = get_parent().get_parent()
	_root = root
	if _root != null:
		_env = _root.get_node_or_null("Environment") as WorldEnvironment
	_build_ghosts()
	if not Config.skin_changed.is_connected(_on_skin_changed):
		Config.skin_changed.connect(_on_skin_changed)
	# 装配器可能在模块 _ready 之前就 set_skin 了，这里补一次初始应用
	_apply(Config.skin())
	print("SkinDriver: 皮肤驱动就绪（切换入口在菜单调试组）")


## 作用：造两座 PrismMesh 幽灵山（默认隐藏）。
## 大白话：虚渊皮肤才出现的远景黑影。
## 上游：_ready
## 下游：_apply（控制 visible）
func _build_ghosts() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.10, 0.06, 0.12)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var specs: Array = [
		[Vector3(28, 18, 28), Vector3(-42, 8, -52)],
		[Vector3(20, 13, 20), Vector3(36, 6, -54)],
	]
	for spec in specs:
		var mesh: PrismMesh = PrismMesh.new()
		mesh.size = spec[0]
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "GhostMountain"
		mi.mesh = mesh
		mi.material_override = mat
		mi.position = spec[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_ghosts.append(mi)


## 作用：皮肤变化时应用并广播事件。
## 大白话：换上皮肤后喊一声“换了”。
## 上游：Config.skin_changed
## 下游：_apply、Events.emit_event
func _on_skin_changed(skin_id: String) -> void:
	_apply(Config.skin())
	Events.emit_event("skin_switched", {"skin_id": skin_id})


## 作用：把一份皮肤刷到环境/太阳/各模块/幽灵山。
## 大白话：一次把所有看得见的东西染成新皮肤。
## 上游：_ready、_on_skin_changed
## 下游：无
func _apply(skin: Dictionary) -> void:
	if skin.is_empty():
		return
	var env_dict: Dictionary = {}
	var raw_env: Variant = skin.get("env", {})
	if raw_env is Dictionary:
		env_dict = raw_env
	# --- 环境 / 天空 / 雾 ---
	if _env != null and _env.environment != null:
		var e: Environment = _env.environment
		var sky: Sky = e.sky
		if sky != null and sky.sky_material is ProceduralSkyMaterial:
			var sm: ProceduralSkyMaterial = sky.sky_material as ProceduralSkyMaterial
			sm.sky_top_color = _color(env_dict.get("sky_top", null), sm.sky_top_color)
			sm.sky_horizon_color = _color(env_dict.get("sky_horizon", null), sm.sky_horizon_color)
			sm.ground_horizon_color = _color(env_dict.get("ground_horizon", null), sm.ground_horizon_color)
		e.fog_enabled = true
		e.fog_light_color = _color(env_dict.get("fog_color", null), e.fog_light_color)
		e.fog_density = float(env_dict.get("fog_density", e.fog_density))
		e.ambient_light_energy = float(env_dict.get("ambient", e.ambient_light_energy))
	# --- 天气天体装置（非模块，直挂场景）：直接找兄弟节点驱动 ---
	if _root != null:
		var weather_node: Node = _root.get_node_or_null("Weather")
		if weather_node != null and weather_node.has_method("apply_skin"):
			weather_node.call("apply_skin", skin)
	# --- 各模块 ---
	for id in ["terrain", "water", "vegetation"]:
		var svc: Node = Services.get_service(id)
		if svc != null and svc.has_method("apply_skin"):
			svc.call("apply_skin", skin)
	# --- 幽灵山 ---
	for g in _ghosts:
		g.visible = bool(skin.get("ghosts_visible", false))
	print("皮肤：%s" % str(skin.get("label", skin.get("id", "?"))))


## 作用：把 String/Array 值转成 Color，失败用 fallback。
## 大白话：皮肤里颜色既能写 "#RRGGBB"，也能写 [r,g,b,a]，都认。
## 上游：_apply
## 下游：无（私有）
func _color(v: Variant, fallback: Color) -> Color:
	if v is String:
		if Color.html_is_valid(v as String):
			return Color.html(v as String)
		return fallback
	if v is Array:
		var arr: Array = v
		if arr.size() == 3:
			return Color(float(arr[0]), float(arr[1]), float(arr[2]))
		if arr.size() == 4:
			return Color(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
		return fallback
	if v is Color:
		return v
	return fallback
