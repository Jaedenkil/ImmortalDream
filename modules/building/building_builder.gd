extends Node3D

# ============================================================
# 文件：modules/building/building_builder.gd
# 功能链：buildings.json（entries） → 逐栋生成 Node3D 建筑（Body/Roof/Name）+ 元数据
# 上游：Config（buildings.table 路径）、文件系统（JSON、字体资源）
# 下游：Main/Modules 下的建筑节点树；未来的进楼相机读 set_meta
# 大白话：把 JSON 表里的每栋房子，按尺寸位置颜色一栋栋摆出来，还给每栋记下进门相机的位置。
# ============================================================

const DEFAULT_FONT_PATH: String = "res://assets/fonts/ark-pixel-12px-proportional-zh_hans.ttf"

const DEFAULT_SIZE: Vector3 = Vector3(4.0, 3.0, 4.0)
const DEFAULT_BODY_COLOR: Color = Color(0.68, 0.68, 0.68, 1.0)
const DEFAULT_ROOF_COLOR: Color = Color(0.32, 0.32, 0.32, 1.0)
const DEFAULT_NAME_COLOR: Color = Color(1.0, 1.0, 1.0, 1.0)
const DEFAULT_NAME_TEXT: String = "未命名建筑"

## 地面高度兜底（地形服务不可用时用建筑自身的 POS.y）
var _fallback_ground_y: float = 0.0

# ------------------------------------------------------------
# 作用：读取建筑表 JSON 并逐条生成建筑
# 大白话：开张第一件事——把蓝图摊开，一栋栋盖
# 上游：Config（buildings.table）、buildings.json
# 下游：_build_one
# ------------------------------------------------------------
func _ready() -> void:
	var path: String = str(Config.param("buildings", "table", "res://data/config/buildings.json"))
	var entries: Array = _load_entries(path)
	for entry in entries:
		if not (entry is Dictionary):
			push_warning("[BuildingBuilder] 建筑条目不是字典，跳过：%s" % str(entry))
			continue
		_build_one(entry)

# ------------------------------------------------------------
# 作用：读取 JSON 文件并取出 entries 数组
# 大白话：把蓝图读进来，读坏了就返回空表
# 上游：文件系统
# 下游：_ready 循环
# ------------------------------------------------------------
func _load_entries(path: String) -> Array:
	if not FileAccess.file_exists(path):
		push_warning("[BuildingBuilder] 建筑表不存在：%s" % path)
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("[BuildingBuilder] 建筑表打不开：%s" % path)
		return []
	var text: String = file.get_as_text()
	file.close()
	var data = JSON.parse_string(text)
	if data == null or not (data is Dictionary):
		push_warning("[BuildingBuilder] 建筑表 JSON 解析失败：%s" % path)
		return []
	var arr = data.get("entries", [])
	if not (arr is Array):
		push_warning("[BuildingBuilder] 建筑表 entries 不是数组：%s" % path)
		return []
	return arr

# ------------------------------------------------------------
# 作用：生成单栋建筑（Body / Roof / Name）并写入元数据
# 大白话：一根柱子一堵墙地搭，坏字段就用默认值顶上
# 上游：_ready 传入的 entry 字典
# 下游：节点树与 set_meta（building_id / building_half_size / inner_cam_pos / inner_cam_look）
# ------------------------------------------------------------
func _build_one(entry: Dictionary) -> void:
	var id: String = str(entry.get("ID", "building"))
	if id.strip_edges().is_empty():
		id = "building"

	var size: Vector3 = _to_vec3(entry.get("SIZE", null), DEFAULT_SIZE)
	var pos: Vector3 = _to_vec3(entry.get("POS", null), Vector3.ZERO)
	var rot_y: float = _to_float(entry.get("ROT_Y", 0.0), 0.0)
	var body_color: Color = _to_color(entry.get("BODY_COLOR", null), DEFAULT_BODY_COLOR)
	var roof_color: Color = _to_color(entry.get("ROOF_COLOR", null), DEFAULT_ROOF_COLOR)
	var name_color: Color = _to_color(entry.get("NAME_COLOR", null), DEFAULT_NAME_COLOR)
	var label_text: String = str(entry.get("NAME", DEFAULT_NAME_TEXT))
	if label_text.strip_edges().is_empty():
		label_text = DEFAULT_NAME_TEXT

	var root := Node3D.new()
	root.name = "Building_" + id
	_fallback_ground_y = pos.y
	root.position = Vector3(pos.x, _ground_at(pos.x, pos.z) + size.y * 0.5, pos.z)
	root.rotation_degrees = Vector3(0.0, rot_y, 0.0)
	add_child(root)

	# 主体
	var body := MeshInstance3D.new()
	body.name = "Body"
	var body_mesh := BoxMesh.new()
	body_mesh.size = size
	body.mesh = body_mesh
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = body_color
	body.material_override = body_mat
	root.add_child(body)

	# 屋顶
	var roof_h: float = size.y * 0.28
	var roof := MeshInstance3D.new()
	roof.name = "Roof"
	var roof_mesh := PrismMesh.new()
	roof_mesh.size = Vector3(size.x * 1.12, roof_h, size.z * 1.12)
	roof.mesh = roof_mesh
	roof.position = Vector3(0.0, size.y * 0.5 + roof_h * 0.5, 0.0)
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = roof_color
	roof.material_override = roof_mat
	root.add_child(roof)

	# 碰撞体：主体方盒 + 屋顶外接盒（相机球形扫掠与玩家行走都依赖它，缺了必穿模）
	var hull := StaticBody3D.new()
	hull.name = "Hull"
	var body_shape := CollisionShape3D.new()
	var body_box := BoxShape3D.new()
	body_box.size = size
	body_shape.shape = body_box
	hull.add_child(body_shape)
	var roof_shape := CollisionShape3D.new()
	var roof_box := BoxShape3D.new()
	roof_box.size = Vector3(size.x * 1.12, roof_h, size.z * 1.12)
	roof_shape.shape = roof_box
	roof_shape.position = Vector3(0.0, size.y * 0.5 + roof_h * 0.5, 0.0)
	hull.add_child(roof_shape)
	root.add_child(hull)

	# 名牌
	var label := Label3D.new()
	label.name = "Name"
	label.text = label_text
	label.modulate = name_color
	label.font_size = 64
	label.pixel_size = 0.005
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.position = Vector3(0.0, size.y * 0.12, size.z * 0.5 + 0.03)
	if ResourceLoader.exists(DEFAULT_FONT_PATH):
		label.font = load(DEFAULT_FONT_PATH)
	else:
		push_warning("[BuildingBuilder] 字体不存在：%s" % DEFAULT_FONT_PATH)
	root.add_child(label)

	# 元数据（供进楼相机等读取）
	root.set_meta("building_id", id)
	root.set_meta("building_half_size", size * 0.5)
	root.set_meta("inner_cam_pos", _to_vec3(entry.get("INNER_CAM_POS", null), size * 0.5))
	root.set_meta("inner_cam_look", _to_vec3(entry.get("INNER_CAM_LOOK", null), Vector3.ZERO))

# ------------------------------------------------------------
# 作用：任意值 → Vector3（支持 Vector3 / [x,y,z]）
# 大白话：数组也认，认不出就用兜底坐标
# 上游：JSON 条目
# 下游：_build_one 的尺寸/位置/相机


# ----------------------------------------------------------------------------
# 作用：查询建筑所在 xz 的地面高度。
# 大白话：楼要站在山坡上真实的地面上，不能悬空也不能埋进去。
# 上游：_build_one。
# 下游：Services("terrain").sample_height。
# ----------------------------------------------------------------------------
func _ground_at(x: float, z: float) -> float:
	var terrain_svc: Object = Services.get_service("terrain")
	if terrain_svc != null and terrain_svc.has_method("sample_height"):
		return float(terrain_svc.call("sample_height", x, z))
	return _fallback_ground_y

# ------------------------------------------------------------
func _to_vec3(v, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and v.size() >= 3:
		return Vector3(
			_to_float(v[0], fallback.x),
			_to_float(v[1], fallback.y),
			_to_float(v[2], fallback.z)
		)
	return fallback

# ------------------------------------------------------------
# 作用：任意值 → Color（支持 Color / "#RRGGBB" / [r,g,b,a]）
# 大白话：颜色啥格式都能吃，吃不下就用兜底色
# 上游：JSON 条目
# 下游：_build_one 的三种颜色
# ------------------------------------------------------------
func _to_color(v, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		if Color.html_is_valid(v):
			return Color.html(v)
		return fallback
	if v is Array and v.size() >= 3:
		var a: float = 1.0
		if v.size() >= 4:
			a = _to_float(v[3], 1.0)
		return Color(
			_to_float(v[0], fallback.r),
			_to_float(v[1], fallback.g),
			_to_float(v[2], fallback.b),
			a
		)
	return fallback

# ------------------------------------------------------------
# 作用：任意值 → float
# 大白话：不是数字就当没给
# 上游：JSON 条目
# 下游：所有 float 字段
# ------------------------------------------------------------
func _to_float(v, fallback: float) -> float:
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return fallback
