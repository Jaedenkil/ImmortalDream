extends GdUnitTestSuite
## 回归测试：core/config/config_loader.gd（配置总管）。
## 覆盖：默认档案装载、param 兜底、_coerce 各类型强转、皮肤加载与信号。
## 隔离策略：用独立实例（不碰全局 autoload Config），用例之间互不影响。

const CONFIG_LOADER = preload("res://core/config/config_loader.gd")

var _cfg: Node = null


## 作用：每个用例前建一个独立配置实例并手动初始化。
## 大白话：开一份干净的配置总管。
func before_test() -> void:
	_cfg = CONFIG_LOADER.new()
	_cfg._ready()


## 作用：用例结束后释放实例。
## 大白话：用完收摊。
func after_test() -> void:
	_cfg.free()
	_cfg = null


## 作用：默认档案能装载且 world 段带 id。
func test_default_profile_loaded() -> void:
	assert_str(str(_cfg.world().get("id", ""))).is_equal("default")


## 作用：param 取到覆盖值与基线值，缺失键走兜底。
func test_param_returns_value_and_fallback() -> void:
	assert_int(int(_cfg.param("terrain", "seed", -1))).is_equal(20261210)
	assert_float(float(_cfg.param("terrain", "amplitude", -1.0))).is_greater(0.0)
	assert_int(int(_cfg.param("no_such_module", "x", 7))).is_equal(7)
	assert_int(int(_cfg.param("terrain", "no_such_key", 9))).is_equal(9)


## 作用：module_params 返回副本（改副本不污染内部状态）。
func test_module_params_is_copy() -> void:
	var p: Dictionary = _cfg.module_params("terrain")
	p["seed"] = -999
	assert_int(int(_cfg.param("terrain", "seed", 0))).is_equal(20261210)


## 作用：int 基线键接受 int/精确 float/数字字符串，拒绝垃圾。
func test_coerce_int() -> void:
	assert_int(_cfg._coerce(4.0, 10)).is_equal(4)
	assert_int(_cfg._coerce("42", 10)).is_equal(42)
	assert_int(_cfg._coerce(true, 10)).is_equal(1)
	assert_that(_cfg._coerce("abc", 10)).is_null()
	assert_that(_cfg._coerce([1, 2, 3], 10)).is_null()


## 作用：float 基线键接受 int/bool/数字字符串。
func test_coerce_float() -> void:
	assert_float(_cfg._coerce(3, 0.5)).is_equal(3.0)
	assert_float(_cfg._coerce(true, 0.5)).is_equal(1.0)
	assert_float(_cfg._coerce("3.25", 0.5)).is_equal_approx(3.25, 0.0001)
	assert_that(_cfg._coerce("x", 0.5)).is_null()


## 作用：bool 基线键接受 bool/数字/true-false 字符串。
func test_coerce_bool() -> void:
	assert_bool(_cfg._coerce("TRUE", false)).is_true()
	assert_bool(_cfg._coerce(0.0, true)).is_false()
	assert_that(_cfg._coerce("maybe", true)).is_null()


## 作用：Vector3 基线键从长度 3 的数组强转，长度不对拒绝。
func test_coerce_vector3() -> void:
	var v: Variant = _cfg._coerce([1, 2, 3], Vector3.ZERO)
	assert_that(v).is_equal(Vector3(1.0, 2.0, 3.0))
	assert_that(_cfg._coerce([1, 2], Vector3.ZERO)).is_null()


## 作用：Color 基线键支持 #RRGGBB 字符串与 [r,g,b]/[r,g,b,a] 数组。
func test_coerce_color() -> void:
	assert_that(_cfg._coerce("#7FD4C1", Color.WHITE)).is_equal(Color.html("#7FD4C1"))
	assert_that(_cfg._coerce([0.5, 0.25, 1.0], Color.WHITE)).is_equal(Color(0.5, 0.25, 1.0, 1.0))
	assert_that(_cfg._coerce("#XYZXYZ", Color.WHITE)).is_null()


## 作用：切皮肤后 skin() 内容正确，且 skin_changed 信号带 id 发出。
func test_set_skin_emits_and_applies() -> void:
	var hits: Array = []
	_cfg.skin_changed.connect(func(id: String) -> void: hits.append(id))
	_cfg.set_skin("xu_yuan")
	var skin: Dictionary = _cfg.skin()
	assert_array(hits).contains_exactly(["xu_yuan"])
	assert_bool(bool(skin.get("pausable", true))).is_false()
	assert_that(skin.get("terrain_tint", null)).is_not_null()


## 作用：找不到的档案返回 false 不崩。
func test_missing_profile_returns_false() -> void:
	assert_bool(_cfg.load_profile("res://data/config/world/no_such.json")).is_false()
