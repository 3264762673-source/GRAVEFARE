shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D depth_buffer : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D drift : filter_linear_mipmap, repeat_enable;
uniform vec3 ash : source_color;
uniform vec3 spill : source_color;
uniform float seconds;
uniform float quench = 0.0;
uniform vec3 source;
uniform vec3 radius;
uniform vec2 lean;
uniform float density : hint_range(0.0, 0.04) = 0.012;
uniform float strength : hint_range(0.0, 0.6) = 0.27;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

// Integrate a quadratic density profile over a sheared ellipsoid, clipped
// at both the near clear zone and the first solid hit. No view-space cards.
float shaft(vec3 origin, vec3 dir, float stop) {
	vec3 a = origin - source;
	a.xz -= a.y * lean;
	dir.xz -= dir.y * lean;
	a /= radius;
	vec3 d = dir / radius;
	float dd = max(dot(d,d), 0.000001);
	float mid = -dot(a,d) / dd;
	vec3 foot = a + mid * d;
	float peak = max(0.0, 1.0 - dot(foot,foot));
	float half_span = sqrt(peak / dd);
	vec2 ends = clamp(vec2(1.2, stop) - mid, -half_span, half_span);
	vec2 area = ends * (peak - dd * ends * ends / 3.0);
	return clamp((area.y - area.x) / min(radius.x, radius.z), 0.0, 1.65);
}

void fragment() {
	float raw = textureLod(depth_buffer, SCREEN_UV, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(SCREEN_UV, raw) * 2.0 - 1.0;
	#else
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw);
	#endif
	vec4 eye = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 ray = mat3(INV_VIEW_MATRIX) * eye.xyz;
	float stop = min(52.0, length(ray) / max(eye.w, 0.00001));
	if (stop <= 1.2) discard;
	ray = normalize(ray);
	vec3 origin = CAMERA_POSITION_WORLD;
	// Integrate low windblown dust. A fixed world-space sample lattice
	// keeps the foreground stable when a moving door changes the end depth.
	float mass = 0.0;
	for (int i = 0; i < 6; ++i) {
		float t = float(i);
		float start = 1.2 + t * (t + 2.0);
		float span = clamp(stop - start, 0.0, 3.0 + 2.0*t);
		vec3 p = origin + ray * (start + 0.5 * span);
		vec2 uv = p.xz * vec2(0.048,0.071) + p.y * vec2(0.016,0.105);
		float eddy = textureLod(drift, uv + vec2(-0.013,0.004)*seconds, 1.0).r;
		float bank = 1.0 - smoothstep(0.1, 3.8, abs(p.y+1.3+min(.77,.047*seconds)-3.1*eddy));
		mass += span * smoothstep(2.9,6.1,distance(p.xz,vec2(.0,-.72))) * (0.16 + bank * smoothstep(0.12,0.85,eddy));
	}
	float haze = min(0.34, 1.0 - exp(-mass * density));
	float light = strength * shaft(origin, ray, stop);
	float alpha = haze + light * (1.0 - haze);
	vec3 lit = mix(spill, vec3(0.35, 0.71, 0.92), quench);
	ALBEDO = (mix(ash, vec3(0.2, 0.32, 0.42), quench) * haze * (1.0 - light) + lit * light) / max(alpha, 0.0001);
	ALPHA = alpha;
}
