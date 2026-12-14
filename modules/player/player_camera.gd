extends Camera3D
## 功能链：Events(mouse_drag/mouse_wheel) → yaw/pitch/distance → 相机定位与碰撞拉近
## 上游：Events；Config("camera")；Services（注册 "camera"）；target_path 指向玩家
## 下游：player 经 Services.get_service("camera") 调 get_yaw_deg / is_steering / is_autorun
## 大白话：第三人称环绕相机——右键（或左键）拖拽转视角，滚轮缩放，被墙挡住自动拉近。

## 相机碰撞球半径（米）：球形扫掠，明显粗于细射线，防近平面穿模。
const COLLISION_SPHERE_RADIUS: float = 0.25
## 相机与命中面的安全间距（米）。
const COLLISION_MARGIN: float = 0.12
## 被挤到极近时的最近距离（米），防止钻进角色体内。
const MIN_DISTANCE: float = 1.2


@export var target_path: NodePath = ^"../Player"

var sensitivity: float = 0.15
var pitch_min: float = -25.0
var pitch_max: float = 60.0
var distance_default: float = 9.0
var distance_min: float = 4.0
var distance_max: float = 14.0
var look_height: float = 1.2
var smooth_rate: float = 12.0

var _yaw: float = 0.0
var _pitch: float = 22.0
var _distance: float = 9.0
var _cur_distance: float = 9.0
var _target: Node3D = null
var _first_frame: bool = true


## 作用：初始化——当前相机、读配置、解析目标、注册服务、订阅事件
## 大白话：开机自报家门，读设置，盯住玩家，把耳朵贴到事件总线上
## 上游：装配器挂载
## 下游：Services.register("camera", self)；Events.subscribe
func _ready() -> void:
	current = true
	_load_config()
	_resolve_target()
	_distance = distance_default
	_cur_distance = distance_default
	if Services.has_method("register"):
		Services.register("camera", self)
	Events.subscribe("mouse_drag", _on_mouse_drag, 30)
	Events.subscribe("mouse_wheel", _on_mouse_wheel, 30)


## 作用：从 Config "camera" 段读参数（缺则用基线兜底）
## 大白话：把相机手感参数从配置里捞出来
## 上游：Config
## 下游：各成员变量
func _load_config() -> void:
	sensitivity = float(Config.param("camera", "sensitivity", sensitivity))
	pitch_min = float(Config.param("camera", "pitch_min", pitch_min))
	pitch_max = float(Config.param("camera", "pitch_max", pitch_max))
	distance_default = float(Config.param("camera", "distance_default", distance_default))
	distance_min = float(Config.param("camera", "distance_min", distance_min))
	distance_max = float(Config.param("camera", "distance_max", distance_max))
	look_height = float(Config.param("camera", "look_height", look_height))
	smooth_rate = float(Config.param("camera", "smooth_rate", smooth_rate))


## 作用：解析观察目标（优先 target_path，回退 ../Player）
## 大白话：先按装配器给的地址找玩家，找不到就试默认位置
## 上游：@export target_path / 父节点树
## 下游：_target
func _resolve_target() -> void:
	var n: Node = get_node_or_null(target_path)
	if n is Node3D:
		_target = n as Node3D
		return
	_target = get_node_or_null(^"../Player") as Node3D


## 作用：公开——当前相机 yaw（度）
## 大白话：告诉别人镜头现在朝向哪
## 上游：player 每帧调用
## 下游：player 方向换算
func get_yaw_deg() -> float:
	return _yaw


## 作用：公开——是否在右键转向状态
## 大白话：问一下右键是不是按着
## 上游：player 每帧调用
## 下游：player 决定是否走「镜头为基准」模式
func is_steering() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)


## 作用：公开——是否左右双键同按（自动前进）
## 大白话：两个键一起按 = 一直往前走
## 上游：player 每帧调用
## 下游：player 决定是否自动前进 + 奔跑
func is_autorun() -> bool:
	return (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))


## 作用：事件回调——左右键拖拽都转相机
## 大白话：鼠标往哪拖，镜头就往哪转（上抬=抬头看天）
## 上游：Events("mouse_drag")
## 下游：_yaw / _pitch
func _on_mouse_drag(payload: Dictionary) -> void:
	var btn: String = str(payload.get("button", ""))
	if btn != "left" and btn != "right":
		return
	var rel: Vector2 = payload.get("relative", Vector2.ZERO)
	_yaw -= rel.x * sensitivity
	_pitch = clamp(_pitch + rel.y * sensitivity, pitch_min, pitch_max)


## 作用：事件回调——滚轮缩放
## 大白话：往上滚拉近，往下滚拉远
## 上游：Events("mouse_wheel")
## 下游：_distance
func _on_mouse_wheel(payload: Dictionary) -> void:
	var delta: float = float(payload.get("delta", 0.0))
	_distance = clamp(_distance - delta * 0.8, distance_min, distance_max)


## 作用：每帧定位——计算期望位置、碰撞收缩、平滑落位、看向玩家
## 大白话：算好镜头该在哪，遇到墙就缩回来，平滑追上去，一直盯着玩家
## 上游：引擎每帧
## 下游：global_position / look_at
## 作用：每帧定位——以玩家胸口为支点环绕，球形扫掠避让地形/建筑/树干。
## 大白话：镜头绕着角色转；前后有墙有坡就用一颗小球的体积去撞，撞到就收在墙前面，绝不穿模。
## 上游：引擎每帧。下游：global_position / look_at。
func _process(delta: float) -> void:
	if _target == null:
		return

	# 支点取胸口高度：相机绕支点环绕，低仰角时扫掠会把镜头收在地面之上
	var pivot: Vector3 = _target.global_position + Vector3(0.0, look_height, 0.0)
	var yaw_r: float = deg_to_rad(_yaw)
	var pitch_r: float = deg_to_rad(_pitch)
	var dir: Vector3 = Vector3(
		sin(yaw_r) * cos(pitch_r),
		sin(pitch_r),
		cos(yaw_r) * cos(pitch_r)
	)
	var desired: Vector3 = pivot + dir * _distance

	# 球形扫掠：pivot → 期望机位；cast_motion 返回安全比例
	var target_dist: float = _distance
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space != null:
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = COLLISION_SPHERE_RADIUS
		var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		params.shape = sphere
		params.transform = Transform3D(Basis.IDENTITY, pivot)
		params.motion = desired - pivot
		var ex: Array[RID] = []
		if _target is CollisionObject3D:
			ex.append((_target as CollisionObject3D).get_rid())
		params.exclude = ex
		var res: PackedFloat32Array = space.cast_motion(params)
		if res.size() >= 1:
			var frac: float = clampf(res[0], 0.0, 1.0)
			var hit_dist: float = _distance * frac - COLLISION_MARGIN
			target_dist = clampf(hit_dist, MIN_DISTANCE, _distance)

	# 收缩即时、放远平滑
	if target_dist < _cur_distance:
		_cur_distance = target_dist
	else:
		var f0: float = 1.0 - exp(-smooth_rate * delta)
		_cur_distance = lerp(_cur_distance, target_dist, f0)

	# 位置平滑
	var desired_pos: Vector3 = pivot + dir * _cur_distance
	if _first_frame:
		global_position = desired_pos
		_first_frame = false
	else:
		var f1: float = 1.0 - exp(-smooth_rate * delta)
		global_position = global_position.lerp(desired_pos, f1)

	# 看向玩家胸口
	if global_position.distance_to(pivot) > 0.01:
		look_at(pivot, Vector3.UP)
