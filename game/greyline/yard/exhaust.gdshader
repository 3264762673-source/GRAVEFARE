shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying float phase;

void vertex() {
	vec3 anchor = MODELVIEW_MATRIX[3].xyz;
	float height = max(0.001, -anchor.z) * 2.0 / abs(PROJECTION_MATRIX[1][1]);
	float scale = min(0.28 * height, length(MODEL_MATRIX[0].xyz));
	VERTEX = anchor + VERTEX * scale;
	phase = fract(float(INSTANCE_ID) * 0.61803);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float curl = texture(noise_map, p * 0.48 + vec2(phase, COLOR.a * 0.36)).r - 0.5;
	p.x += curl * 0.39;
	float depth = max(0.0, 1.0 - dot(p, p));
	ALBEDO = mix(vec3(0.18, 0.19, 0.21), vec3(0.44, 0.37, 0.33), depth);
	ALPHA = depth * COLOR.a * clamp(0.37 + curl, 0.03, 0.63);
}
