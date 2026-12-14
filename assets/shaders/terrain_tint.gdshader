shader_type spatial;
// 地形：顶点色直接用，乘一个世界色调（太极界白，虚渊紫）。
uniform vec3 world_tint : source_color = vec3(1.0);

void fragment() {
	ALBEDO = COLOR.rgb * world_tint;
	ROUGHNESS = 0.95;
}
