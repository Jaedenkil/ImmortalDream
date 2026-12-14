extends CharacterBody3D
## 玩家移动控制（WoW 式混合操控，配置驱动）。
##
## 在功能链上的位置：消费者。
## 上游：Settings 动作（move_* / run / jump / interact）；Config 的 player 参数；
##       Services 的 camera（yaw/steering/autorun）与 water。
## 下游：move_and_slide、water.notify_wader、rotation.y；_ready 自建碰撞与外观。
##
## 大白话：右键按住=以镜头为基准转向与移动，松开=以自己的朝向为基准；
##         左右键同按=自动前进；其余照旧：WASD 走 Shift 跑 空格跳，涉水减速。

# ── 配置参数（_ready 从 Config 读，基线兜底）──
var _walk_speed: float = 4.2
var _run_speed: float = 7.5
var _accel: float = 28.0
var _gravity: float = 18.0
var _jump_velocity: float = 5.2
var _water_speed_mul: float = 0.55
var _turn_rate: float = 12.0

var _was_in_water: bool = false
var _water: Node = null

## 作用：读参数并补建碰撞体与外观。
## 大白话：开局先按配置拧好速度，再给自己装上手和脚。
## 上游：装配器挂载；Config 提供参数。
## 下游：_load_params、_ensure_body。
func _ready() -> void:
	_load_params()
	_ensure_body()

## 作用：从 Config 读取玩家参数。
## 大白话：跑多快、跳多高、转身多利索，全听配置的。
## 上游：Config。下游：_physics_process 使用。
func _load_params() -> void:
	_walk_speed = float(Config.param("player", "walk_speed", _walk_speed))
	_run_speed = float(Config.param("player", "run_speed", _run_speed))
	_accel = float(Config.param("player", "accel", _accel))
	_gravity = float(Config.param("player", "gravity", _gravity))
	_jump_velocity = float(Config.param("player", "jump_velocity", _jump_velocity))
	_water_speed_mul = float(Config.param("player", "water_speed_mul", _water_speed_mul))
	_turn_rate = float(Config.param("player", "turn_rate", _turn_rate))

## 作用：补建胶囊碰撞与胶囊外观子节点（若场景未提供）。
## 大白话：没有手就装手，没有脚就装脚，别让人当透明幽灵。
## 上游：_ready。下游：add_child。
func _ensure_body() -> void:
	if get_node_or_null("Collision") == null:
		var shape: CapsuleShape3D = CapsuleShape3D.new()
		shape.radius = 0.35
		shape.height = 1.7
		var col: CollisionShape3D = CollisionShape3D.new()
		col.name = "Collision"
		col.shape = shape
		col.position = Vector3(0.0, 0.85, 0.0)
		add_child(col)
	if get_node_or_null("Body") == null:
		var mesh: CapsuleMesh = CapsuleMesh.new()
		mesh.radius = 0.35
		mesh.height = 1.7
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.88, 0.80, 0.62)
		var body: MeshInstance3D = MeshInstance3D.new()
		body.name = "Body"
		body.mesh = mesh
		body.material_override = mat
		body.position = Vector3(0.0, 0.85, 0.0)
		add_child(body)

## 作用：每物理帧：读输入与相机模式 → 换算世界方向 → 物理推进 → 水体通知。
## 大白话：镜头说了算还是自己说了算，这一帧先问清楚再迈腿。
## 上游：Input / Services（camera、water）/ Config。
## 下游：move_and_slide、water.notify_wader。
func _physics_process(delta: float) -> void:
	var ui_blocked := _is_ui_blocking()
	var iv: Vector2 = Vector2.ZERO
	if not ui_blocked and (InputMap.has_action("move_left") and InputMap.has_action("move_right")
			and InputMap.has_action("move_forward") and InputMap.has_action("move_back")):
		iv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	var cam: Node = Services.get_service("camera")
	var steering: bool = false
	var autorun: bool = false
	var cam_yaw_deg: float = 0.0
	if cam != null:
		if cam.has_method("is_steering"):
			steering = bool(cam.call("is_steering"))
		if cam.has_method("is_autorun"):
			autorun = bool(cam.call("is_autorun"))
		if cam.has_method("get_yaw_deg"):
			cam_yaw_deg = float(cam.call("get_yaw_deg"))

	if autorun and iv.length() < 0.01:
		iv.y = -1.0

	var dir: Vector3 = Vector3.ZERO
	if steering:
		# 以相机 yaw 为基准；角色朝向跟随镜头（横移不改朝向）
		var yaw_r: float = deg_to_rad(cam_yaw_deg)
		var fwd := Vector3(-sin(yaw_r), 0.0, -cos(yaw_r))
		var right := Vector3(cos(yaw_r), 0.0, -sin(yaw_r))
		dir = fwd * (-iv.y) + right * iv.x
		if dir.length() > 0.001:
			dir = dir.normalized()
		rotation.y = lerp_angle(rotation.y, yaw_r, 1.0 - exp(-_turn_rate * delta))
	else:
		# 以角色自身朝向为基准；不改朝向（保持最后一次转向的结果）
		var ry: float = rotation.y
		var fwd := Vector3(-sin(ry), 0.0, -cos(ry))
		var right := Vector3(cos(ry), 0.0, -sin(ry))
		dir = fwd * (-iv.y) + right * iv.x
		if dir.length() > 0.001:
			dir = dir.normalized()

	if _water == null or not is_instance_valid(_water):
		_water = Services.get_service("water")
	var in_water: bool = false
	if _water != null and _water.has_method("is_in_water"):
		in_water = bool(_water.call("is_in_water", global_position))

	var running: bool = autorun or (InputMap.has_action("run") and Input.is_action_pressed("run"))
	var speed: float = _run_speed if running else _walk_speed
	if in_water:
		speed *= _water_speed_mul

	var target_vel: Vector3 = dir * speed
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(target_vel, _accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif not ui_blocked and InputMap.has_action("jump") and Input.is_action_just_pressed("jump"):
		velocity.y = _jump_velocity

	move_and_slide()

	var moving: bool = dir.length_squared() > 0.0 and horizontal.length() > 0.05
	var just_entered: bool = in_water and not _was_in_water
	if _water != null and _water.has_method("notify_wader"):
		_water.call("notify_wader", global_position, moving, just_entered)
	_was_in_water = in_water

## 作用：菜单或对话是否占用输入。
## 大白话：正在翻菜单或跟 NPC 说话时，人就别乱跑了。
## 上游：_physics_process 每帧问一次。
## 下游：返回 bool。
func _is_ui_blocking() -> bool:
	var menu := Services.get_service("menu")
	if menu != null and menu.has_method("is_open") and bool(menu.call("is_open")):
		return true
	var dlg := Services.get_service("dialogue")
	if dlg != null and dlg.has_method("is_open") and bool(dlg.call("is_open")):
		return true
	return false
