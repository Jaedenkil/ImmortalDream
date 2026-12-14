extends Node3D
## 山岳地形生成器（配置驱动）。
##
## 在功能链上的位置：生产者。
## 上游：Config 的 terrain 模块参数（world 档案可覆盖 seed/world_size 等）。
## 下游：提供 sample_height(x,z) 与 apply_skin(skin)；自身网格与三角碰撞。
##
## 大白话：按配置捏出一座高原台地、圈几座尖峰，再挖一个水塘；换皮肤只换一层墨水色。

const TERRAIN_SHADER = preload("res://assets/shaders/terrain_pixel.gdshader")
const TEX_GRASS = preload("res://assets/textures/terrain/terrain_grass.png")
const TEX_ROCK = preload("res://assets/textures/terrain/terrain_rock.png")
const TEX_SNOW = preload("res://assets/textures/terrain/terrain_snow.png")
const TEX_DIRT = preload("res://assets/textures/terrain/terrain_dirt.png")

# ── 配置参数（_ready 时从 Config 读取，基线兜底）──
var _seed: int = 20261210
var _world_size: float = 900.0
var _cells: int = 192
var _plateau_height: float = 72.0
var _profile: Array = [
	[0.0, 72.0],
	[80.0, 72.0],
	[170.0, 40.0],
	[300.0, 14.0],
	[450.0, 0.0],
]
var _peaks: Array = [
	{"angle": 20.0, "radius": 240.0, "height": 70.0, "width": 130.0},
	{"angle": 110.0, "radius": 255.0, "height": 60.0, "width": 120.0},
	{"angle": 200.0, "radius": 230.0, "height": 78.0, "width": 140.0},
	{"angle": 300.0, "radius": 250.0, "height": 64.0, "width": 125.0},
]
var _peak_amplitude: float = 34.0
var _peak_freq: float = 0.0068
var _peak_octaves: int = 4
var _detail_amplitude: float = 1.2
var _detail_freq: float = 0.035
var _farm_flat: float = 18.0
var _farm_blend: float = 34.0
var _pond_center := Vector3(-30.0, 0.0, -26.0)
var _pond_radius: float = 7.0
var _pond_depth: float = 1.6
var _water_level: float = 71.5

var _ridge_noise: FastNoiseLite = null
var _detail_noise: FastNoiseLite = null
var _mat: ShaderMaterial = null

## 作用：读参数 → 建噪声 → 建网格与碰撞。
## 大白话：开工造山。
## 上游：装配器挂载；Config 提供参数。
## 下游：_load_params、_setup_noise、_build_terrain。
func _ready() -> void:
	_load_params()
	_setup_noise()
	_build_terrain()

## 作用：从 Config 读取本模块参数（基线兜底）。
## 大白话：把配置旋钮拧到档案里的值。
## 上游：Config（基线+档案合并结果）。
## 下游：sample_height / _build_terrain 使用这些成员。
func _load_params() -> void:
	_seed = int(Config.param("terrain", "seed", _seed))
	_world_size = float(Config.param("terrain", "world_size", _world_size))
	_cells = int(Config.param("terrain", "cells", _cells))
	_plateau_height = float(Config.param("terrain", "plateau_height", _plateau_height))
	var raw_profile: Variant = Config.param("terrain", "profile", _profile)
	if raw_profile is Array and (raw_profile as Array).size() > 0:
		_profile = raw_profile as Array
	var raw_peaks: Variant = Config.param("terrain", "peaks", _peaks)
	if raw_peaks is Array and (raw_peaks as Array).size() > 0:
		_peaks = raw_peaks as Array
	_peak_amplitude = float(Config.param("terrain", "peak_amplitude", _peak_amplitude))
	_peak_freq = float(Config.param("terrain", "peak_freq", _peak_freq))
	_peak_octaves = int(Config.param("terrain", "peak_octaves", _peak_octaves))
	_detail_amplitude = float(Config.param("terrain", "detail_amplitude", _detail_amplitude))
	_detail_freq = float(Config.param("terrain", "detail_freq", _detail_freq))
	_farm_flat = float(Config.param("terrain", "farm_flat_radius", _farm_flat))
	_farm_blend = float(Config.param("terrain", "farm_blend_radius", _farm_blend))
	_pond_center = _as_vec3(Config.param("terrain", "pond_center", _pond_center), _pond_center)
	_pond_radius = float(Config.param("terrain", "pond_radius", _pond_radius))
	_pond_depth = float(Config.param("terrain", "pond_depth", _pond_depth))
	_water_level = float(Config.param("terrain", "water_level", _water_level))

## 作用：把 Variant 安全转成 Vector3。
## 大白话：是坐标就用，不是就用兜底。
## 上游：_load_params。下游：无。
func _as_vec3(v: Variant, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v as Vector3
	return fallback

## 作用：按当前参数配置两条 FastNoiseLite（山脊噪声 + 细节噪声）。
## 大白话：把噪声旋钮拧到配置值，一条捏山脊，一条撒碎粒。
## 上游：_ready。下游：sample_height 使用 _ridge_noise / _detail_noise。
func _setup_noise() -> void:
	_ridge_noise = FastNoiseLite.new()
	_ridge_noise.seed = _seed
	_ridge_noise.frequency = _peak_freq
	_ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge_noise.fractal_octaves = _peak_octaves
	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = _seed + 1
	_detail_noise.frequency = _detail_freq
	_detail_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_detail_noise.fractal_octaves = 2

## 作用：把 profile 的第 index 项转成 Vector2(半径, 高度)。
## 大白话：把配置里那行数字读成一对数。
## 上游：_profile_at。下游：无。
func _profile_point(index: int) -> Vector2:
	if index < 0 or index >= _profile.size():
		return Vector2.ZERO
	var item: Variant = _profile[index]
	if item is Vector2:
		return item as Vector2
	if item is Array:
		var arr: Array = item
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	if item is Dictionary:
		var dict: Dictionary = item
		return Vector2(float(dict.get("radius", 0.0)), float(dict.get("height", 0.0)))
	return Vector2.ZERO

## 作用：按离中心距离查剖面高度（分段线性插值）。
## 大白话：画一张「越远越矮」的高度表并查表。
## 上游：sample_height。
## 下游：返回剖面高度 float。
func _profile_at(dist: float) -> float:
	if _profile.is_empty():
		return _plateau_height
	var first_point: Vector2 = _profile_point(0)
	if dist <= first_point.x:
		return first_point.y
	var last_index: int = _profile.size() - 1
	var last_point: Vector2 = _profile_point(last_index)
	if dist >= last_point.x:
		return last_point.y
	for i in range(_profile.size() - 1):
		var pa: Vector2 = _profile_point(i)
		var pb: Vector2 = _profile_point(i + 1)
		if dist >= pa.x and dist <= pb.x:
			var span: float = pb.x - pa.x
			if span <= 0.0:
				return pb.y
			var ratio: float = (dist - pa.x) / span
			return lerp(pa.y, pb.y, ratio)
	return last_point.y

## 作用：采样世界坐标 (x,z) 处的地形高度。
## 大白话：问这块地皮有多高（台地 + 尖峰 + 山脊 + 碎粒 - 水塘）。
## 上游：地形建网格、植被放置。
## 下游：返回修正后的高度 float。
func sample_height(x: float, z: float) -> float:
	if _ridge_noise == null or _detail_noise == null:
		_setup_noise()
	var dist: float = sqrt(x * x + z * z)
	var height: float = _profile_at(dist)
	for peak in _peaks:
		if not (peak is Dictionary):
			continue
		var peak_dict: Dictionary = peak
		var peak_width: float = float(peak_dict.get("width", 0.0))
		if peak_width <= 0.0:
			continue
		var angle_rad: float = deg_to_rad(float(peak_dict.get("angle", 0.0)))
		var peak_radius: float = float(peak_dict.get("radius", 0.0))
		var peak_x: float = cos(angle_rad) * peak_radius
		var peak_z: float = sin(angle_rad) * peak_radius
		var peak_height: float = float(peak_dict.get("height", 0.0))
		var peak_dist: float = sqrt((x - peak_x) * (x - peak_x) + (z - peak_z) * (z - peak_z))
		if peak_dist < peak_width:
			var peak_t: float = 1.0 - peak_dist / peak_width
			height += peak_height * peak_t * peak_t * peak_t
	var ridge_ramp: float = clamp((dist - _farm_blend) / 120.0, 0.0, 1.0)
	height += _ridge_noise.get_noise_2d(x, z) * _peak_amplitude * ridge_ramp
	var detail_ramp: float = clamp((dist - _farm_blend) / 40.0, 0.0, 1.0)
	height += _detail_noise.get_noise_2d(x, z) * _detail_amplitude * detail_ramp
	var pond_dx: float = x - _pond_center.x
	var pond_dz: float = z - _pond_center.z
	var pond_dist: float = sqrt(pond_dx * pond_dx + pond_dz * pond_dz)
	if _pond_radius > 0.0 and pond_dist < _pond_radius:
		var pond_k: float = 1.0 - pond_dist / _pond_radius
		height -= _pond_depth * pond_k * pond_k * (3.0 - 2.0 * pond_k)
	return height

## 作用：构建整块地形并添加三角网格碰撞。
## 大白话：把高度表铺成一张有颜色的网格。
## 上游：_ready。
## 下游：生成 MeshInstance3D、ShaderMaterial、StaticBody3D 碰撞。
func _build_terrain() -> void:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half: float = _world_size * 0.5
	var step: float = _world_size / float(max(_cells, 1))
	for ix in range(_cells):
		var x0: float = -half + float(ix) * step
		var x1: float = x0 + step
		for iz in range(_cells):
			var z0: float = -half + float(iz) * step
			var z1: float = z0 + step
			var h00: float = sample_height(x0, z0)
			var h10: float = sample_height(x1, z0)
			var h01: float = sample_height(x0, z1)
			var h11: float = sample_height(x1, z1)
			var slope: float = max(abs(h10 - h00) / step, abs(h01 - h00) / step)
			_add_cell(st, x0, z0, x1, z1, h00, h10, h01, h11, slope)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = mesh
	_mat = ShaderMaterial.new()
	_mat.shader = TERRAIN_SHADER
	_mat.set_shader_parameter("world_tint", Vector3(1.0, 1.0, 1.0))
	_mat.set_shader_parameter("tex_grass", TEX_GRASS)
	_mat.set_shader_parameter("tex_rock", TEX_ROCK)
	_mat.set_shader_parameter("tex_snow", TEX_SNOW)
	_mat.set_shader_parameter("tex_dirt", TEX_DIRT)
	_mat.set_shader_parameter("snow_start", _plateau_height + 52.0)
	_mat.set_shader_parameter("dirt_top", _water_level + 2.5)
	mi.material_override = _mat
	add_child(mi)
	mi.create_trimesh_collision()

## 作用：铺一个地形格子（两个三角形，Godot 正面=从上方看顺时针）。
## 大白话：一次铺两片瓦，正面朝上。
## 上游：_build_terrain。
## 下游：调用 _add_vertex 写入顶点。
func _add_cell(st: SurfaceTool, x0: float, z0: float, x1: float, z1: float,
		h00: float, h10: float, h01: float, h11: float, slope: float) -> void:
	var v00 := Vector3(x0, h00, z0)
	var v10 := Vector3(x1, h10, z0)
	var v01 := Vector3(x0, h01, z1)
	var v11 := Vector3(x1, h11, z1)
	_add_vertex(st, v00, h00, slope)
	_add_vertex(st, v10, h10, slope)
	_add_vertex(st, v01, h01, slope)
	_add_vertex(st, v10, h10, slope)
	_add_vertex(st, v11, h11, slope)
	_add_vertex(st, v01, h01, slope)

## 作用：按高度/坡度决定顶点色并写入 SurfaceTool。
## 大白话：雪顶、岩石、湿泥、草皮各上一种颜色。
## 上游：_add_cell。下游：SurfaceTool 顶点流。
func _add_vertex(st: SurfaceTool, v: Vector3, _height: float, slope: float) -> void:
	# 顶点色不再负责选材质（交给着色器按坡度/高度选），只做极轻的确定性明暗起伏
	var hash_phase: float = v.x * 12.9898 + v.z * 78.233 + v.y * 37.719
	var hash_unit: float = fposmod(sin(hash_phase) * 43758.5453, 1.0)
	var gray: float = 0.90 + hash_unit * 0.10
	if slope > 0.55:
		gray -= 0.06
	gray = clampf(gray, 0.0, 1.0)
	st.set_color(Color(gray, gray, gray))
	st.add_vertex(v)


## 作用：应用皮肤（地形色调）。
## 大白话：换墨水。
## 上游：skin_driver 调用。下游：只改 shader 的 world_tint 参数。
func apply_skin(skin: Dictionary) -> void:
	var tint := Color(1.0, 1.0, 1.0)
	var raw: Variant = skin.get("terrain_tint", null)
	if raw is Array and (raw as Array).size() >= 3:
		var arr: Array = raw
		tint = Color(float(arr[0]), float(arr[1]), float(arr[2]))
	set_world_tint(tint)

## 作用：直接设置地形世界色调。
## 大白话：给地形换一层色。
## 上游：apply_skin。下游：改 shader 参数。
func set_world_tint(tint: Color) -> void:
	if _mat != null:
		_mat.set_shader_parameter("world_tint", Vector3(tint.r, tint.g, tint.b))
