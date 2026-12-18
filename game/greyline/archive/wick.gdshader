shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float drive;
uniform float movement : hint_range(0.0, 1.0) = 1.0;
varying float seed;

void vertex() {
	seed = float(INSTANCE_ID) * 4.917;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 eye = INV_VIEW_MATRIX[3].xyz - center;
	vec3 across = vec3(eye.z, 0.0, -eye.x) / max(length(eye.xz), 0.001);
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 pos = center + across * VERTEX.x * size + vec3(0.0, VERTEX.y * size * 1.46, 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.70 - UV.y);
	float wave = sin(drive * 5.5 + seed) + 0.55 * sin(drive * 8.1 + 2.0 * seed);
	float h = max(p.y, 0.0);
	p.x -= h * h * (0.19 * wave + 0.30 * sin(16.0 * h - drive * 6.6 + seed)) * movement;
	float foot = smoothstep(-0.045, 0.055, p.y);
	float wick = abs(p.x) + 0.23 * h - 0.008 * wave * movement;
	float fire = (1.0 - smoothstep(0.056, 0.116, wick)) * foot;
	float core = (1.0 - smoothstep(0.018, 0.066, wick)) * foot;
	float halo = max(0.0, 1.0 - length(p - vec2(0.0, 0.1)) * 2.32);
	ALBEDO = vec3(1.0, 0.26, 0.048) * (1.85 * fire + halo * halo * 0.48);
	ALBEDO += vec3(1.0, 0.7, 0.28) * core;
	ALPHA = 0.87;
}
