shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

// Larger, slower rolls of condensate picked up by the two relief jets.
uniform sampler2D swirl : filter_linear_mipmap, repeat_enable;
uniform float strength = 1.0;
uniform vec3 pulse = vec3(0.0);
uniform vec3 draft;
uniform vec3 wake_origin;
uniform vec3 wake_right;
uniform float wash;
varying vec2 field;
varying vec3 mixdown;

void vertex() {
	float i = float(INSTANCE_ID);
	float side = (INSTANCE_ID % 2 == 0) ? -1.0 : 1.0;
	vec3 seed = fract((i + 1.0) * vec3(0.61803, 0.75488, 0.32472));
	bool slip = INSTANCE_ID < 2;
	float born = 0.14 + 0.27 * seed.x + 0.02 * (1.0 - side * pulse.y);
	float age = max(0.0, pulse.x - born);
	float t = min(1.0, age / (0.64 + 0.31 * seed.y));
	float gust = 1.0 - exp(-4.83 * age);
	vec3 p = vec3(side * 0.90, 1.36, -0.04);
	p.x += side * gust * (0.63 + 1.08 * seed.z);
	p.y += gust * (seed.y - 0.57) * 1.14 + t * (0.49 + 1.32 * t);
	p.z += 0.18 + gust * (seed.x - 0.27);
	p += draft * (0.26 * t * t);
	float size = (0.24 + gust * 0.34 + t * 0.47) * (0.73 + 0.37 * seed.x);
	float density = 0.68 + 0.21 * seed.x;
	if (slip) {
		p = wake_origin + wake_right * side * (1.28 - 0.47 * gust);
		p.y += -0.58 + 0.90 * t;
		p += draft * (0.21 * t);
		density = 0.35 * wash;
		size *= 0.76;
	}
	vec3 view = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	float fade = smoothstep(0.0, 0.17, t) * (1.0 - smoothstep(0.22, 1.0, t));
	fade *= smoothstep(0.32, 1.21, -view.z) * (1.0 - smoothstep(1.12, 1.34, pulse.x));
	float curl = side * (seed.z * 2.96 + 1.23 * t);
	float c = cos(curl);
	float s = sin(curl);
	vec2 uv = mat2(vec2(c, -s), vec2(s, c)) * (UV * 2.0 - 1.0);
	field = uv * (0.36 + 0.06 * seed.y) + seed.xy + vec2(0.13 * t, -0.14 * t);
	mixdown = vec3(fade * density * mix(0.46, 1.0, strength), seed.z, 1.0 - 2.0 * UV.y);
	VERTEX = view + vec3((UV * 2.0 - 1.0) * vec2(1.0, 0.88) * size * step(0.003, mixdown.x), 0.0);
}

void fragment() {
	vec2 uv = 2.0 * UV - 1.0;
	float shape = max(0.0, 1.0 - dot(uv, uv));
	float curl = texture(swirl, field).r;
	float n = texture(swirl, field.yx * 2.84 + vec2(curl * 0.43, 0.08 * pulse.x)).r;
	float billow = smoothstep(0.22, 0.86, shape * 0.21 + 0.69 * curl + 0.31 * n);
	float shade = clamp(0.20 + 0.62 * n + 0.20 * mixdown.z + 0.12 * mixdown.y, 0.0, 1.0);
	vec3 cool = mix(vec3(0.27, 0.40, 0.51), vec3(0.84, 0.93, 0.98), shade);
	vec3 color = mix(cool, vec3(0.98, 0.61, 0.32), 0.65 * pulse.z);
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(color, vec3(2.2));
	ALPHA = mixdown.x * shape * (0.14 + 0.87 * billow) * smoothstep(0.0, 0.34, shape);
}
