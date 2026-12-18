shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

// A filmed carriage window. The glass is clear over the actor's face.
// Condensation responds only at contact with the three knocks.
uniform vec4 timecode; // three local ages and available flash energy
uniform vec3 point; // contact in window space, local running time
uniform vec2 span = vec2(1.77, 1.11);

float grain(vec2 seed) {
	vec3 p = fract(seed.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float reply(float t, float r, float length_s) {
	float life = (1.0 - smoothstep(0.04, length_s, t)) * step(0.0, t);
	float age = clamp(t / length_s, 0.0, 1.0);
	float wave = abs(r - (0.029 + 0.167 * age));
	float ring = 1.0 - smoothstep(0.001, 0.007 + 0.009 * age, wave);
	float fog = 1.0 - smoothstep(0.01, 0.064 + 0.038 * age, r);
	return life * (ring * 0.6 + fog);
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y) * span;
	vec2 box = abs(p) - vec2(0.734, 0.400);
	float edge = length(max(box, vec2(0.0))) + min(max(box.x, box.y), 0.0);
	float haze = smoothstep(-0.105, 0.11, edge);
	float r = length((p - point.xy) * vec2(1.0, 1.06));
	float ring = reply(timecode.x, r, 0.214) + reply(timecode.y, r, 0.214)
			+ reply(timecode.z, r, 0.470);
	vec2 spots = p * vec2(47.0, 28.0);
	vec2 cell = floor(spots);
	float seed = grain(cell);
	float drip = smoothstep(0.925, 0.992, seed);
	vec2 bead = fract(spots) - vec2(0.30 + 0.42 * grain(cell.yx), 0.5);
	float drop = (1.0 - smoothstep(0.036, 0.088, length(bead * vec2(1.0, 0.56)))) * drip;
	float rail = abs(p.x + p.y * 0.55 + VIEW.x * 0.20 + 0.171 + point.z * 0.007);
	float reflection = 1.0 - smoothstep(0.012, 0.072, rail);
	vec3 cold = mix(vec3(0.18, 0.38, 0.44), vec3(0.77, 0.92, 0.91), drop + reflection * 0.45);
	float signal = min(ring * (0.35 + 0.65 * timecode.w), 1.0);
	ALBEDO = mix(cold, vec3(1.0, 0.80, 0.49), signal);
	float trace = 0.011 + 0.123 * haze + 0.056 * reflection + 0.185 * drop;
	ALPHA = (trace + 0.41 * signal) * (1.0 - smoothstep(0.103, 0.111, edge));
}
