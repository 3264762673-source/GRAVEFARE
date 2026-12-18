shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

// The gate supplies motion, tint and a 1.8 s alpha ramp on each 1.1 m quad.
uniform sampler2D eddies : filter_linear_mipmap, repeat_enable;
uniform float opacity : hint_range(0.0, 1.0) = 0.64;
uniform float near_clear : hint_range(0.15, 0.9) = 0.48;
uniform float full_density : hint_range(1.1, 4.0) = 2.2;
varying vec2 drift;
varying float veil;

void vertex() {
	vec3 anchor = MODELVIEW_MATRIX[3].xyz;
	float depth = max(-anchor.z, 0.0);
	float view_height = 2.0 * depth / max(abs(PROJECTION_MATRIX[1][1]), 0.001);
	// Bound overdraw even when Seven passes through the cloud.
	float span = min(length(MODEL_MATRIX[0].xyz), 0.24 * view_height);
	VERTEX = anchor + VERTEX * span;
	veil = smoothstep(near_clear, full_density, depth) * COLOR.a;
	drift = fract(float(INSTANCE_ID) * vec2(0.618034, 0.414214));
	drift.y += (1.0 - COLOR.a) * 0.38;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float plume = texture(eddies, UV * 0.84 + drift).r;
	float grain = texture(eddies, UV * 2.07 - drift.yx).r;
	float curl = plume * 0.72 + grain * 0.28 - 0.5;
	float radius_sq = dot(p, p);
	float edge = 1.0 - smoothstep(0.44, 0.96, radius_sq);
	float body = smoothstep(0.02, 0.92, 0.69 - 0.65 * radius_sq + curl);
	ALBEDO = COLOR.rgb * mix(0.74, 1.12, plume);
	ALPHA = opacity * veil * edge * body;
}
