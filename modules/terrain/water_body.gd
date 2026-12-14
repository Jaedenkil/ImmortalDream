extends Node3D
## 水塘（配置驱动）。
##
## 在功能链上的位置：生产者 + 消费者。
## 上游：Config 的 terrain/water 参数；Player 调用 is_in_water/notify_wader。
## 下游：水面网格、涟漪、水花；apply_skin 切换水色。
##
## 大白话：一池会起波纹的水，颜色跟皮肤走。

var _mesh_radius: float = 9.6
var _pond_center := Vector3(-18.0, 0.0, -16.0)
var _pond_radius: float = 10.0
var _water_level: float = -0.5

var _surface_mat: StandardMaterial3D = null
var _surface_mesh: MeshInstance3D = null
var _ripples: Array[Dictionary] = []
var _ripple_timer: float = 0.0

## 作用：读参数、入组、建水面。
## 大白话：水池开张。
## 上游：装配器挂载；Config 提供参数。
## 下游：_load_params、_build_surface。
func _ready() -> void:
	_load_params()
	add_to_group("water")
	_build_surface()

## 作用：从 Config 读取本模块与地形共享参数。
## 大白话：水深水浅、塘在哪，全听配置的。
## 上游：Config。
## 下游：is_in_water / _build_surface 使用。
func _load_params() -> void:
	_mesh_radius = float(Config.param("water", "mesh_radius", _mesh_radius))
	var pc: Variant = Config.param("terrain", "pond_center", _pond_center)
	if pc is Vector3:
		_pond_center = pc as Vector3
	_pond_radius = float(Config.param("terrain", "pond_radius", _pond_radius))
	_water_level = float(Config.param("terrain", "water_level", _water_level))

## 作用：创建圆柱水面及默认材质。
## 大白话：铺一层薄薄的水皮。
## 上游：_ready。下游：保存 _surface_mat 供 apply_skin 修改。
func _build_surface() -> void:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = _mesh_radius
	mesh.bottom_radius = _mesh_radius
	mesh.height = 0.04
	mesh.radial_segments = 48
	_surface_mat = StandardMaterial3D.new()
	_surface_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_surface_mat.albedo_color = Color(0.25, 0.55, 0.85, 0.55)
	_surface_mat.roughness = 0.12
	_surface_mat.metallic = 0.15
	_surface_mat.emission_enabled = true
	_surface_mat.emission = Color(0.08, 0.22, 0.38)
	_surface_mat.emission_energy_multiplier = 0.25
	_surface_mesh = MeshInstance3D.new()
	_surface_mesh.name = "WaterSurface"
	_surface_mesh.mesh = mesh
	_surface_mesh.material_override = _surface_mat
	_surface_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface_mesh)
	_surface_mesh.global_position = Vector3(_pond_center.x, _water_level, _pond_center.z)

## 作用：判断世界坐标是否位于水中。
## 大白话：问这一脚是不是踩进池塘。
## 上游：Player 每物理帧调用。
## 下游：返回 bool。
func is_in_water(world_pos: Vector3) -> bool:
	var flat_dist: float = Vector2(world_pos.x - _pond_center.x, world_pos.z - _pond_center.z).length()
	return flat_dist < _pond_radius - 0.4 and world_pos.y < _water_level + 0.25

## 作用：接收涉水者位置，按需生成水花与涟漪。
## 大白话：有人下水就溅一下，走动就一圈圈冒波。
## 上游：Player 在 move_and_slide 后调用。
## 下游：_spawn_splash、_spawn_ripple。
func notify_wader(pos: Vector3, moving: bool, just_entered: bool) -> void:
	if just_entered:
		_spawn_splash(pos)
		_spawn_ripple(pos)
		_ripple_timer = 0.35
		return
	if moving and _ripple_timer <= 0.0:
		_spawn_ripple(pos)
		_ripple_timer = 0.35

## 作用：递减涟漪计时并更新所有涟漪。
## 大白话：让波纹长大又消失。
## 上游：引擎每帧调用。
## 下游：_update_ripples。
func _process(delta: float) -> void:
	_ripple_timer = max(_ripple_timer - delta, 0.0)
	_update_ripples(delta)

## 作用：在指定位置生成一次性水花粒子。
## 大白话：噗通一下。
## 上游：notify_wader。下游：CPUParticles3D 播完 queue_free。
func _spawn_splash(pos: Vector3) -> void:
	var particles: CPUParticles3D = CPUParticles3D.new()
	particles.amount = 18
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.lifetime = 0.7
	particles.direction = Vector3.UP
	particles.spread = 55.0
	particles.initial_velocity_min = 1.6
	particles.initial_velocity_max = 3.2
	particles.gravity = Vector3(0.0, -9.8, 0.0)
	particles.scale_amount_min = 0.05
	particles.scale_amount_max = 0.12
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.1, 0.1)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.72, 0.88, 1.0, 0.85)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = mat
	particles.mesh = quad
	add_child(particles)
	particles.global_position = Vector3(pos.x, _water_level + 0.05, pos.z)
	particles.emitting = true
	particles.finished.connect(particles.queue_free)

## 作用：生成一圈涟漪网格（平铺 XZ 面）。
## 大白话：水面上画一个会变大的圈。
## 上游：notify_wader。下游：_ripples 保存节点、年龄、材质。
func _spawn_ripple(pos: Vector3) -> void:
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.92
	torus.outer_radius = 1.0
	torus.rings = 8
	torus.ring_segments = 24
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.72, 0.88, 1.0, 0.6)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "WaterRipple"
	mi.mesh = torus
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = Vector3(pos.x, _water_level + 0.03, pos.z)
	_ripples.append({"node": mi, "age": 0.0, "ttl": 1.1, "mat": mat})

## 作用：逐帧推进涟漪年龄、放大并淡出。
## 大白话：圈圈变到 1.8 倍就收工。
## 上游：_process。下游：修改 MeshInstance3D 的 scale 与材质 alpha。
func _update_ripples(delta: float) -> void:
	var i: int = _ripples.size() - 1
	while i >= 0:
		var data: Dictionary = _ripples[i]
		var node: MeshInstance3D = data.get("node", null) as MeshInstance3D
		var mat: StandardMaterial3D = data.get("mat", null) as StandardMaterial3D
		var age: float = float(data.get("age", 0.0)) + delta
		var ttl: float = max(float(data.get("ttl", 1.1)), 0.001)
		data["age"] = age
		if node == null or not is_instance_valid(node) or age >= ttl:
			if node != null and is_instance_valid(node):
				node.queue_free()
			_ripples.remove_at(i)
		else:
			var t: float = clamp(age / ttl, 0.0, 1.0)
			var s: float = lerp(1.0, 1.8, t)
			node.scale = Vector3(s, s, s)
			if mat != null:
				var c: Color = mat.albedo_color
				c.a = lerp(0.6, 0.0, t)
				mat.albedo_color = c
			_ripples[i] = data
		i -= 1

## 作用：应用皮肤（水色三件套）。
## 大白话：水换了墨水。
## 上游：skin_driver 调用。下游：只改 _surface_mat。
func apply_skin(skin: Dictionary) -> void:
	if _surface_mat == null:
		return
	_surface_mat.albedo_color = _color(skin.get("water_albedo", null), _surface_mat.albedo_color)
	_surface_mat.emission = _color(skin.get("water_emission", null), _surface_mat.emission)
	_surface_mat.emission_energy_multiplier = float(skin.get("water_emission_energy", _surface_mat.emission_energy_multiplier))

## 作用：String/Array → Color 的容错转换。
## 大白话：颜色怎么写都认，认不出用旧的。
## 上游：apply_skin。下游：无。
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
	return fallback
