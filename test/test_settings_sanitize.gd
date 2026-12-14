extends GdUnitTestSuite
## 回归测试：core/settings/settings_store.gd 的 _sanitize（设置值清洗）。
## 覆盖：choice 白名单、slider 夹紧、toggle 宽松匹配、未知项拒绝。
## 隔离策略：不挂树——_sanitize 只依赖 DEFAULTS 常量表，避免触发显示/音频副作用。

const SETTINGS_STORE = preload("res://core/settings/settings_store.gd")

var _st: Node = null


## 作用：每个用例前建实例（不初始化，不产生副作用）。
func before_test() -> void:
	_st = SETTINGS_STORE.new()


## 作用：用例结束后释放。
func after_test() -> void:
	_st.free()
	_st = null


## 作用：choice 合法值原样通过。
func test_choice_valid_passes() -> void:
	var r: Dictionary = _st._sanitize("fps_limit", "60")
	assert_bool(bool(r.get("ok"))).is_true()
	assert_str(str(r.get("value"))).is_equal("60")


## 作用：choice 非法值拒绝，值回默认。
func test_choice_invalid_falls_back() -> void:
	var r: Dictionary = _st._sanitize("fps_limit", "999")
	assert_bool(bool(r.get("ok"))).is_false()
	assert_str(str(r.get("value"))).is_equal("60")


## 作用：choice 的 values 映射（显示名 ≠ 存储值）也认存储值。
func test_choice_values_mapping() -> void:
	var r: Dictionary = _st._sanitize("skin_debug", "xu_yuan")
	assert_bool(bool(r.get("ok"))).is_true()
	assert_str(str(r.get("value"))).is_equal("xu_yuan")


## 作用：slider 越界被夹紧，且 int 基线返回 int。
func test_slider_clamps() -> void:
	var r: Dictionary = _st._sanitize("master_volume", 150)
	assert_bool(bool(r.get("ok"))).is_true()
	assert_int(int(r.get("value"))).is_equal(100)
	r = _st._sanitize("master_volume", -20)
	assert_int(int(r.get("value"))).is_equal(0)


## 作用：slider 收到非数字垃圾时回默认值。
func test_slider_garbage_uses_default() -> void:
	var r: Dictionary = _st._sanitize("music_volume", "loud")
	assert_bool(bool(r.get("ok"))).is_true()
	assert_int(int(r.get("value"))).is_equal(70)


## 作用：toggle 接受 bool/数字/true-false-0-1 字符串。
func test_toggle_loose_match() -> void:
	assert_bool(bool(_st._sanitize("dev_overlay", "true").get("value"))).is_true()
	assert_bool(bool(_st._sanitize("dev_overlay", "0").get("value"))).is_false()
	assert_bool(bool(_st._sanitize("dev_overlay", 12.0).get("value"))).is_true()


## 作用：未知设置项直接拒绝。
func test_unknown_item_rejected() -> void:
	var r: Dictionary = _st._sanitize("no_such_item", 1)
	assert_bool(bool(r.get("ok"))).is_false()
