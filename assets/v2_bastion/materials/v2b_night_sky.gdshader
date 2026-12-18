shader_type sky;
// M3 "Bastion Gun Line" night sky (docs/design_v2.md §15.4): navy zenith, stars, a moon disc on
// the moonlight direction, drifting smoke clouds, and the orange glow of the burning city low on
// the east (+X) horizon that also lights the cloud bellies. The lower hemisphere stays dark ash so
// metal and wet stone do not reflect a bright floor. `flash` is raised by the gun set piece.

uniform vec3 zenith_color : source_color = vec3(0.012, 0.02, 0.05);
uniform vec3 horizon_color : source_color = vec3(0.06, 0.08, 0.14);
uniform vec3 fire_glow_color : source_color = vec3(0.95, 0.36, 0.1);
uniform vec3 cloud_color : source_color = vec3(0.07, 0.075, 0.095);
uniform vec3 cloud_fire_color : source_color = vec3(0.5, 0.2, 0.08);
uniform vec3 ground_color : source_color = vec3(0.02, 0.018, 0.02);
uniform vec3 moon_color : source_color = vec3(0.75, 0.82, 1.0);
uniform vec2 fire_direction = vec2(1.0, 0.0);
uniform float fire_glow_amount : hint_range(0.0, 2.0) = 0.9;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.55;
uniform float cloud_scale : hint_range(0.2, 4.0) = 1.2;
uniform float star_density : hint_range(0.0, 1.0) = 0.4;
uniform float flash : hint_range(0.0, 2.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float hash31(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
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
	vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.55, h));
	vec2 flat_dir = normalize(dir.xz + vec2(0.0001, 0.0));
	float toward_fire = max(dot(flat_dir, normalize(fire_direction)), 0.0);
	float glow = pow(toward_fire, 3.0) * exp(-h * 9.0) * fire_glow_amount;
	col += fire_glow_color * glow * 0.55;
	float cloud_mask = 0.0;
	if (dir.y > 0.005) {
		vec2 uv = dir.xz / (dir.y + 0.15) * 0.5 * cloud_scale;
		float n = fbm(uv + vec2(TIME * 0.004, TIME * 0.0015));
		cloud_mask = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage * 0.3, n);
		cloud_mask *= smoothstep(0.005, 0.12, dir.y);
	}
	if (!AT_CUBEMAP_PASS) {
		if (dir.y > 0.04) {
			vec3 sp = dir * 220.0;
			vec3 id = floor(sp);
			vec3 f = fract(sp) - 0.5;
			float rnd = hash31(id);
			float star = step(1.0 - star_density * 0.08, rnd) * smoothstep(0.28, 0.0, length(f));
			float twinkle = 0.6 + 0.4 * sin(TIME * 2.3 + rnd * 61.0);
			col += vec3(0.85, 0.9, 1.0) * star * twinkle * (1.0 - cloud_mask) * smoothstep(0.04, 0.25, dir.y);
		}
		if (LIGHT0_ENABLED) {
			float moon_dot = dot(dir, LIGHT0_DIRECTION);
			float disc = smoothstep(0.9990, 0.9994, moon_dot);
			float halo = pow(max(moon_dot, 0.0), 64.0) * 0.18;
			col += moon_color * (disc * 1.4 + halo) * (1.0 - cloud_mask * 0.7);
		}
	}
	vec3 cloud = mix(cloud_color, cloud_fire_color, clamp(glow * 1.3, 0.0, 1.0));
	col = mix(col, cloud, cloud_mask * 0.85);
	vec3 lower = mix(ground_color, horizon_color * 0.5 + fire_glow_color * glow * 0.15, smoothstep(-0.25, 0.0, dir.y));
	COLOR = mix(lower, col, smoothstep(-0.03, 0.05, dir.y)) + vec3(1.0, 0.92, 0.8) * flash;
}
