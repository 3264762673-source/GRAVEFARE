shader_type sky;
// D54-M5 "黎明撤离" dawn sky: cold blue zenith, warm orange band low on the sun side (+X east), a
// pale sun disc on the DirectionalLight, slow cloud streaks lit pink-orange from below near the sun
// and a dark, slightly warm lower hemisphere (metal does not reflect a bright floor).

uniform vec3 zenith_color : source_color = vec3(0.16, 0.27, 0.5);
uniform vec3 high_color : source_color = vec3(0.42, 0.52, 0.7);
uniform vec3 horizon_color : source_color = vec3(0.86, 0.66, 0.56);
uniform vec3 dawn_color : source_color = vec3(1.0, 0.52, 0.22);
uniform vec3 cloud_color : source_color = vec3(0.46, 0.46, 0.56);
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.6, 0.42);
uniform vec3 ground_color : source_color = vec3(0.09, 0.075, 0.07);
uniform vec3 sun_color : source_color = vec3(1.0, 0.86, 0.66);
uniform vec2 dawn_direction = vec2(1.0, 0.2);
uniform float dawn_amount : hint_range(0.0, 2.0) = 1.0;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_scale : hint_range(0.2, 4.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 5; i++) {
		v += amp * noise2d(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		amp *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = max(dir.y, 0.0);
	vec3 col = mix(horizon_color, high_color, smoothstep(0.0, 0.22, h));
	col = mix(col, zenith_color, smoothstep(0.18, 0.75, h));
	vec2 flat_dir = normalize(dir.xz + vec2(0.0001, 0.0));
	float toward = max(dot(flat_dir, normalize(dawn_direction)), 0.0);
	float band = pow(toward, 2.5) * exp(-h * 7.0) * dawn_amount;
	col = mix(col, dawn_color, clamp(band, 0.0, 1.0) * 0.8);
	float cloud_mask = 0.0;
	if (dir.y > 0.004) {
		vec2 uv = dir.xz / (dir.y + 0.12) * 0.5 * cloud_scale;
		uv.x *= 0.45;
		float n = fbm(uv + vec2(TIME * 0.003, TIME * 0.001));
		cloud_mask = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage * 0.35, n);
		cloud_mask *= smoothstep(0.004, 0.1, dir.y);
	}
	if (!AT_CUBEMAP_PASS && LIGHT0_ENABLED) {
		float sun_dot = dot(dir, LIGHT0_DIRECTION);
		float disc = smoothstep(0.9975, 0.9985, sun_dot);
		float halo = pow(max(sun_dot, 0.0), 24.0) * 0.35;
		col += sun_color * (disc * 2.2 + halo) * (1.0 - cloud_mask * 0.6);
	}
	vec3 cloud = mix(cloud_color, cloud_lit_color, clamp(band * 1.4 + 0.15, 0.0, 1.0));
	col = mix(col, cloud, cloud_mask * 0.8);
	vec3 lower = mix(ground_color, horizon_color * 0.45, smoothstep(-0.25, 0.0, dir.y));
	COLOR = mix(lower, col, smoothstep(-0.03, 0.04, dir.y));
}
