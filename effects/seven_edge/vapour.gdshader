shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

// The watch clasp echoed in a pair of soft, curling folds. This is
// residual vapour only. Keep real world depth and the particle clock.
uniform sampler2D eddies : filter_linear_mipmap, repeat_enable;
varying vec2 centre;
varying float phase;

void vertex() {
	vec3 origin = MODELVIEW_MATRIX[3].xyz;
	float height = max(0.001, -origin.z) * 2.0 / abs(PROJECTION_MATRIX[1][1]);
	// The source quad is 0.14 m across. Walking back into an old cloud
	// must not expand a single card beyond 14% of screen height.
	float size = min(height, length(MODEL_MATRIX[0].xyz));
	VERTEX = origin + VERTEX * size;
	centre = VERTEX.xy / height;
	phase = fract(float(INSTANCE_ID) * 0.618034);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float density = COLOR.a;
	float curl = texture(eddies, p * 0.47 + vec2(phase, density * 0.56)).r - 0.5;
	float gap = 0.22 + 0.18 * (1.0 - density);
	float cheek = abs(p.x - 0.22 * p.y + 0.42 * curl) - gap;
	vec2 q = vec2(cheek * 2.38, p.y + 0.35 * curl);
	float folds = max(0.0, 1.0 - dot(q, q));
	float edge = 1.0 - smoothstep(0.42, 0.98, dot(p, p));
	float opening = smoothstep(0.059, 0.109, length(centre));
	ALBEDO = mix(vec3(0.23, 0.31, 0.36), vec3(0.48, 0.40, 0.32), density);
	ALPHA = density * 0.22 * folds * edge * opening;
}
