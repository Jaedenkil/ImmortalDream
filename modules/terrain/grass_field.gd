extends Node3D
## 草地与树木散布器（配置驱动）。
##
## 在功能链上的位置：消费者 + 生产者。
## 上游：Config 的 vegetation/terrain 参数；Player 位置（经 Services 懒解析）。
## 下游：MultiMeshInstance3D 草、Node3D 树；apply_skin 切换草树色调。
##
## 大白话：往丘陵上撒草、种树，草量听配置，换皮肤草树一起换墨水。

const GRASS_SHADER = preload("res://assets/shaders/grass_sway.gdshader")

## 草木横向散布半径（米）。地形是 900 米，但植被只铺在家附近。
var _spread_radius: float = 140.0

# ── 配置参数 ──
var _count: int = 6000
var _blade_height: float = 0.55
var _tree_count: int = 10
var _amplitude: float = 7.0
var _noise_freq: float = 0.018
var _octaves: int = 4
var _seed: int = 20261210
var _farm_center := Vector3(0.0, 0.0, 4.0)
var _farm_flat: float = 16.0
var _farm_blend: float = 22.0
var _pond_center := Vector3(-18.0, 0.0, -16.0)
var _pond_radius: float = 10.0
var _pond_depth: float = 1.5
var _water_level: float = -0.5

var _noise: FastNoiseLite = null
var _mat: ShaderMaterial = null
var _trees: Array[Node3D] = []
var _player: Node3D = null
## 地形服务（拉模式懒解析；服务缺失时退回本地同构采样兜底）。
var _terrain: Node = null

## 作用：读参数、建噪声、撒草种树。
## 大白话：开始种草栽树。
## 上游：装配器挂载；Config 提供参数。
## 下游：_load_params、_setup_noise、_build_grass、_build_trees。
func _ready() -> void:
	_load_params()
	_setup_noise()
	_build_grass()
	_build_trees()

## 作用：从 Config 读取植被与地形共享参数。
## 大白话：草多草少、地形什么形状，全听配置的。
## 上游：Config。
## 下游：_sample_height 与建造流程使用。
func _load_params() -> void:
	_count = int(Config.param("vegetation", "count", _count))
	_blade_height = float(Config.param("vegetation", "blade_height", _blade_height))
	_tree_count = int(Config.param("vegetation", "tree_count", _tree_count))
	_seed = int(Config.param("terrain", "seed", _seed))
	_amplitude = float(Config.param("terrain", "amplitude", _amplitude))
	_noise_freq = float(Config.param("terrain", "noise_freq", _noise_freq))
	_octaves = int(Config.param("terrain", "octaves", _octaves))
	var fc: Variant = Config.param("terrain", "farm_center", _farm_center)
	if fc is Vector3:
		_farm_center = fc as Vector3
	_farm_flat = float(Config.param("terrain", "farm_flat_radius", _farm_flat))
	_farm_blend = float(Config.param("terrain", "farm_blend_radius", _farm_blend))
	var pc: Variant = Config.param("terrain", "pond_center", _pond_center)
	if pc is Vector3:
		_pond_center = pc as Vector3
	_pond_radius = float(Config.param("terrain", "pond_radius", _pond_radius))
	_pond_depth = float(Config.param("terrain", "pond_depth", _pond_depth))
	_water_level = float(Config.param("terrain", "water_level", _water_level))
	_spread_radius = maxf(float(Config.param("vegetation", "spread_radius", _spread_radius)), 8.0)

## 作用：配置与地形一致的噪声。
## 大白话：噪声旋钮和地形对齐。
## 上游：_ready。下游：_sample_height。
func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = _seed
	_noise.frequency = _noise_freq
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = _octaves

## 作用：采样与地形相同的高度。
## 大白话：问地皮多高，好把草根放准。
## 上游：_build_grass、_build_trees、_slope_at。
## 下游：返回修正后的高度 float。
func _sample_height(x: float, z: float) -> float:
	# 拉模式：优先用地形服务的采样（单一来源，避免两份算法漂移）
	if _terrain == null or not is_instance_valid(_terrain):
		_terrain = Services.get_service("terrain")
	if _terrain != null and _terrain.has_method("sample_height"):
		return float(_terrain.call("sample_height", x, z))
	if _noise == null:
		_setup_noise()
	var h: float = _noise.get_noise_2d(x, z) * _amplitude
	var farm_dist: float = Vector2(x - _farm_center.x, z - _farm_center.z).length()
	var farm_factor: float = smoothstep(_farm_flat, _farm_blend, farm_dist)
	h *= farm_factor
	var pond_dist: float = Vector2(x - _pond_center.x, z - _pond_center.z).length()
	if pond_dist < _pond_radius:
		var pond_factor: float = 1.0 - clamp(pond_dist / _pond_radius, 0.0, 1.0)
		h = lerp(h, -_pond_depth, pond_factor)
	return h

## 作用：估算 (x,z) 处坡度。
## 大白话：看这块地陡不陡。
## 上游：_build_grass 放置条件。下游：返回最大方向高度梯度。
func _slope_at(x: float, z: float) -> float:
	var d: float = 0.5
	var dx: float = (_sample_height(x + d, z) - _sample_height(x - d, z)) / (2.0 * d)
	var dz: float = (_sample_height(x, z + d) - _sample_height(x, z - d)) / (2.0 * d)
	return max(abs(dx), abs(dz))

## 作用：创建 MultiMesh 草并随机放置。
## 大白话：一口气插满配置数量的草。
## 上游：_ready。下游：MultiMeshInstance3D、ShaderMaterial。
func _build_grass() -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.06, _blade_height, 0.06)
	# 必须先赋 mesh 再设 instance_count，否则渲染器每帧报 multimesh->mesh.is_null()
	mm.mesh = box
	mm.instance_count = _count
	_mat = ShaderMaterial.new()
	_mat.shader = GRASS_SHADER
	_mat.set_shader_parameter("player_pos", Vector3(0.0, -100.0, 0.0))
	_mat.set_shader_parameter("bend_radius", 1.6)
	_mat.set_shader_parameter("bend_strength", 1.2)
	_mat.set_shader_parameter("blade_height", _blade_height)
	_mat.set_shader_parameter("world_tint", Vector3(1.0, 1.0, 1.0))
	var mi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mi.name = "GrassMultiMesh"
	mi.multimesh = mm
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _seed + 17
	var placed: int = 0
	var attempts: int = 0
	var max_attempts: int = _count * 20
	var half: float = _spread_radius
	while placed < _count and attempts < max_attempts:
		attempts += 1
		var x: float = rng.randf_range(-half, half)
		var z: float = rng.randf_range(-half, half)
		var h: float = _sample_height(x, z)
		if h <= _water_level + 0.25:
			continue
		var farm_dist: float = Vector2(x - _farm_center.x, z - _farm_center.z).length()
		if farm_dist <= _farm_flat + 0.5:
			continue
		if _slope_at(x, z) > 0.55:
			continue
		var s: float = rng.randf_range(0.8, 1.15)
		var yaw: float = rng.randf_range(0.0, TAU)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s))
		var origin: Vector3 = Vector3(x, h + _blade_height * 0.5 * s, z)
		mm.set_instance_transform(placed, Transform3D(basis, origin))
		var c: Color = Color(0.18, 0.38, 0.16).lerp(Color(0.55, 0.62, 0.24), rng.randf())
		mm.set_instance_color(placed, c)
		placed += 1
	mm.visible_instance_count = placed
	if placed < _count:
		push_warning("GrassField: 实际放置草叶 %d / %d" % [placed, _count])

## 作用：创建若干树木，满足间距与避让条件。
## 大白话：在坡上稀疏栽树。
## 上游：_ready。下游：_trees 保存 Node3D。
func _build_trees() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _seed + 29
	var half: float = _spread_radius
	var placed: int = 0
	var attempts: int = 0
	var max_attempts: int = _tree_count * 200
	while placed < _tree_count and attempts < max_attempts:
		attempts += 1
		var x: float = rng.randf_range(-half, half)
		var z: float = rng.randf_range(-half, half)
		var h: float = _sample_height(x, z)
		if h <= _water_level + 0.3:
			continue
		if Vector2(x - _farm_center.x, z - _farm_center.z).length() <= _farm_blend:
			continue
		if Vector2(x - _pond_center.x, z - _pond_center.z).length() <= _pond_radius + 3.0:
			continue
		var too_close: bool = false
		for tree in _trees:
			if tree == null or not is_instance_valid(tree):
				continue
			if Vector2(tree.position.x - x, tree.position.z - z).length() <= 8.0:
				too_close = true
				break
		if too_close:
			continue
		var tree: Node3D = Node3D.new()
		tree.name = "Tree_%d" % placed
		tree.position = Vector3(x, h, z)
		var trunk_mesh: CylinderMesh = CylinderMesh.new()
		trunk_mesh.top_radius = 0.18
		trunk_mesh.bottom_radius = 0.26
		trunk_mesh.height = 2.4
		trunk_mesh.radial_segments = 12
		var trunk_mat: StandardMaterial3D = StandardMaterial3D.new()
		trunk_mat.albedo_color = Color(0.35, 0.24, 0.16)
		var trunk: MeshInstance3D = MeshInstance3D.new()
		trunk.name = "Trunk"
		trunk.mesh = trunk_mesh
		trunk.material_override = trunk_mat
		trunk.position = Vector3(0.0, 1.2, 0.0)
		tree.add_child(trunk)
		var canopy_mesh: SphereMesh = SphereMesh.new()
		canopy_mesh.radius = 1.3
		canopy_mesh.height = 2.2
		var canopy_mat: StandardMaterial3D = StandardMaterial3D.new()
		canopy_mat.albedo_color = Color(0.22, 0.45, 0.25)
		var canopy: MeshInstance3D = MeshInstance3D.new()
		canopy.name = "Canopy"
		canopy.mesh = canopy_mesh
		canopy.material_override = canopy_mat
		canopy.position = Vector3(0.0, 3.0, 0.0)
		tree.add_child(canopy)
		# 树干碰撞：玩家与相机都不穿树（树冠不设碰撞，允许枝叶掠过）
		var hull := StaticBody3D.new()
		hull.name = "Hull"
		var hull_shape := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.3
		cyl.height = 2.4
		hull_shape.shape = cyl
		hull_shape.position = Vector3(0.0, 1.2, 0.0)
		hull.add_child(hull_shape)
		tree.add_child(hull)
		add_child(tree)
		_trees.append(tree)
		placed += 1
	if placed < _tree_count:
		push_warning("GrassField: 实际放置树木 %d / %d" % [placed, _tree_count])

## 作用：每帧写入玩家位置并让树轻摆。
## 大白话：人过草低头，树在风里晃。
## 上游：引擎每帧。下游：ShaderMaterial 参数、树 rotation.z。
func _process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_player = Services.get_service("player") as Node3D
	var t: float = Time.get_ticks_msec() * 0.001
	if _mat != null:
		if _player != null and is_instance_valid(_player):
			_mat.set_shader_parameter("player_pos", _player.global_position)
		else:
			_mat.set_shader_parameter("player_pos", Vector3(0.0, -100.0, 0.0))
	for i in range(_trees.size()):
		var tree: Node3D = _trees[i]
		if tree == null or not is_instance_valid(tree):
			continue
		tree.rotation.z = deg_to_rad(1.5) * sin(t * 1.3 + float(i) * 0.7)

## 作用：应用皮肤（草与树色调）。
## 大白话：草和树一起换墨水。
## 上游：skin_driver 调用。下游：改 shader 参数与树材质 albedo。
func apply_skin(skin: Dictionary) -> void:
	var grass_tint := Color(1.0, 1.0, 1.0)
	var tree_tint := Color(1.0, 1.0, 1.0)
	var gt: Variant = skin.get("grass_tint", null)
	if gt is Array and (gt as Array).size() >= 3:
		var ga: Array = gt
		grass_tint = Color(float(ga[0]), float(ga[1]), float(ga[2]))
	var tt: Variant = skin.get("tree_tint", null)
	if tt is Array and (tt as Array).size() >= 3:
		var ta: Array = tt
		tree_tint = Color(float(ta[0]), float(ta[1]), float(ta[2]))
	if _mat != null:
		_mat.set_shader_parameter("world_tint", Vector3(grass_tint.r, grass_tint.g, grass_tint.b))
	for tree in _trees:
		var canopy := tree.get_node_or_null("Canopy") as MeshInstance3D
		var trunk := tree.get_node_or_null("Trunk") as MeshInstance3D
		if canopy != null and canopy.material_override is StandardMaterial3D:
			var canopy_mat := canopy.material_override as StandardMaterial3D
			canopy_mat.albedo_color = Color(0.22, 0.45, 0.25) * tree_tint
		if trunk != null and trunk.material_override is StandardMaterial3D:
			var trunk_mat := trunk.material_override as StandardMaterial3D
			trunk_mat.albedo_color = Color(0.35, 0.24, 0.16) * tree_tint
