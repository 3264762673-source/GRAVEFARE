shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform;

// Hot scale shears off the moving rim first. The flanges then spit out cold
// droplets. Gravity, one damped bounce and streak orientation are analytic.
uniform float strength = 1.0;
uniform vec3 pulse = vec3(0.0);
uniform vec3 draft;
uniform vec3 wake_origin;
uniform vec3 wake_right;
uniform float wash;
varying vec4 glint;

void vertex() {
	float i = float(INSTANCE_ID);
	float side = (INSTANCE_ID % 2 == 0) ? -1.0 : 1.0;
	bool wet = INSTANCE_ID % 4 > 1;
	bool slip = INSTANCE_ID % 8 < 2 && wash > 0.04;
	vec3 seed = fract((i + 1.0) * vec3(0.754878, 0.56984, 0.618034));
	seed = fract(seed * seed.yzx * vec3(19.37, 27.16, 31.51) + seed.zxy);
	float born = (wet ? 0.28 : 0.108) + 0.19 * seed.x * seed.x;
	born += 0.013 * (1.0 - side * pulse.y);
	float t = max(0.0, pulse.x - born);
	float tooth = side * pulse.y * (0.54 - 0.39 * smoothstep(0.10, 0.31, born));
	vec3 p = vec3(side * 0.54 * cos(tooth), 1.5 + 0.54 * sin(tooth), 0.32);
	vec3 v = vec3(side * (0.88 + seed.y * 4.21), (seed.z - 0.47) * 7.8, seed.x * 1.98 - 0.52);
	if (wet) {
		p = vec3(side * 0.703, 1.727, 0.17);
		v *= vec3(0.88, 0.75, 1.18);
	}
	float weight = strength;
	if (slip) {
		// The relief front sheds a few particles in the walker's vicinity.
		p = wake_origin + wake_right * side * (0.65 + seed.y * 0.52);
		p.y -= seed.z * 0.8;
		v = draft * (seed.z * 1.2) + wake_right * side * (seed.y * 0.95 - 0.18);
		v.y = 0.72 + 3.71 * seed.x;
		weight *= wash;
	}
	float drag = 1.0 + t * 1.13;
	p.xz += v.xz * (t / drag);
	v.xz /= drag * drag;
	float floor_y = 0.018;
	float impact = (v.y + sqrt(max(0.0, v.y * v.y + 19.62 * (p.y - floor_y)))) / 9.81;
	float fall = t;
	if (t > impact) {
		v.y = (9.81 * impact - v.y) * 0.28;
		fall = t - impact;
		p.y = floor_y;
		weight *= (wet ? 0.0 : 0.54) * (1.0 - smoothstep(0.04, 0.23, fall));
	}
	p.y += fall * (v.y - 4.905 * fall);
	v.y -= 9.81 * fall;
	weight *= step(0.0, p.y) * smoothstep(0.0, 0.016, t) * (1.0 - smoothstep(0.21, 0.59 + seed.x * 0.26, t));
	vec3 eye = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	weight *= smoothstep(0.32, 0.89, -eye.z);
	vec2 vel = (MODELVIEW_MATRIX * vec4(v, 0.0)).xy;
	float speed = length(vel);
	vec2 dir = vel / max(speed, 0.001);
	float width = 0.008 + seed.x * 0.012;
	vec2 extent = vec2(width, width + min(0.129, speed * (wet ? 0.009 : 0.020)));
	vec2 corner = mat2(vec2(dir.y, -dir.x), dir) * ((UV * 2.0 - 1.0) * extent);
	vec3 hot = mix(vec3(1.0, 0.66, 0.19), vec3(0.93, 0.23, 0.045), smoothstep(0.03, 0.37, t));
	glint = vec4(wet ? vec3(0.62, 0.87, 1.0) : hot, weight * (wet ? 0.72 : 1.0));
	VERTEX = eye + vec3(corner * step(0.003, weight), 0.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float glow = max(0.0, 1.0 - dot(uv, uv));
	float core = (1.0 - smoothstep(0.04, 0.39, abs(uv.x))) * (1.0 - smoothstep(0.20, 0.93, abs(uv.y)));
	vec3 color = glint.rgb + vec3(0.26, 0.20, 0.15) * core;
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(color, vec3(2.2));
	ALPHA = glint.w * min(1.0, 0.54 * glow * glow + 0.82 * core);
}
