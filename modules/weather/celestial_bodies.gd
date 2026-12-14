extends Node3D
## 天气天体装置（日月轨迹）。
##
## 在功能链上的位置：展示型装置，非装配模块——场景固定器官，只吃参数、不参与通信。
## 上游：GameTime.GAME_HOUR；Config 的 weather 段；skin_driver 的 apply_skin。
## 下游：子节点 Sun / MoonA / MoonB 三盏方向光的旋转、亮度与颜色。
##
## 大白话：按当前时刻把太阳和两个月亮挂到天上；虚渊时太阳冻住，由皮肤说了算。
## 归属说明：按"装配四问"（通信/拓扑/热重开/换实现）日月全不命中，故为装置而非模块。

var _sun: DirectionalLight3D = null
var _moon_a: DirectionalLight3D = null
var _moon_b: DirectionalLight3D = null

# 配置缓存（Config "weather" 段）
var _sunrise: float = 6.0
var _sunset: float = 18.0
var _sun_max_elevation_deg: float = 75.0
var _sun_energy_scale: float = 1.0
var _moon_a_visible: bool = true
var _moon_a_color: Color = Color(0.75, 0.82, 1.0)
var _moon_a_energy: float = 0.18
var _moon_b_visible: bool = true
var _moon_b_color: Color = Color(0.62, 0.72, 1.0)
var _moon_b_energy: float = 0.1

# 皮肤覆写（apply_skin 写入）
var _frozen_sun: bool = false
var _skin_sun_energy: float = 1.0
var _skin_sun_color: Color = Color(1.0, 0.96, 0.88)

## 作用：解析子节点、读配置、挂档案重载回调。
## 大白话：认下三盏灯，把参数捞一遍；以后换档案时参数也会跟着重读。
## 上游：场景树（Weather 节点）；Config。
## 下游：_load_params、Config.profile_applied。
func _ready() -> void:
	_sun = get_node_or_null("Sun") as DirectionalLight3D
	_moon_a = get_node_or_null("MoonA") as DirectionalLight3D
	_moon_b = get_node_or_null("MoonB") as DirectionalLight3D
	_load_params()
	Config.profile_applied.connect(_on_profile_applied)

## 作用：档案重载（F2/重载档案）后重读参数。
## 大白话：装置不在装配器管辖内，换档案时得自己再捞一遍参数。
## 上游：Config.profile_applied 信号。下游：_load_params。
func _on_profile_applied(_profile_id: String) -> void:
	_load_params()

## 作用：读取 weather 配置段。
## 大白话：日出日落、双月颜色亮度，都听配置的。
## 上游：Config。下游：_process 使用。
func _load_params() -> void:
	_sunrise = _to_float(Config.param("weather", "sunrise_hour", 6.0), 6.0)
	_sunset = _to_float(Config.param("weather", "sunset_hour", 18.0), 18.0)
	_sun_max_elevation_deg = _to_float(Config.param("weather", "sun_max_elevation_deg", 75.0), 75.0)
	_sun_energy_scale = _to_float(Config.param("weather", "sun_energy_scale", 1.0), 1.0)
	_moon_a_visible = bool(Config.param("weather", "moon_a_visible", true))
	_moon_a_color = _color(Config.param("weather", "moon_a_color", null), Color(0.75, 0.82, 1.0))
	_moon_a_energy = _to_float(Config.param("weather", "moon_a_energy", 0.18), 0.18)
	_moon_b_visible = bool(Config.param("weather", "moon_b_visible", true))
	_moon_b_color = _color(Config.param("weather", "moon_b_color", null), Color(0.62, 0.72, 1.0))
	_moon_b_energy = _to_float(Config.param("weather", "moon_b_energy", 0.1), 0.1)

## 作用：每帧更新太阳与两个月亮。
## 大白话：看一眼现在几点，把日月摆好。
## 上游：GameTime.GAME_HOUR。下游：_update_sun、_update_moon。
func _process(_delta: float) -> void:
	if _sun == null or _moon_a == null or _moon_b == null:
		return
	var hour: float = float(GameTime.GAME_HOUR)
	_update_sun(hour)
	_update_moon(_moon_a, _moon_a_visible, _moon_a_color, _moon_a_energy, 1.0, 0.0, hour)
	_update_moon(_moon_b, _moon_b_visible, _moon_b_color, _moon_b_energy, 0.8, 25.0, hour)

## 作用：太阳弧线与亮度（冻结时用皮肤值）。
## 大白话：白天画太阳弧线，虚渊时太阳定住只听皮肤。
## 上游：hour、配置、apply_skin。下游：Sun 节点。
func _update_sun(hour: float) -> void:
	if _frozen_sun:
		_sun.light_energy = _skin_sun_energy
		_sun.light_color = _skin_sun_color
		return
	var daylight: float = _sunset - _sunrise
	if daylight <= 0.0:
		_sun.light_energy = 0.0
		return
	var progress: float = (hour - _sunrise) / daylight
	if progress < 0.0 or progress > 1.0:
		_sun.light_energy = 0.0
		return
	var arc: float = sin(progress * PI)
	_sun.rotation_degrees = Vector3(-(arc * _sun_max_elevation_deg), lerp(90.0, 270.0, progress), 0.0)
	_sun.light_energy = arc * 1.4 * _sun_energy_scale

## 作用：单个月亮（A/B）的可见性、旋转与亮度。
## 大白话：夜里挂月亮，白天或配置关掉就熄灯隐身。
## 上游：hour、配置。下游：传入的 DirectionalLight3D。
func _update_moon(moon: DirectionalLight3D, visible_cfg: bool, base_color: Color, base_energy: float, elevation_factor: float, azimuth_offset: float, hour: float) -> void:
	var night_length: float = 24.0 - (_sunset - _sunrise)
	if not visible_cfg or night_length <= 0.0:
		moon.light_energy = 0.0
		moon.visible = false
		return
	var night_progress: float = -1.0
	if hour >= _sunset:
		night_progress = (hour - _sunset) / night_length
	elif hour <= _sunrise:
		night_progress = (hour + 24.0 - _sunset) / night_length
	if night_progress < 0.0 or night_progress > 1.0:
		moon.light_energy = 0.0
		moon.visible = false
		return
	var arc: float = sin(night_progress * PI)
	moon.rotation_degrees = Vector3(-(arc * 55.0 * elevation_factor), lerp(90.0, 270.0, night_progress) + azimuth_offset, 0.0)
	moon.light_energy = arc * base_energy
	moon.light_color = base_color
	moon.visible = true

## 作用：应用皮肤（太阳冻结 / 能量 / 颜色）。
## 大白话：虚渊来临时告诉太阳别动了、换个颜色亮度。
## 上游：skin_driver 调用。下游：_frozen_sun / _skin_sun_energy / _skin_sun_color。
func apply_skin(skin: Dictionary) -> void:
	var env_v: Variant = skin.get("env", {})
	if not (env_v is Dictionary):
		return
	var env: Dictionary = env_v
	if env.has("sun_energy"):
		_skin_sun_energy = _to_float(env["sun_energy"], _skin_sun_energy)
	if env.has("sun_color"):
		_skin_sun_color = _color(env["sun_color"], _skin_sun_color)
	if env.has("sun_frozen"):
		_frozen_sun = bool(env["sun_frozen"])

## 作用：任意值 → Color（Color / "#RRGGBB" / [r,g,b,a]）。
## 大白话：颜色啥格式都吃，吃不下用兜底。
## 上游：apply_skin / Config。下游：无。
func _color(v: Variant, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		if Color.html_is_valid(v as String):
			return Color.html(v as String)
		return fallback
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		var alpha: float = _to_float(a[3], 1.0) if a.size() >= 4 else 1.0
		return Color(_to_float(a[0], 0.0), _to_float(a[1], 0.0), _to_float(a[2], 0.0), alpha)
	return fallback

## 作用：任意值 → float。
## 大白话：不是数字就当没给。
## 上游：Config / skin。下游：无。
func _to_float(v: Variant, fallback: float) -> float:
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return fallback
