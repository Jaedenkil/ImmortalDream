shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
// 地形：三平面采样 + 坡度/高度分层 + 有序抖动边界。
// 贴图是 64px 像素图，用 nearest 采样保持硬边；开 mipmap 防止远处闪烁。

uniform vec3 world_tint : source_color = vec3(1.0);

uniform sampler2D tex_grass : source_color, filter_nearest_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_nearest_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_snow : source_color, filter_nearest_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_dirt : source_color, filter_nearest_mipmap_anisotropic, repeat_enable;

uniform float uv_scale = 0.22;
uniform float snow_start = 124.0;
uniform float snow_band = 10.0;
uniform float rock_slope_lo = 0.30;
uniform float rock_slope_hi = 0.55;
uniform float dirt_top = 11.0;
uniform float dither_amount = 0.10;
uniform float shade_strength = 0.35;

varying vec3 v_world;
varying vec3 v_nrm;
varying vec3 v_col;

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x / 2.0 + a.y * a.y * 0.75);
}

float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}

vec3 tri_sample(sampler2D tex, vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	return texture(tex, p.zy * uv_scale).rgb * w.x
		+ texture(tex, p.xz * uv_scale).rgb * w.y
		+ texture(tex, p.xy * uv_scale).rgb * w.z;
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_col = COLOR.rgb;
}

void fragment() {
	vec3 n = normalize(v_nrm);
	float slope = 1.0 - clamp(n.y, 0.0, 1.0);
	float d = (bayer4(v_world.xz * 1.6) - 0.5) * dither_amount;

	float rock_k = smoothstep(rock_slope_lo + d, rock_slope_hi + d, slope);
	float snow_k = smoothstep(snow_start + d * 30.0, snow_start + snow_band + d * 30.0, v_world.y);
	snow_k *= 1.0 - smoothstep(0.45, 0.70, slope);
	float dirt_k = 1.0 - smoothstep(dirt_top, dirt_top + 2.5, v_world.y);

	vec3 c = tri_sample(tex_grass, v_world, n);
	c = mix(c, tri_sample(tex_dirt, v_world, n), dirt_k);
	c = mix(c, tri_sample(tex_rock, v_world, n), rock_k);
	c = mix(c, tri_sample(tex_snow, v_world, n), snow_k);

	ALBEDO = c * mix(vec3(1.0), v_col, shade_strength) * world_tint;
	ROUGHNESS = 0.96;
}
