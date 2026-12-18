shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Both shoes and the fixed runners are one opaque surface in the dial's
// centimetre frame. UV2.y selects moving metal. X selects the direction.
uniform vec3 drive = vec3(0.78801075, -0.61566147, 0.0);

void vertex() {
	float c = mix(1.0, drive.x, UV2.y);
	float s = drive.y * sign(VERTEX.x) * UV2.y;
	mat2 turn = mat2(vec2(c, s), vec2(-s, c));
	VERTEX.xy = turn * VERTEX.xy;
	NORMAL.xy = turn * NORMAL.xy;
}

void fragment() {
	vec3 tint = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	float glass = step(0.1, UV2.x);
	float edge = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	ALBEDO = tint * (1.0 - 0.8 * glass);
	METALLIC = UV.x;
	ROUGHNESS = UV.y;
	EMISSION = tint * (0.065 + 0.13 * edge * edge + UV2.x * drive.z);
}
