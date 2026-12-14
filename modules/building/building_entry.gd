extends Camera3D
## 建筑进入模块。挂在主场景的 Camera3D 上，负责「鼠标碰建筑 → 进入 → 相机切到该建筑的内部坐标」。
##
## 在功能链上的位置：交互层，独立于建筑装配。
## 上游：鼠标输入；Buildings 下的建筑节点（用元数据取它们的尺寸与内部相机坐标）。
## 下游：只改本相机自身的 position 与朝向，不动场景里的任何节点。
##
## 大白话：鼠标指到楼上，指针变成小手；点一下，镜头就钻进这栋楼里配置好的位置；
##         再点一下（或按 Esc），镜头退回原来的位置。
##
## 容错：建筑节点缺元数据、坐标非法时，一律退回默认值并告警，不中断运行。

## 室外默认相机位（场景加载时的位置会被记住，这里是兜底值）。
const DEFAULT_HOME_POS: Vector3 = Vector3(0.0, 2.0, 5.0)
## 室外默认看向点。
const DEFAULT_HOME_LOOK: Vector3 = Vector3(0.0, 1.0, 0.0)
## 建筑元数据缺失时使用的内部相机本地偏移。
const DEFAULT_INNER_POS: Vector3 = Vector3(0.0, 2.0, 1.0)
## 建筑元数据缺失时使用的内部看向点（相对建筑本地）。
const DEFAULT_INNER_LOOK: Vector3 = Vector3.ZERO

## 室外原位的相机位置，进入建筑前记住，退出时还原。
var _home_position: Vector3 = DEFAULT_HOME_POS
## 室外原位的朝向参考点。
var _home_look: Vector3 = DEFAULT_HOME_LOOK
## 当前进入的建筑节点，null 表示在室外。
var _entered: Node3D = null
## 上一帧鼠标是否悬停在建筑上，用来避免每帧重复设置光标。
var _hovering: bool = false


## 作用：记录初始相机位，作为退出时的还原目标。
## 大白话：先把「出门站在哪」记住。
## 上游：引擎调用一次。下游：无。
func _ready() -> void:
	_home_position = global_position
	_home_look = global_position + (-global_transform.basis.z) * 5.0


## 作用：每帧更新鼠标光标形状——指到建筑上是小手，否则是箭头。
## 大白话：鼠标扫过楼的时候，指针变成小手提示「这里能点」。
## 上游：引擎每帧驱动。下游：_pick_building。
## 说明：用轮询而不是 _input，避免和其它输入处理抢事件。
func _process(_delta: float) -> void:
	var building := _pick_building(get_viewport().get_mouse_position())
	var hovering: bool = building != null
	if hovering != _hovering:
		_hovering = hovering
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hovering else Input.CURSOR_ARROW)


## 作用：处理鼠标左键——点在建筑上就进入，已在建筑里或点空了就退出。
## 大白话：点楼进屋，再点一下出来。
## 上游：引擎投递的输入事件。下游：_enter_building、_exit_building。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var building := _pick_building(event.position)
		if building != null:
			if _entered == building:
				_exit_building()
			else:
				_enter_building(building)
		else:
			_exit_building()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_exit_building()


## 作用：把屏幕坐标射成一条射线，找出最先碰到的建筑节点。
## 大白话：从鼠标位置往场景里打一条线，看它先撞到哪栋楼。
## 上游：_process、_unhandled_input。下游：_building_aabb。
## 说明：不做物理碰撞，直接用每栋建筑的轴对齐包围盒求交，省掉给每栋楼加碰撞体的工作。
## 容错：没有建筑节点时返回 null。
func _pick_building(screen_position: Vector2) -> Node3D:
	var buildings_root := get_tree().current_scene.get_node_or_null("Buildings")
	if buildings_root == null:
		return null
	var ray_from: Vector3 = project_ray_origin(screen_position)
	var ray_dir: Vector3 = project_ray_normal(screen_position)
	var best: Node3D = null
	var best_distance: float = INF
	for child in buildings_root.get_children():
		if not (child is Node3D):
			continue
		var node := child as Node3D
		var box: AABB = _building_aabb(node)
		var hit = box.intersects_ray(ray_from, ray_dir)
		if hit == null:
			continue
		var distance: float = ray_from.distance_to(hit)
		if distance < best_distance:
			best_distance = distance
			best = node
	return best


## 作用：算一栋建筑在世界坐标下的轴对齐包围盒（含屋顶高度）。
## 大白话：把一栋楼框成一个大盒子，方便判断鼠标有没有撞上它。
## 上游：_pick_building。下游：无。
## 容错：元数据缺失时用一个最小盒子兜底，保证函数总能返回有效值。
func _building_aabb(node: Node3D) -> AABB:
	var half: Vector3 = DEFAULT_INNER_POS
	if node.has_meta("building_half_size"):
		var raw = node.get_meta("building_half_size")
		if typeof(raw) == TYPE_VECTOR3:
			half = raw
	var height: float = half.y * 2.0 * 1.3
	var center: Vector3 = node.global_position + Vector3(0.0, half.y * 0.3, 0.0)
	return AABB(center - Vector3(half.x, height * 0.5, half.z), Vector3(half.x * 2.0, height, half.z * 2.0))


## 作用：把相机搬到某栋建筑配置的内部坐标。
## 大白话：镜头钻进楼里，看向屋里配置好的方向。
## 上游：_unhandled_input。下游：_read_meta_vector3。
## 容错：元数据缺失时用默认内部坐标，仍能进入。
func _enter_building(building: Node3D) -> void:
	_entered = building
	var local_pos: Vector3 = _read_meta_vector3(building, "inner_cam_pos", DEFAULT_INNER_POS)
	var local_look: Vector3 = _read_meta_vector3(building, "inner_cam_look", DEFAULT_INNER_LOOK)
	var world_pos: Vector3 = building.global_transform * local_pos
	var world_look: Vector3 = building.global_transform * local_look
	global_position = world_pos
	if world_pos.distance_to(world_look) > 0.01:
		look_at(world_look, Vector3.UP)


## 作用：相机退回进入前的室外位置。
## 大白话：从楼里退出来，站回原来的地方。
## 上游：_unhandled_input。下游：无。
func _exit_building() -> void:
	_entered = null
	global_position = _home_position
	if _home_position.distance_to(_home_look) > 0.01:
		look_at(_home_look, Vector3.UP)


## 作用：安全读取建筑节点上的 Vector3 元数据。
## 大白话：去问这栋楼「你内部相机该在哪」，问不到就给个默认位置。
## 上游：_enter_building、_building_aabb。下游：无。
func _read_meta_vector3(node: Node3D, key: String, fallback: Vector3) -> Vector3:
	if not node.has_meta(key):
		push_warning("建筑 %s 缺少元数据 %s，已用默认值" % [node.name, key])
		return fallback
	var raw = node.get_meta(key)
	if typeof(raw) != TYPE_VECTOR3:
		push_warning("建筑 %s 的元数据 %s 不是 Vector3，已用默认值" % [node.name, key])
		return fallback
	return raw
