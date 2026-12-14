extends GdUnitTestSuite
## 回归测试：整世界装配冒烟（scene/main.tscn）。
## 覆盖：默认档案生效、9 个模块全部装配并登记、关键服务契约（terrain/camera）、皮肤落地。
## 说明：装配器在 _ready 里同步完成装配；这里仍等一帧让物理/渲染状态稳定。
## 维护约定：modules.json 的模块清单变化时，MODULE_IDS 与期望数量要跟着改——
##           这是故意让它失败，提醒你同步更新预期。

const MODULE_IDS := [
	"terrain", "water", "vegetation", "buildings", "farm", "deduce",
	"inventory", "dialogue", "quest", "player", "camera", "skin",
]
## 装配器 + 菜单 + 12 模块 = 14 个服务
const EXPECTED_SERVICE_COUNT := 14

var _scene: Node = null


## 作用：每个用例前实例化整份主场景。
func before_test() -> void:
	_scene = load("res://scene/main.tscn").instantiate()
	auto_free(_scene)
	add_child(_scene)


## 作用：用例结束后清掉服务表，避免残留指向已释放节点。
func after_test() -> void:
	Services.clear()


## 作用：默认世界档案生效。
func test_world_profile_applied() -> void:
	await get_tree().process_frame
	assert_str(str(Config.world().get("id", ""))).is_equal("default")


## 作用：9 个模块全部登记，服务总数符合预期。
func test_all_modules_registered() -> void:
	await get_tree().process_frame
	for id in MODULE_IDS:
		assert_bool(Services.has_service(id)).override_failure_message("服务 %s 未登记" % id).is_true()
	assert_bool(Services.has_service("assembler")).is_true()
	assert_bool(Services.has_service("menu")).is_true()
	assert_int(Services.count()).is_equal(EXPECTED_SERVICE_COUNT)


## 作用：关键服务契约——地形可采样、相机有绕行接口、玩家在档案位置。
func test_service_contracts() -> void:
	await get_tree().process_frame
	var terrain: Node = Services.get_service("terrain")
	assert_that(terrain).is_not_null()
	assert_bool(terrain.has_method("sample_height")).is_true()
	var h: Variant = terrain.call("sample_height", 0.0, 4.0)
	assert_bool(h is float).override_failure_message(
		"sample_height 应返回 float，实际 %s" % str(typeof(h))
	).is_true()
	var camera: Node = Services.get_service("camera")
	assert_that(camera).is_not_null()
	assert_bool(camera.has_method("get_yaw_deg")).is_true()
	var player: Node = Services.get_service("player")
	assert_that(player).is_not_null()
	assert_bool(player is Node3D).is_true()
	# 只验平面位置（XZ）；Y 会随重力落地，不在断言范围内
	var pos: Vector3 = (player as Node3D).position
	assert_float(pos.x).is_equal_approx(0.0, 0.01)
	assert_float(pos.z).is_equal_approx(12.0, 0.01)
	assert_float(pos.y).is_between(-1.0, 2.0)


## 作用：默认皮肤 tai_jie 已应用到 Config（含地形色调）。
func test_default_skin_applied() -> void:
	await get_tree().process_frame
	var skin: Dictionary = Config.skin()
	assert_that(skin.get("terrain_tint", null)).is_not_null()
	assert_that(Services.get_service("skin")).is_not_null()
