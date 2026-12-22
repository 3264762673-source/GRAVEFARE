shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Alpha stores exposed masonry vs steel. Local projection keeps the chip
// pattern fixed to the casting regardless of a pile's rotation.
uniform sampler2D mill : filter_linear_mipmap, repeat_enable;
varying vec2 face;
void vertex() {
	face = (abs(NORMAL.y) > 0.6 ? VERTEX.xz : (abs(NORMAL.x) > 0.6 ? VERTEX.zy : VERTEX.xy)) * 2.3;
}
void fragment() {
	float wear = texture(mill, face).r;
	ALBEDO = COLOR.rgb * (0.52 + wear);
	METALLIC = 1.0 - COLOR.a;
	ROUGHNESS = clamp(0.17 + 0.59 * COLOR.a + wear * 0.27, 0.28, 0.96);
	EMISSION = ALBEDO * vec3(0.085,0.095,0.105);
}
