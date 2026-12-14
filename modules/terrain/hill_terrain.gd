extends Node3D
## 丘陵地形生成器（配置驱动）。
##
## 在功能链上的位置：生产者。
## 上游：Config 的 terrain 模块参数（world 档案可覆盖 seed/amplitude 等）。
## 下游：提供 sample_height(x,z) 与 apply_skin(skin)；自身网格与三角碰撞。
##
## 大白话：按配置捏出一片带平整广场和水塘的丘陵；换皮肤只是换一层墨水色。

const TERRAIN_SHADER = preload("res://assets/shaders/terrain_tint.gdshader")

## 地形边长（米）。结构性常量，配置化留给后续。
const SIZE: float = 120.0

var _noise: FastNoiseLite = null
var _mat: ShaderMaterial = null

# ── 配置参数（_ready 时从 Config 读取，基线兜底）──
var _seed: int = 20261210
var _cells: int = 96
var _amplitude: float = 7.0
var _noise_freq: float = 0.018
var _octaves: int = 4
var _farm_center := Vector3(0.0, 0.0, 4.0)
var _farm_flat: float = 16.0
var _farm_blend: float = 22.0
var _pond_center := Vector3(-18.0, 0.0, -16.0)
var _pond_radius: float = 10.0
var _pond_depth: float = 1.5
var _water_level: float = -0.5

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
	_cells = int(Config.param("terrain", "cells", _cells))
	_amplitude = float(Config.param("terrain", "amplitude", _amplitude))
	_noise_freq = float(Config.param("terrain", "noise_freq", _noise_freq))
	_octaves = int(Config.param("terrain", "octaves", _octaves))
	_farm_center = _as_vec3(Config.param("terrain", "farm_center", _farm_center), _farm_center)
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

## 作用：按当前参数配置 FastNoiseLite。
## 大白话：把噪声旋钮拧到配置值。
## 上游：_ready。下游：sample_height 使用 _noise。
func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = _seed
	_noise.frequency = _noise_freq
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = _octaves

## 作用：采样世界坐标 (x,z) 处的地形高度。
## 大白话：问这块地皮有多高。
## 上游：地形建网格、植被放置。
## 下游：返回修正后的高度 float。
func sample_height(x: float, z: float) -> float:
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

## 作用：构建整块地形并添加三角网格碰撞。
## 大白话：把高度表铺成一张有颜色的网格。
## 上游：_ready。
## 下游：生成 MeshInstance3D、ShaderMaterial、StaticBody3D 碰撞。
func _build_terrain() -> void:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half: float = SIZE * 0.5
	var step: float = SIZE / float(_cells)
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
	mi.material_override = _mat
	add_child(mi)
	mi.create_trimesh_collision()

## 作用：铺一个地形格子（两个三角形，Godot 正面=从上方看顺时针）。
## 大白话：一次铺两片瓦，正面朝上。
## 上游：_build_terrain。
## 下游：调用 _add_vertex 写入顶点。
func _add_cell(st: SurfaceTool, x0: float, z0: float, x1: float, z1: float, h00: float, h10: float, h01: float, h11: float, slope: float) -> void:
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

## 作用：按坡度/高度决定顶点色并写入 SurfaceTool。
## 大白话：给土、泥、草上不同颜色。
## 上游：_add_cell。下游：SurfaceTool 顶点流。
func _add_vertex(st: SurfaceTool, v: Vector3, h: float, slope: float) -> void:
	var color: Color = Color(0.42, 0.62, 0.33)
	if slope > 0.55:
		color = Color(0.52, 0.48, 0.42)
	elif h < _water_level + 0.35:
		color = Color(0.30, 0.28, 0.22)
	else:
		var t: float = clamp(h / _amplitude, 0.0, 1.0)
		color = Color(0.42, 0.62, 0.33).lerp(Color(0.36, 0.55, 0.30), t)
	st.set_color(color)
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
