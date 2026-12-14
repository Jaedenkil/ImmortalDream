shader_type spatial;
render_mode cull_disabled;
uniform vec3 player_pos = vec3(0.0, -100.0, 0.0);
uniform float bend_radius = 1.6;
uniform float bend_strength = 1.2;
uniform float blade_height = 0.55;
uniform vec3 world_tint : source_color = vec3(1.0);

void vertex() {
	float h = clamp((VERTEX.y + blade_height * 0.5) / blade_height, 0.0, 1.0);
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = TIME * 1.6 + origin.x * 0.7 + origin.z * 0.5;
	float sway = sin(phase);
	VERTEX.x += sway * 0.06 * h * h;
	VERTEX.z += cos(phase * 0.9) * 0.04 * h * h;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 d = wp - player_pos;
	d.y = 0.0;
	float dist = length(d);
	float push = (1.0 - clamp(dist / bend_radius, 0.0, 1.0)) * bend_strength;
	if (dist > 0.001) {
		VERTEX.x -= (d.x / dist) * push * h;
		VERTEX.z -= (d.z / dist) * push * h;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb * world_tint;
}
