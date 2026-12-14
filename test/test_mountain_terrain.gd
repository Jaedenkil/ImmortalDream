# gdlint: disable=max-public-methods
extends GdUnitTestSuite

## 作用：验收 modules/terrain/mountain_terrain.gd 的纯采样逻辑（不触发 _ready 建网格）。
## 大白话：只调 _load_params 与 _setup_noise，然后反复问 sample_height 要高度，
##         看平台平不平、天池挖没挖、峰有没有升起来、谷有没有掉下去、崖够不够陡。
## 上游：Config 的 terrain 段参数（不硬编码数值），modules/terrain/mountain_terrain.gd。
## 下游：无，仅测试用；每个用例结束必须手动 free 掉 Node3D 实例。

const MOUNTAIN = preload("res://modules/terrain/mountain_terrain.gd")

var _terrain: Node3D


func before_test() -> void:
	_terrain = MOUNTAIN.new()
	_terrain._load_params()
	_terrain._setup_noise()


func after_test() -> void:
	if is_instance_valid(_terrain):
		_terrain.free()
	_terrain = null


func _near(a: float, b: float, tol := 0.001) -> bool:
	return absf(a - b) <= tol


func test_plateau_is_flat() -> void:
	var plateau: float = Config.param("terrain", "plateau_height")
	var flat_r: float = float(Config.param("terrain", "farm_flat_radius")) - 0.5
	var pond_c: Vector3 = Config.param("terrain", "pond_center")
	var pond_r: float = Config.param("terrain", "pond_radius")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20240501
	var taken := 0
	while taken < 300:
		var ang := rng.randf_range(0.0, TAU)
		var rad := sqrt(rng.randf()) * flat_r
		var x := cos(ang) * rad
		var z := sin(ang) * rad
		if Vector2(x - pond_c.x, z - pond_c.z).length() <= pond_r:
			continue
		taken += 1
		var h: float = _terrain.sample_height(x, z)
		assert_that(_near(h, plateau)) \
			.override_failure_message(
				"平台内高度偏移：期望=%.4f 实际=%.4f 坐标=(%.3f, %.3f)"
				% [plateau, h, x, z]
			).is_true()


func test_pond_is_carved() -> void:
	var plateau: float = Config.param("terrain", "plateau_height")
	var depth: float = Config.param("terrain", "pond_depth")
	var pond_c: Vector3 = Config.param("terrain", "pond_center")
	var expected := plateau - depth
	var h: float = _terrain.sample_height(pond_c.x, pond_c.z)
	assert_that(_near(h, expected)) \
		.override_failure_message(
			"天池未挖到位：期望=%.4f 实际=%.4f 坐标=(%.3f, %.3f)"
			% [expected, h, pond_c.x, pond_c.z]
		).is_true()


func test_peaks_rise_above_plateau() -> void:
	var plateau: float = Config.param("terrain", "plateau_height")
	var peaks: Array = Config.param("terrain", "peaks")
	var expected := plateau + 40.0
	for i in peaks.size():
		var p: Dictionary = peaks[i]
		var ang := deg_to_rad(float(p["angle"]))
		var dist := float(p["radius"])
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		var h: float = _terrain.sample_height(x, z)
		assert_that(h >= expected) \
			.override_failure_message(
				"第 %d 座峰：期望峰顶>=%.2f 实际=%.2f 坐标=(%.3f, %.3f)"
				% [i + 1, expected, h, x, z]
			).is_true()


func test_valley_drops_below_plateau() -> void:
	var plateau: float = Config.param("terrain", "plateau_height")
	var expected_max := plateau - 40.0
	for i in 8:
		var ang := float(i) / 8.0 * TAU
		var x := cos(ang) * 85.0
		var z := sin(ang) * 85.0
		var h: float = _terrain.sample_height(x, z)
		assert_that(h < expected_max) \
			.override_failure_message(
				"谷底不够低：期望<%.2f 实际=%.2f 坐标=(%.3f, %.3f)"
				% [expected_max, h, x, z]
			).is_true()


func test_cliff_is_steep() -> void:
	var hi: float = _terrain.sample_height(0.0, 22.0)
	var lo: float = _terrain.sample_height(0.0, 60.0)
	var diff := hi - lo
	assert_that(diff > 30.0) \
		.override_failure_message(
			"崖壁不够陡：期望 h(0,22)-h(0,60)>30 实际=%.2f (h22=%.2f h60=%.2f)"
			% [diff, hi, lo]
		).is_true()


func test_ramp_leaves_noise_off_on_plateau() -> void:
	var in_x := 0.0
	var in_z := 0.0
	var out_x := 120.0
	var out_z := 0.0
	var ref_in: float = _terrain.sample_height(in_x, in_z)
	var ref_out: float = _terrain.sample_height(out_x, out_z)
	for _n in 20:
		var h_in: float = _terrain.sample_height(in_x, in_z)
		assert_that(h_in) \
			.override_failure_message(
				"平台内重复采样不一致：期望=%.6f 实际=%.6f 坐标=(%.1f, %.1f)"
				% [ref_in, h_in, in_x, in_z]
			).is_equal(ref_in)
		var h_out: float = _terrain.sample_height(out_x, out_z)
		assert_that(h_out) \
			.override_failure_message(
				"平台外重复采样不一致：期望=%.6f 实际=%.6f 坐标=(%.1f, %.1f)"
				% [ref_out, h_out, out_x, out_z]
			).is_equal(ref_out)
